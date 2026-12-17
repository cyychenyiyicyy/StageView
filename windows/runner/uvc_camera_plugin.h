#ifndef RUNNER_UVC_CAMERA_PLUGIN_H_
#define RUNNER_UVC_CAMERA_PLUGIN_H_

#include <flutter/flutter_engine.h>

#include <memory>

namespace stageview {

class UvcCameraPlugin {
 public:
  explicit UvcCameraPlugin(flutter::FlutterEngine* engine);
  ~UvcCameraPlugin();

  UvcCameraPlugin(const UvcCameraPlugin&) = delete;
  UvcCameraPlugin& operator=(const UvcCameraPlugin&) = delete;

 private:
  class Impl;
  std::unique_ptr<Impl> impl_;
};

}  // namespace stageview

#endif  // RUNNER_UVC_CAMERA_PLUGIN_H_
