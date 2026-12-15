import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/config_provider.dart';
import '../../providers/favorite_provider.dart';
import '../../providers/timer_provider.dart';
import '../../providers/resume_provider.dart';
import '../../providers/device_provider.dart';
import '../../providers/cultivation_provider.dart';
import '../../providers/danmaku_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/tutorial_util.dart';
import 'video_player_page.dart';
import 'long_video_player_page.dart';
import 'beauty_page.dart';
import 'online_page.dart';
import 'folder_home_page.dart';
import '../widgets/glass_entry_card.dart';
import 'settings_page.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with TickerProviderStateMixin {
  late final AnimationController _logoController;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoOpacity;
  late final AnimationController _cardsController;
  late final Animation<double> _cardsOpacity;
  late final Animation<Offset> _cardsOffset;

  @override
  void initState() {
    super.initState();
    _logoController = AnimationController(
      vsync: this,
      duration: AppTheme.durSlow,
    );
    _logoScale = CurvedAnimation(
      parent: _logoController,
      curve: AppTheme.curveEmphasized,
    );
    _logoOpacity = CurvedAnimation(
      parent: _logoController,
      curve: const Interval(0.2, 1.0, curve: AppTheme.curveEmphasized),
    );

    _cardsController = AnimationController(
      vsync: this,
      duration: AppTheme.durSlow,
    );
    _cardsOpacity = CurvedAnimation(
      parent: _cardsController,
      curve: AppTheme.curveEmphasized,
    );
    _cardsOffset = Tween<Offset>(begin: const Offset(0, 0.1), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _cardsController,
            curve: AppTheme.curveEmphasized,
          ),
        );

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _logoController.forward();
      await Future.delayed(const Duration(milliseconds: 200));
      _cardsController.forward();
      _initProviders();
      _checkStartupMode();
    });
  }

  @override
  void dispose() {
    _logoController.dispose();
    _cardsController.dispose();
    super.dispose();
  }

  void _initProviders() {
    _safeInit(() => context.read<ConfigProvider>().loadConfig());
    _safeInit(() => context.read<FavoriteProvider>().load());
    _safeInit(() => context.read<TimerProvider>().load());
    _safeInit(() => context.read<ResumeProvider>().load());
    _safeInit(() async => context.read<DeviceProvider>().initBattery());
    _safeInit(() => context.read<CultivationProvider>().load());
    _safeInit(() => context.read<DanmakuProvider>().load());
    final config = context.read<ConfigProvider>().config;
    context.read<DeviceProvider>().setVibrationEnabled(config.vibrationEnabled);
    context.read<ResumeProvider>().setEnabled(config.globalResumeEnabled);
  }

  void _safeInit(Future<void> Function() init) {
    init().then(
      (_) {},
      onError: (e) {
        debugPrint('Provider初始化失败: $e');
      },
    );
  }

  void _checkStartupMode() {
    final config = context.read<ConfigProvider>().config;
    if (config.defaultStartupMode != 'none') {
      Future.microtask(
        () => _navigateToMode(config.defaultStartupMode, replace: true),
      );
    }
  }

  /// replace=true 用于开机自动进入模式，此时不保留首页以便返回时退出
  void _navigateToMode(String mode, {bool replace = false}) {
    Widget page;
    switch (mode) {
      case 'video':
        page = const VideoPlayerPage();
        break;
      case 'longvideo':
        page = const LongVideoPlayerPage();
        break;
      case 'beauty':
        page = const BeautyPage();
        break;
      case 'online':
        page = const OnlinePage();
        break;
      default:
        return;
    }
    final route = MaterialPageRoute(builder: (_) => page);
    if (replace) {
      Navigator.pushReplacement(context, route);
    } else {
      Navigator.push(context, route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: Stack(
        children: [
          // 多色径向背景 + 模糊光斑
          Positioned.fill(
            child: CustomPaint(
              painter: _BackdropPainter(colorScheme: colorScheme),
              child: const SizedBox.expand(),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 32,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Logo (入场缩放)
                    ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.7,
                        end: 1.0,
                      ).animate(_logoScale),
                      child: FadeTransition(
                        opacity: _logoOpacity,
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: AppTheme.primaryGradient,
                            boxShadow: AppTheme.shadowGlow,
                          ),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            color: colorScheme.onPrimary,
                            size: 56,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 48),
                    // 模式卡片 (上滑淡入)
                    FadeTransition(
                      opacity: _cardsOpacity,
                      child: SlideTransition(
                        position: _cardsOffset,
                        child: Column(
                          children: [
                            GlassEntryCard(
                              icon: Icons.movie_outlined,
                              title: '短视频模式',
                              subtitle: '本地视频 / 沉浸式播放',
                              color: colorScheme.primary,
                              onTap: () => _navigateToMode('video'),
                            ),
                            const SizedBox(height: 14),
                            GlassEntryCard(
                              icon: Icons.smart_display_outlined,
                              title: '长视频模式',
                              subtitle: '单核播放 / 播放列表',
                              color: colorScheme.primary,
                              onTap: () => _navigateToMode('longvideo'),
                            ),
                            const SizedBox(height: 14),
                            GlassEntryCard(
                              icon: Icons.photo_library_outlined,
                              title: '图库模式',
                              subtitle: '本地图片 / 旋转与缩放',
                              color: colorScheme.tertiary,
                              onTap: () => _navigateToMode('beauty'),
                            ),
                            const SizedBox(height: 14),
                            GlassEntryCard(
                              icon: Icons.cloud_outlined,
                              title: '在线模式',
                              subtitle: '在线视频 / 在线图片',
                              color: colorScheme.secondary,
                              onTap: () => _navigateToMode('online'),
                            ),
                            const SizedBox(height: 14),
                            GlassEntryCard(
                              icon: Icons.folder_open_outlined,
                              title: '文件夹',
                              subtitle: '按目录浏览 / 剧集连播',
                              color: colorScheme.tertiary,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const FolderHomePage(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 4,
                      children: [
                        TextButton.icon(
                          onPressed: () => showTutorialDialog(context),
                          icon: const Icon(Icons.help_outline, size: 18),
                          label: const Text('操作教程'),
                          style: TextButton.styleFrom(
                            foregroundColor: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const SettingsPage(),
                            ),
                          ),
                          icon: const Icon(Icons.settings_outlined, size: 18),
                          label: const Text('全局设置'),
                          style: TextButton.styleFrom(
                            foregroundColor: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  final ColorScheme colorScheme;
  _BackdropPainter({required this.colorScheme});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    // 主色径向
    paint.shader = RadialGradient(
      center: const Alignment(-0.6, -0.8),
      radius: 1.0,
      colors: [
        colorScheme.primary.withValues(alpha: 0.25),
        colorScheme.primary.withValues(alpha: 0.0),
      ],
    ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, paint);
    // 三色径向
    paint.shader = RadialGradient(
      center: const Alignment(0.7, 0.2),
      radius: 0.9,
      colors: [
        colorScheme.tertiary.withValues(alpha: 0.20),
        colorScheme.tertiary.withValues(alpha: 0.0),
      ],
    ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, paint);
    paint.shader = RadialGradient(
      center: const Alignment(0.1, 0.9),
      radius: 0.8,
      colors: [
        colorScheme.secondary.withValues(alpha: 0.18),
        colorScheme.secondary.withValues(alpha: 0.0),
      ],
    ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter oldDelegate) =>
      oldDelegate.colorScheme != colorScheme;
}
