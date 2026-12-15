import 'package:flutter/material.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';

/// 更轻质量 + 更高刚度 + 过阻尼的翻页物理，翻页更干脆。
class QuickerScrollPhysics extends BouncingScrollPhysics {
  const QuickerScrollPhysics({super.parent});

  @override
  QuickerScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return QuickerScrollPhysics(parent: buildParent(ancestor));
  }

  @override
  SpringDescription get spring => SpringDescription.withDampingRatio(
        mass: 0.2,
        stiffness: 300.0,
        ratio: 1.1,
      );
}

/// 播放页右侧竖排操作按钮：支持普通黑底圆按钮和玻璃样式。
class PlayerSideButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool isActive;
  final bool glass;
  final bool loading;

  const PlayerSideButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.isActive = false,
    this.glass = false,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final Widget iconWidget = loading
        ? const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
          )
        : Icon(
            icon,
            color: isActive ? colorScheme.primary : Colors.white,
            size: glass ? 22 : 24,
          );
    final badge = glass
        ? GlassContainer(
            decoration: GlassDecoration.subtle.copyWith(
              borderRadius: BorderRadius.circular(AppTheme.radiusFull),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: iconWidget,
          )
        : Container(
            decoration: const BoxDecoration(
              color: Colors.black38,
              shape: BoxShape.circle,
            ),
            padding: const EdgeInsets.all(10),
            child: iconWidget,
          );

    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          badge,
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: isActive ? colorScheme.primary : Colors.white70,
              fontSize: glass ? 10 : 11,
              fontWeight: glass ? FontWeight.w500 : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }
}

/// 玻璃圆形图标按钮（短视频播放页顶栏）。
class PlayerGlassIconButton extends StatefulWidget {
  final IconData icon;
  final String? tooltip;
  final VoidCallback onPressed;

  const PlayerGlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
  });

  @override
  State<PlayerGlassIconButton> createState() => _PlayerGlassIconButtonState();
}

class _PlayerGlassIconButtonState extends State<PlayerGlassIconButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final button = GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _pressed ? 0.9 : 1.0,
        duration: AppTheme.durFast,
        curve: AppTheme.curveStandard,
        child: GlassContainer(
          decoration: GlassDecoration.subtle.copyWith(
            borderRadius: BorderRadius.circular(AppTheme.radiusFull),
          ),
          padding: const EdgeInsets.all(8),
          child: Icon(widget.icon, color: Colors.white, size: 22),
        ),
      ),
    );
    if (widget.tooltip == null) return button;
    return Tooltip(message: widget.tooltip!, child: button);
  }
}

/// 播放倍速菜单按钮，支持玻璃样式和普通文字样式。
class PlayerSpeedButton extends StatelessWidget {
  final double rate;
  final ValueChanged<double> onSelected;
  final VoidCallback? onMenuOpen;
  final VoidCallback? onMenuClose;
  final bool glass;

  const PlayerSpeedButton({
    super.key,
    required this.rate,
    required this.onSelected,
    this.onMenuOpen,
    this.onMenuClose,
    this.glass = false,
  });

  @override
  Widget build(BuildContext context) {
    final button = PopupMenuButton<double>(
      onCanceled: onMenuClose,
      icon: glass
          ? GlassContainer(
              decoration: GlassDecoration.subtle.copyWith(
                borderRadius: BorderRadius.circular(AppTheme.radiusFull),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                '${rate}x',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          : Text(
              '${rate}x',
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
      onSelected: (value) {
        onMenuClose?.call();
        onSelected(value);
      },
      itemBuilder: (_) => AppConstants.playbackRates
          .map((r) => PopupMenuItem(value: r, child: Text('${r}x')))
          .toList(),
    );
    if (onMenuOpen == null) return button;
    return Listener(
      onPointerDown: (_) => onMenuOpen!(),
      child: button,
    );
  }
}

/// 按音量值选择图标。
IconData playerVolumeIcon(double volume) {
  if (volume <= 0) return Icons.volume_off_rounded;
  if (volume < 33) return Icons.volume_mute_rounded;
  if (volume < 66) return Icons.volume_down_rounded;
  return Icons.volume_up_rounded;
}

/// 播放器音量调节弹窗（桌面端）。
Future<void> showPlayerVolumeDialog(
  BuildContext context, {
  required double volume,
  required ValueChanged<double> onChanged,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => _PlayerVolumeDialog(
      initialVolume: volume,
      onChanged: onChanged,
    ),
  );
}

class _PlayerVolumeDialog extends StatefulWidget {
  final double initialVolume;
  final ValueChanged<double> onChanged;

  const _PlayerVolumeDialog({
    required this.initialVolume,
    required this.onChanged,
  });

  @override
  State<_PlayerVolumeDialog> createState() => _PlayerVolumeDialogState();
}

class _PlayerVolumeDialogState extends State<_PlayerVolumeDialog> {
  late double _volume = widget.initialVolume;

  void _update(double value) {
    setState(() => _volume = value);
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Material(
          color: Colors.transparent,
          child: GlassContainer(
            decoration: GlassDecoration.strong.copyWith(
              borderRadius: BorderRadius.circular(20),
            ),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(playerVolumeIcon(_volume), color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    const Text(
                      '音量',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${_volume.toInt()}%',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.7),
                        fontSize: 13,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _VolumeButton(
                      icon: Icons.volume_off_rounded,
                      onTap: () => _update(0),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 4,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                          overlayShape: SliderComponentShape.noOverlay,
                          activeTrackColor: primary,
                          inactiveTrackColor: Colors.white.withValues(alpha: 0.2),
                          thumbColor: primary,
                        ),
                        child: Slider(
                          value: _volume,
                          min: 0,
                          max: 100,
                          onChanged: _update,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    _VolumeButton(
                      icon: Icons.volume_up_rounded,
                      onTap: () => _update(100),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VolumeButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _VolumeButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(icon, color: Colors.white70, size: 18),
      ),
    );
  }
}
