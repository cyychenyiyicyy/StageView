#include "uvc_camera_plugin.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <gdk-pixbuf/gdk-pixbuf.h>
#include <linux/videodev2.h>
#include <poll.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace {

struct MmapBuffer {
  void* start = nullptr;
  size_t length = 0;
};

int xioctl(int fd, unsigned long request, void* arg) {
  int r;
  do {
    r = ioctl(fd, request, arg);
  } while (r == -1 && errno == EINTR);
  return r;
}

inline uint8_t clamp_u8(int v) {
  return static_cast<uint8_t>(v < 0 ? 0 : (v > 255 ? 255 : v));
}

void convert_yuyv_to_rgba(const uint8_t* src, size_t src_len, uint8_t* dst,
                          int width, int height) {
  const size_t pair_count =
      std::min(src_len / 4, static_cast<size_t>(width) * height / 2);
  for (size_t i = 0; i < pair_count; ++i) {
    const int y0 = src[i * 4 + 0];
    const int u = src[i * 4 + 1] - 128;
    const int y1 = src[i * 4 + 2];
    const int v = src[i * 4 + 3] - 128;

    const int r_off = (359 * v) >> 8;
    const int g_off = ((88 * u) + (183 * v)) >> 8;
    const int b_off = (454 * u) >> 8;

    dst[i * 8 + 0] = clamp_u8(y0 + r_off);
    dst[i * 8 + 1] = clamp_u8(y0 - g_off);
    dst[i * 8 + 2] = clamp_u8(y0 + b_off);
    dst[i * 8 + 3] = 255;

    dst[i * 8 + 4] = clamp_u8(y1 + r_off);
    dst[i * 8 + 5] = clamp_u8(y1 - g_off);
    dst[i * 8 + 6] = clamp_u8(y1 + b_off);
    dst[i * 8 + 7] = 255;
  }
}

bool decode_mjpeg_to_rgba(const uint8_t* data, size_t len,
                          std::vector<uint8_t>* out, int* out_w, int* out_h) {
  GError* err = nullptr;
  GdkPixbufLoader* loader = gdk_pixbuf_loader_new_with_type("jpeg", &err);
  if (!loader) {
    if (err) g_error_free(err);
    return false;
  }
  const gboolean ok_write =
      gdk_pixbuf_loader_write(loader, data, static_cast<gsize>(len), &err);
  if (!ok_write) {
    if (err) g_error_free(err);
    gdk_pixbuf_loader_close(loader, nullptr);
    g_object_unref(loader);
    return false;
  }
  gdk_pixbuf_loader_close(loader, nullptr);
  GdkPixbuf* pixbuf = gdk_pixbuf_loader_get_pixbuf(loader);
  if (!pixbuf) {
    g_object_unref(loader);
    return false;
  }

  const int w = gdk_pixbuf_get_width(pixbuf);
  const int h = gdk_pixbuf_get_height(pixbuf);
  const int channels = gdk_pixbuf_get_n_channels(pixbuf);
  const int rowstride = gdk_pixbuf_get_rowstride(pixbuf);
  const guchar* pixels = gdk_pixbuf_get_pixels(pixbuf);

  if (w <= 0 || h <= 0 || !pixels || (channels != 3 && channels != 4)) {
    g_object_unref(loader);
    return false;
  }

  out->resize(static_cast<size_t>(w) * h * 4);
  uint8_t* dst = out->data();
  for (int y = 0; y < h; ++y) {
    const guchar* src_row = pixels + y * rowstride;
    uint8_t* dst_row = dst + static_cast<size_t>(y) * w * 4;
    if (channels == 4) {
      std::memcpy(dst_row, src_row, static_cast<size_t>(w) * 4);
    } else {
      for (int x = 0; x < w; ++x) {
        dst_row[x * 4 + 0] = src_row[x * 3 + 0];
        dst_row[x * 4 + 1] = src_row[x * 3 + 1];
        dst_row[x * 4 + 2] = src_row[x * 3 + 2];
        dst_row[x * 4 + 3] = 255;
      }
    }
  }
  *out_w = w;
  *out_h = h;
  g_object_unref(loader);
  return true;
}

}  // namespace

