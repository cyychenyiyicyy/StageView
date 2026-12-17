import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../gallery/photo_models.dart';
import '../../state/stage_controller.dart';

/// Right-side collapsible MD3 drawer displaying captured photos in a single
/// high-clarity 16:9 column.
///
/// Clicking any photo replaces the main canvas directly; the selected card
/// displays a clear translucent mask ("正在查看 · 再次点击返回实时画面"), and
/// clicking it again immediately returns to the live camera stream.
class StagePhotoDrawer extends StatelessWidget {
  const StagePhotoDrawer({super.key, required this.controller});

  final StageController controller;

  static const double expandedWidth = 244.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isOpen = controller.isDrawerOpen;
    final photos = controller.photos;

    return AnimatedContainer(
      key: const ValueKey<String>('photo_drawer'),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: isOpen ? expandedWidth : 0.0,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(
          left: BorderSide(
            color: isOpen
                ? cs.outlineVariant.withValues(alpha: 0.35)
                : Colors.transparent,
          ),
        ),
      ),
      child: OverflowBox(
        minWidth: expandedWidth,
        maxWidth: expandedWidth,
        alignment: Alignment.topLeft,
        child: Column(
          children: <Widget>[
            // Drawer Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.photo_library_outlined,
                    size: 18,
                    color: cs.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '已拍摄照片',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: cs.secondaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${photos.length} 张',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: cs.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              color: cs.outlineVariant.withValues(alpha: 0.25),
            ),

            // Photo List or Empty State
            Expanded(
              child: photos.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.add_a_photo_outlined,
                              size: 36,
                              color: cs.onSurfaceVariant.withValues(alpha: 0.5),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '还没有拍摄照片',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '点击底部「拍照」捕获高清原帧，\n每张照片均支持独立批注与瞬切',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: cs.onSurfaceVariant.withValues(
                                  alpha: 0.7,
                                ),
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: photos.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (BuildContext context, int index) {
                        final photo = photos[index];
                        final isSelected =
                            controller.selectedPhotoId == photo.id;
                        return _PhotoCardTile(
                          key: ValueKey<String>('photo_card_${photo.id}'),
                          photo: photo,
                          isSelected: isSelected,
                          onTap: () =>
                              unawaited(controller.toggleSelectPhoto(photo.id)),
                          onDelete: () =>
                              unawaited(controller.deletePhoto(photo.id)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoCardTile extends StatelessWidget {
  const _PhotoCardTile({
    super.key,
    required this.photo,
    required this.isSelected,
    required this.onTap,
    required this.onDelete,
  });

  final CapturedPhoto photo;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strokeCount = photo.inkDocument.strokeCount;

    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected
                  ? cs.primary
                  : cs.outlineVariant.withValues(alpha: 0.35),
              width: isSelected ? 2.2 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // 16:9 Thumbnail + Selected Return Mask
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    if (photo.thumbBytes != null &&
                        photo.thumbBytes!.isNotEmpty)
                      Image.memory(
                        photo.thumbBytes!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      )
                    else
                      ColoredBox(
                        color: cs.surfaceContainerHighest,
                        child: Icon(
                          Icons.image_outlined,
                          color: cs.onSurfaceVariant,
                        ),
                      ),

                    // Clear translucent return mask when currently selected
                    if (isSelected)
                      Container(
                        key: ValueKey<String>('photo_mask_${photo.id}'),
                        color: const Color(0xB80D1526),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: cs.primary,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.replay_rounded,
                                    size: 13,
                                    color: cs.onPrimary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '正在查看',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: cs.onPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              '再次点击返回实时画面',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),

              // Footer metadata bar
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            photo.displayTitle,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isSelected ? cs.primary : cs.onSurface,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            photo.timeLabel,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (strokeCount > 0)
                      Container(
                        margin: const EdgeInsets.only(right: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.edit_rounded,
                              size: 11,
                              color: cs.onPrimaryContainer,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              '$strokeCount',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: cs.onPrimaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    IconButton(
                      key: ValueKey<String>('photo_delete_${photo.id}'),
                      tooltip: '删除照片',
                      visualDensity: VisualDensity.compact,
                      iconSize: 16,
                      onPressed: onDelete,
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
