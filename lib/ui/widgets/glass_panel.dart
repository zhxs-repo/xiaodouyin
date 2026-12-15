import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

/// 玻璃面板在深浅主题下的文字配色。
class GlassPanelColors {
  final bool isDark;
  final Color text;
  final Color muted;
  final Color faint;

  const GlassPanelColors({
    required this.isDark,
    required this.text,
    required this.muted,
    required this.faint,
  });

  factory GlassPanelColors.of(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    return GlassPanelColors(
      isDark: isDark,
      text: isDark ? Colors.white : colorScheme.onSurface,
      muted: isDark ? Colors.white70 : colorScheme.onSurfaceVariant,
      faint: isDark ? Colors.white54 : colorScheme.onSurfaceVariant,
    );
  }
}

/// 玻璃列表/侧栏面板标题栏。
class GlassPanelHeader extends StatelessWidget {
  final String title;
  final VoidCallback onClose;

  const GlassPanelHeader({
    super.key,
    required this.title,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final colors = GlassPanelColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(color: colors.text, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          IconButton(
            onPressed: onClose,
            icon: Icon(Icons.close, color: colors.text),
          ),
        ],
      ),
    );
  }
}

/// 玻璃面板中的列表项：统一选中态、图标和文字配色。
class GlassPanelTile extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final double subtitleFontSize;
  final String? trailingText;
  final VoidCallback? onTap;

  const GlassPanelTile({
    super.key,
    required this.selected,
    required this.icon,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.subtitleFontSize = 11,
    this.trailingText,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = GlassPanelColors.of(context);
    return ListTile(
      selected: selected,
      selectedTileColor: AppTheme.primaryColor.withValues(alpha: 0.16),
      dense: true,
      leading: Icon(
        icon,
        color: selected ? AppTheme.primaryColor : colors.faint,
        size: 20,
      ),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: selected ? colors.text : colors.muted,
          fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          fontSize: 13,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: subtitleColor ?? colors.faint,
                fontSize: subtitleFontSize,
              ),
            ),
      trailing: trailingText == null
          ? null
          : Text(
              trailingText!,
              style: TextStyle(color: colors.faint, fontSize: 11),
            ),
      onTap: onTap,
    );
  }
}
