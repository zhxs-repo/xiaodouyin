import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/online_category.dart';

/// 播放页内切换分类的底部弹层（视频16类 / 图片5类共用）
class CategoryPickerSheet extends StatelessWidget {
  const CategoryPickerSheet({
    super.key,
    required this.title,
    required this.categories,
    required this.currentId,
    required this.onSelected,
  });

  final String title;
  final List<OnlineCategory> categories;
  final String? currentId;
  final ValueChanged<OnlineCategory> onSelected;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required List<OnlineCategory> categories,
    required String? currentId,
    required ValueChanged<OnlineCategory> onSelected,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => CategoryPickerSheet(
        title: title,
        categories: categories,
        currentId: currentId,
        onSelected: onSelected,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    // 弹层底色由 GlassContainer 按主题取黑纱/白纱，文字必须跟着切，
    // 否则浅色主题下白字落在白纱上几乎不可读
    final textColor = isDark ? Colors.white : colorScheme.onSurface;
    final mutedColor = isDark ? Colors.white70 : colorScheme.onSurfaceVariant;

    final maxHeight = MediaQuery.sizeOf(context).height * 0.62;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusXL),
          child: GlassContainer(
            decoration: GlassDecoration.strong,
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                    child: Row(
                      children: [
                        Text(
                          '$title (${categories.length})',
                          style: TextStyle(
                            color: textColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: Icon(Icons.close, color: textColor),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 16, 12),
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: categories.map((category) {
                            final isCurrent = category.id == currentId;
                            return _CategoryChip(
                              category: category,
                              isCurrent: isCurrent,
                              textColor: textColor,
                              mutedColor: mutedColor,
                              onTap: () {
                                Navigator.pop(context);
                                onSelected(category);
                              },
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.category,
    required this.isCurrent,
    required this.textColor,
    required this.mutedColor,
    required this.onTap,
  });

  final OnlineCategory category;
  final bool isCurrent;
  final Color textColor;
  final Color mutedColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // 底色由 textColor 反推半透明, 不依赖主题的 chip 默认底色,
    // 否则浅色主题下会出现白底白字
    final accent = AppTheme.primaryColor;
    return Material(
      color: isCurrent
          ? accent.withValues(alpha: 0.22)
          : textColor.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusFull),
            border: Border.all(
              color: isCurrent ? accent : textColor.withValues(alpha: 0.16),
              width: isCurrent ? 1.4 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isCurrent) ...[
                Icon(Icons.check, color: accent, size: 15),
                const SizedBox(width: 5),
              ],
              Text(
                category.name,
                style: TextStyle(
                  color: isCurrent ? accent : mutedColor,
                  fontSize: 13,
                  fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
