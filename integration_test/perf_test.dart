import 'dart:async';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiaodouyin/app.dart';
import 'package:xiaodouyin/data/services/storage_service.dart';

String _fmt(double ms) => ms.toStringAsFixed(2);

void _printPerf(String scenario, Map<String, Object?> fields) {
  final pairs = fields.entries.map((e) => '"${e.key}":${_jsonValue(e.value)}').join(',');
  // ignore: avoid_print
  print('[PERF] {"scenario":"$scenario",$pairs}');
}

String _jsonValue(Object? v) {
  if (v is num || v is bool) return '$v';
  if (v == null) return 'null';
  return '"${v.toString().replaceAll('"', '\\"')}"';
}

double _pct(List<int> micros, double p) {
  if (micros.isEmpty) return 0;
  final sorted = [...micros]..sort();
  final idx = ((sorted.length - 1) * p).round();
  return double.parse((sorted[idx] / 1000).toStringAsFixed(2));
}

void _reportFrames(String scenario, List<FrameTiming> timings) {
  final build = timings.map((t) => t.buildDuration.inMicroseconds).toList();
  final raster = timings.map((t) => t.rasterDuration.inMicroseconds).toList();
  final total = timings.map((t) => t.totalSpan.inMicroseconds).toList();
  final janky = timings.where((t) => t.totalSpan.inMilliseconds > 16).length;
  _printPerf(scenario, {
    'frames': timings.length,
    'build_p50_ms': _pct(build, 0.5),
    'build_p90_ms': _pct(build, 0.9),
    'raster_p50_ms': _pct(raster, 0.5),
    'raster_p90_ms': _pct(raster, 0.9),
    'total_p90_ms': _pct(total, 0.9),
    'slow_frames_gt16ms': janky,
  });
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final sw = Stopwatch()..start();
  while (!condition()) {
    if (sw.elapsed > timeout) {
      throw TimeoutException('pumpUntil timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 8));
    await tester.pump(const Duration(milliseconds: 8));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  testWidgets('windows desktop baseline flow', (tester) async {
    // ---------- 准备固定夹具 ----------
    final baseDir = await getApplicationSupportDirectory();
    final videoDir = Directory(p.join(baseDir.path, '.视频文件'));
    if (videoDir.existsSync()) videoDir.deleteSync(recursive: true);
    videoDir.createSync(recursive: true);
    final bigFolder = Directory(p.join(videoDir.path, '00_大目录'))..createSync();
    for (var i = 0; i < 300; i++) {
      final name = 'ep${i.toString().padLeft(3, '0')}.mp4';
      File(p.join(bigFolder.path, name)).writeAsStringSync('x');
    }
    for (var i = 0; i < 200; i++) {
      final folder = '剧集${i.toString().padLeft(3, '0')}';
      final dir = Directory(p.join(videoDir.path, folder))..createSync();
      File(p.join(dir.path, '01.mp4')).writeAsStringSync('x');
    }

    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.getInstance();

    final timings = <FrameTiming>[];
    void onTimings(List<FrameTiming> list) => timings.addAll(list);
    WidgetsBinding.instance.addTimingsCallback(onTimings);
    addTearDown(() {
      WidgetsBinding.instance.removeTimingsCallback(onTimings);
      try {
        if (videoDir.existsSync()) videoDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    // ---------- 1. 启动到 Splash 首帧 ----------
    timings.clear();
    final swStart = Stopwatch()..start();
    await tester.pumpWidget(App(storage: storage));
    final firstFrameMs = swStart.elapsedMicroseconds / 1000;
    await tester.pump(const Duration(milliseconds: 16));
    await _pumpUntil(tester, () => find.text('短视频模式').evaluate().isNotEmpty);
    final splashVisibleMs = swStart.elapsedMicroseconds / 1000;
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 16));
    _printPerf('app_startup', {
      'first_frame_ms': double.parse(_fmt(firstFrameMs)),
      'splash_visible_ms': double.parse(_fmt(splashVisibleMs)),
    });
    _reportFrames('app_startup_frames', timings);
    expect(find.text('文件夹'), findsOneWidget);

    // ---------- 2. 进入文件夹页（201 个目录，含 500 个文件） ----------
    timings.clear();
    final swFolder = Stopwatch()..start();
    await tester.tap(find.text('文件夹'));
    await tester.pump();
    await _pumpUntil(
      tester,
      () => find.textContaining('文件夹 (').evaluate().isNotEmpty,
    );
    final folderLoadMs = swFolder.elapsedMicroseconds / 1000;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 16));
    _printPerf('folder_home_load', {
      'folders': 201,
      'files': 500,
      'elapsed_ms': double.parse(_fmt(folderLoadMs)),
      'header_found': find.textContaining('文件夹 (').evaluate().isNotEmpty,
    });
    _reportFrames('folder_home_frames', timings);
    expect(find.text('00_大目录'), findsOneWidget);

    // ---------- 3. 打开 300 个视频的海报网格 ----------
    timings.clear();
    final swGrid = Stopwatch()..start();
    await tester.tap(find.text('00_大目录'));
    await tester.pump();
    await _pumpUntil(
      tester,
      () => find.text('ep000.mp4').evaluate().isNotEmpty,
    );
    final gridLoadMs = swGrid.elapsedMicroseconds / 1000;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 16));
    _printPerf('poster_grid_open', {
      'videos': 300,
      'elapsed_ms': double.parse(_fmt(gridLoadMs)),
      'first_item_visible': find.text('ep000.mp4').evaluate().isNotEmpty,
    });
    _reportFrames('poster_grid_frames', timings);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