// --- Custom FlPixelBufferTexture subclass ---
typedef struct _StageViewCameraTexture StageViewCameraTexture;
typedef struct _StageViewCameraTextureClass StageViewCameraTextureClass;

struct _StageViewCameraTexture {
  FlPixelBufferTexture parent_instance;
  std::mutex* frame_mutex;
  std::vector<uint8_t>* front_buffer;
  int* width;
  int* height;
};

struct _StageViewCameraTextureClass {
  FlPixelBufferTextureClass parent_class;
};

G_DEFINE_TYPE(StageViewCameraTexture, stageview_camera_texture,
              fl_pixel_buffer_texture_get_type())

#define STAGEVIEW_CAMERA_TEXTURE(obj) \
  (G_TYPE_CHECK_INSTANCE_CAST((obj), stageview_camera_texture_get_type(), \
                              StageViewCameraTexture))

static gboolean stageview_camera_texture_copy_pixels(
    FlPixelBufferTexture* texture, const uint8_t** out_buffer, uint32_t* width,
    uint32_t* height, GError** error) {
  StageViewCameraTexture* self = STAGEVIEW_CAMERA_TEXTURE(texture);
  if (!self->frame_mutex || !self->front_buffer || !self->width ||
      !self->height) {
    return FALSE;
  }
  std::lock_guard<std::mutex> lock(*self->frame_mutex);
  if (self->front_buffer->empty() || *self->width <= 0 || *self->height <= 0) {
    return FALSE;
  }
  *out_buffer = self->front_buffer->data();
  *width = static_cast<uint32_t>(*self->width);
  *height = static_cast<uint32_t>(*self->height);
  return TRUE;
}

static void stageview_camera_texture_class_init(
    StageViewCameraTextureClass* klass) {
  FL_PIXEL_BUFFER_TEXTURE_CLASS(klass)->copy_pixels =
      stageview_camera_texture_copy_pixels;
}

static void stageview_camera_texture_init(StageViewCameraTexture* self) {
  self->frame_mutex = nullptr;
  self->front_buffer = nullptr;
  self->width = nullptr;
  self->height = nullptr;
}

// --- Plugin state ---
struct StageViewCameraPluginState {
  FlTextureRegistrar* texture_registrar = nullptr;
  FlMethodChannel* channel = nullptr;
  StageViewCameraTexture* texture = nullptr;

  int fd = -1;
  uint32_t pixel_format = V4L2_PIX_FMT_YUYV;
  std::vector<MmapBuffer> mmap_buffers;

  std::atomic<bool> running{false};
  std::atomic<bool> upload_paused{false};
  std::thread worker;

  std::mutex frame_mutex;
  int width = 0;
  int height = 0;
  std::vector<uint8_t> front_buffer;
  std::vector<uint8_t> back_buffer;
};

struct FrameNotifyPayload {
  FlTextureRegistrar* registrar;
  FlTexture* texture;
};

static gboolean notify_frame_on_main(gpointer user_data) {
  auto* payload = static_cast<FrameNotifyPayload*>(user_data);
  if (payload->registrar && payload->texture) {
    fl_texture_registrar_mark_texture_frame_available(payload->registrar,
                                                      payload->texture);
  }
  if (payload->texture) g_object_unref(payload->texture);
  if (payload->registrar) g_object_unref(payload->registrar);
  delete payload;
  return G_SOURCE_REMOVE;
}

static void stop_camera(StageViewCameraPluginState* st) {
  st->running.store(false);
  if (st->worker.joinable()) {
    st->worker.join();
  }
  if (st->fd >= 0) {
    enum v4l2_buf_type type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    xioctl(st->fd, VIDIOC_STREAMOFF, &type);
    for (const auto& buf : st->mmap_buffers) {
      if (buf.start && buf.start != MAP_FAILED) {
        munmap(buf.start, buf.length);
      }
    }
    st->mmap_buffers.clear();
    close(st->fd);
    st->fd = -1;
  }
  if (st->texture && st->texture_registrar) {
    fl_texture_registrar_unregister_texture(st->texture_registrar,
                                            FL_TEXTURE(st->texture));
    g_object_unref(st->texture);
    st->texture = nullptr;
  }
}

