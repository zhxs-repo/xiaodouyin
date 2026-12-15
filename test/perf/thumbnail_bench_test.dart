import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:xiaodouyin/core/utils/path_utils.dart';
import 'package:xiaodouyin/data/models/video_item.dart';
import 'package:xiaodouyin/data/services/thumbnail_service.dart';
import 'package:xiaodouyin/ui/widgets/video_poster_card.dart';

import 'perf_utils.dart';

final Uint8List _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _FakeThumbnailService extends ThumbnailService {
  int calls = 0;
  final Map<String, int> callsByPath = {};

  @override
  Future<Uint8List?> getThumbnail(String videoPath) async {
    calls++;
    callsByPath[videoPath] = (callsByPath[videoPath] ?? 0) + 1;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return _pngBytes;
  }
}

void main() {
  testWidgets('thumbnail grid rebuild churn benchmark', (tester) async {
    final videos = List.generate(
      60,
      (i) => VideoItem(
        path: 'C:/videos/v$i.mp4',
        fileName: 'v$i.mp4',
        index: i,
      ),
    );
    final fake = _FakeThumbnailService();
    final rebuildTick = ValueNotifier<int>(0);

    await tester.pumpWidget(
      Provider<ThumbnailService>.value(
        value: fake,
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<int>(
              valueListenable: rebuildTick,
              builder: (_, _, _) => VideoPosterGrid(
                videos: videos,
                thumbnailEnabled: true,
                crossAxisCount: 3,
                titleBuilder: (v) => v.fileName,
                onTap: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final initialCalls = fake.calls;

    for (var i = 0; i < 10; i++) {
      rebuildTick.value++;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
    }
    final callsAfter10Rebuilds = fake.calls;
    final maxRepeats = fake.callsByPath.values.fold<int>(0, (m, v) => v > m ? v : m);

    logPerf('thumbnail_grid_rebuild', {
      'visible_items': initialCalls,
      'calls_after_10_unrelated_rebuilds': callsAfter10Rebuilds,
      'extra_calls_from_rebuilds': callsAfter10Rebuilds - initialCalls,
      'max_calls_per_item': maxRepeats,
      'extra_calls_ratio': initialCalls == 0
          ? 0
          : double.parse(((callsAfter10Rebuilds - initialCalls) / initialCalls).toStringAsFixed(2)),
    });
    expect(initialCalls, greaterThan(0));
    // 父组件无关重建不应再次触发缩略图请求
    expect(callsAfter10Rebuilds, initialCalls);
    expect(maxRepeats, 1);
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('thumbnail path hash cost microbenchmark', () {
    final paths = List.generate(5000, (i) => 'C:/videos/folder_${i % 30}/video_$i.mp4');
    final samples = <int>[];
    for (var run = 0; run < 5; run++) {
      final sw = Stopwatch()..start();
      var total = 0;
      for (final path in paths) {
        total += PathUtils.getSafeThumbnailName(path).length;
      }
      sw.stop();
      samples.add(sw.elapsedMicroseconds);
      expect(total, greaterThan(0));
    }
    final summary = summarizeMicros(samples);
    logPerf('thumbnail_name_hash', {
      'paths': paths.length,
      'per_path_us': double.parse(((summary.medianMs * 1000) / paths.length).toStringAsFixed(2)),
      ...summary.toJson(),
    });
  });
}