static void capture_loop(StageViewCameraPluginState* st) {
  while (st->running.load()) {
    struct pollfd pfd;
    pfd.fd = st->fd;
    pfd.events = POLLIN;
    pfd.revents = 0;
    const int pr = poll(&pfd, 1, 100);
    if (pr <= 0) continue;

    struct v4l2_buffer buf;
    std::memset(&buf, 0, sizeof(buf));
    buf.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    buf.memory = V4L2_MEMORY_MMAP;
    if (xioctl(st->fd, VIDIOC_DQBUF, &buf) < 0) continue;

    if (!st->upload_paused.load() && buf.index < st->mmap_buffers.size()) {
      const uint8_t* raw =
          static_cast<const uint8_t*>(st->mmap_buffers[buf.index].start);
      bool decoded = false;
      int fw = st->width;
      int fh = st->height;

      if (st->pixel_format == V4L2_PIX_FMT_MJPEG) {
        decoded = decode_mjpeg_to_rgba(raw, buf.bytesused, &st->back_buffer,
                                       &fw, &fh);
      } else {
        const size_t expected = static_cast<size_t>(fw) * fh * 4;
        if (st->back_buffer.size() != expected) {
          st->back_buffer.resize(expected);
        }
        convert_yuyv_to_rgba(raw, buf.bytesused, st->back_buffer.data(), fw,
                             fh);
        decoded = true;
      }

      if (decoded) {
        {
          std::lock_guard<std::mutex> lock(st->frame_mutex);
          st->width = fw;
          st->height = fh;
          st->front_buffer.swap(st->back_buffer);
        }
        if (st->texture_registrar && st->texture && !st->upload_paused.load()) {
          auto* payload = new FrameNotifyPayload{
              FL_TEXTURE_REGISTRAR(g_object_ref(st->texture_registrar)),
              FL_TEXTURE(g_object_ref(st->texture)),
          };
          g_main_context_invoke(nullptr, notify_frame_on_main, payload);
        }
      }
    }

    xioctl(st->fd, VIDIOC_QBUF, &buf);
  }
}

static FlValue* list_devices() {
  FlValue* result = fl_value_new_list();
  DIR* dir = opendir("/dev");
  if (!dir) return result;

  std::vector<std::string> paths;
  struct dirent* ent = nullptr;
  while ((ent = readdir(dir)) != nullptr) {
    if (std::strncmp(ent->d_name, "video", 5) == 0) {
      paths.emplace_back(std::string("/dev/") + ent->d_name);
    }
  }
  closedir(dir);
  std::sort(paths.begin(), paths.end());

  for (const auto& path : paths) {
    int fd = open(path.c_str(), O_RDWR | O_NONBLOCK);
    if (fd < 0) continue;
    struct v4l2_capability cap;
    std::memset(&cap, 0, sizeof(cap));
    if (xioctl(fd, VIDIOC_QUERYCAP, &cap) == 0) {
      const uint32_t caps = (cap.capabilities & V4L2_CAP_DEVICE_CAPS)
                                ? cap.device_caps
                                : cap.capabilities;
      if ((caps & V4L2_CAP_VIDEO_CAPTURE) && (caps & V4L2_CAP_STREAMING)) {
        FlValue* map = fl_value_new_map();
        fl_value_set_string_take(map, "id", fl_value_new_string(path.c_str()));
        const char* card = reinterpret_cast<const char*>(cap.card);
        std::string label =
            (card && card[0] != '\0') ? std::string(card) : path;
        fl_value_set_string_take(map, "name",
                                 fl_value_new_string(label.c_str()));
        fl_value_set_string_take(map, "backend", fl_value_new_string("v4l2"));
        fl_value_append_take(result, map);
      }
    }
    close(fd);
  }
  return result;
}

static FlValue* open_camera(StageViewCameraPluginState* st,
                            const std::string& device_id, int req_w, int req_h,
                            int req_fps) {
  stop_camera(st);
  if (device_id.empty()) return fl_value_new_null();

  int fd = open(device_id.c_str(), O_RDWR | O_NONBLOCK);
  if (fd < 0) return fl_value_new_null();

  // Prefer MJPEG for high-res 1080p/4K UVC bandwidth efficiency; fallback YUYV.
  struct v4l2_format fmt;
  std::memset(&fmt, 0, sizeof(fmt));
  fmt.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
  fmt.fmt.pix.width = static_cast<uint32_t>(req_w > 0 ? req_w : 1920);
  fmt.fmt.pix.height = static_cast<uint32_t>(req_h > 0 ? req_h : 1080);
  fmt.fmt.pix.pixelformat = V4L2_PIX_FMT_MJPEG;
  fmt.fmt.pix.field = V4L2_FIELD_NONE;

  if (xioctl(fd, VIDIOC_S_FMT, &fmt) < 0 ||
      fmt.fmt.pix.pixelformat != V4L2_PIX_FMT_MJPEG) {
    std::memset(&fmt, 0, sizeof(fmt));
    fmt.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    fmt.fmt.pix.width = static_cast<uint32_t>(req_w > 0 ? req_w : 1280);
    fmt.fmt.pix.height = static_cast<uint32_t>(req_h > 0 ? req_h : 720);
    fmt.fmt.pix.pixelformat = V4L2_PIX_FMT_YUYV;
    fmt.fmt.pix.field = V4L2_FIELD_NONE;
    if (xioctl(fd, VIDIOC_S_FMT, &fmt) < 0) {
      close(fd);
      return fl_value_new_null();
    }
  }

  if (req_fps > 0) {
    struct v4l2_streamparm parm;
    std::memset(&parm, 0, sizeof(parm));
    parm.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    parm.parm.capture.timeperframe.numerator = 1;
    parm.parm.capture.timeperframe.denominator = static_cast<uint32_t>(req_fps);
    xioctl(fd, VIDIOC_S_PARM, &parm);
  }

  struct v4l2_requestbuffers req;
  std::memset(&req, 0, sizeof(req));
  req.count = 4;
  req.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
  req.memory = V4L2_MEMORY_MMAP;
  if (xioctl(fd, VIDIOC_REQBUFS, &req) < 0 || req.count < 2) {
    close(fd);
    return fl_value_new_null();
  }

  st->mmap_buffers.resize(req.count);
  for (uint32_t i = 0; i < req.count; ++i) {
    struct v4l2_buffer buf;
    std::memset(&buf, 0, sizeof(buf));
    buf.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    buf.memory = V4L2_MEMORY_MMAP;
    buf.index = i;
    if (xioctl(fd, VIDIOC_QUERYBUF, &buf) < 0) {
      close(fd);
      st->mmap_buffers.clear();
      return fl_value_new_null();
    }
    void* mem =
        mmap(nullptr, buf.length, PROT_READ | PROT_WRITE, MAP_SHARED, fd,
             buf.m.offset);
    if (mem == MAP_FAILED) {
      close(fd);
      st->mmap_buffers.clear();
      return fl_value_new_null();
    }
    st->mmap_buffers[i] = MmapBuffer{mem, buf.length};
    xioctl(fd, VIDIOC_QBUF, &buf);
  }

  enum v4l2_buf_type type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
  if (xioctl(fd, VIDIOC_STREAMON, &type) < 0) {
    for (const auto& b : st->mmap_buffers) munmap(b.start, b.length);
    st->mmap_buffers.clear();
    close(fd);
    return fl_value_new_null();
  }

  st->fd = fd;
  st->pixel_format = fmt.fmt.pix.pixelformat;
  {
    std::lock_guard<std::mutex> lock(st->frame_mutex);
    st->width = static_cast<int>(fmt.fmt.pix.width);
    st->height = static_cast<int>(fmt.fmt.pix.height);
    st->front_buffer.assign(static_cast<size_t>(st->width) * st->height * 4, 0);
    st->back_buffer.assign(static_cast<size_t>(st->width) * st->height * 4, 0);
  }

  st->texture = STAGEVIEW_CAMERA_TEXTURE(
      g_object_new(stageview_camera_texture_get_type(), nullptr));
  st->texture->frame_mutex = &st->frame_mutex;
  st->texture->front_buffer = &st->front_buffer;
  st->texture->width = &st->width;
  st->texture->height = &st->height;

  fl_texture_registrar_register_texture(st->texture_registrar,
                                        FL_TEXTURE(st->texture));
  const int64_t texture_id = fl_texture_get_id(FL_TEXTURE(st->texture));

  st->upload_paused.store(false);
  st->running.store(true);
  st->worker = std::thread(capture_loop, st);

  FlValue* res = fl_value_new_map();
  fl_value_set_string_take(res, "textureId", fl_value_new_int(texture_id));
  fl_value_set_string_take(res, "width", fl_value_new_int(st->width));
  fl_value_set_string_take(res, "height", fl_value_new_int(st->height));
  return res;
}

static FlValue* capture_frame(StageViewCameraPluginState* st) {
  std::lock_guard<std::mutex> lock(st->frame_mutex);
  if (st->front_buffer.empty() || st->width <= 0 || st->height <= 0) {
    return fl_value_new_null();
  }
  FlValue* res = fl_value_new_map();
  fl_value_set_string_take(
      res, "rgba",
      fl_value_new_uint8_list(st->front_buffer.data(),
                              st->front_buffer.size()));
  fl_value_set_string_take(res, "width", fl_value_new_int(st->width));
  fl_value_set_string_take(res, "height", fl_value_new_int(st->height));
  return res;
}

static void method_call_cb(FlMethodChannel* channel, FlMethodCall* call,
                           gpointer user_data) {
  auto* st = static_cast<StageViewCameraPluginState*>(user_data);
  const gchar* method = fl_method_call_get_name(call);
  g_autoptr(FlMethodResponse) response = nullptr;

  if (std::strcmp(method, "listDevices") == 0) {
    g_autoptr(FlValue) devices = list_devices();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(devices));
  } else if (std::strcmp(method, "open") == 0) {
    FlValue* args = fl_method_call_get_args(call);
    std::string device_id;
    int w = 1920;
    int h = 1080;
    int fps = 30;
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* v_id = fl_value_lookup_string(args, "deviceId");
      if (v_id && fl_value_get_type(v_id) == FL_VALUE_TYPE_STRING) {
        device_id = fl_value_get_string(v_id);
      }
      FlValue* v_w = fl_value_lookup_string(args, "width");
      if (v_w && fl_value_get_type(v_w) == FL_VALUE_TYPE_INT) {
        w = static_cast<int>(fl_value_get_int(v_w));
      }
      FlValue* v_h = fl_value_lookup_string(args, "height");
      if (v_h && fl_value_get_type(v_h) == FL_VALUE_TYPE_INT) {
        h = static_cast<int>(fl_value_get_int(v_h));
      }
      FlValue* v_f = fl_value_lookup_string(args, "fps");
      if (v_f && fl_value_get_type(v_f) == FL_VALUE_TYPE_INT) {
        fps = static_cast<int>(fl_value_get_int(v_f));
      }
    }
    g_autoptr(FlValue) opened = open_camera(st, device_id, w, h, fps);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(opened));
  } else if (std::strcmp(method, "pauseUpload") == 0) {
    st->upload_paused.store(true);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "resumeUpload") == 0) {
    st->upload_paused.store(false);
    if (st->texture_registrar && st->texture) {
      fl_texture_registrar_mark_texture_frame_available(
          st->texture_registrar, FL_TEXTURE(st->texture));
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "captureFrame") == 0) {
    g_autoptr(FlValue) frame = capture_frame(st);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(frame));
  } else if (std::strcmp(method, "close") == 0) {
    stop_camera(st);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  fl_method_call_respond(call, response, nullptr);
}

static void destroy_plugin_state(gpointer user_data) {
  auto* st = static_cast<StageViewCameraPluginState*>(user_data);
  stop_camera(st);
  if (st->texture_registrar) g_object_unref(st->texture_registrar);
  if (st->channel) g_object_unref(st->channel);
  delete st;
}

void stageview_register_uvc_camera_plugin(FlPluginRegistry* registry) {
  g_autoptr(FlPluginRegistrar) registrar =
      fl_plugin_registry_get_registrar_for_plugin(registry,
                                                  "StageViewCameraPlugin");
  auto* st = new StageViewCameraPluginState();
  st->texture_registrar = FL_TEXTURE_REGISTRAR(
      g_object_ref(fl_plugin_registrar_get_texture_registrar(registrar)));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  st->channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar), "stageview/camera",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(st->channel, method_call_cb, st,
                                            destroy_plugin_state);
}
