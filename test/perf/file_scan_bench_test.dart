import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:xiaodouyin/data/services/file_service.dart';

import 'perf_utils.dart';

/// 构造深度 3 的目录树：root/{g0..g4}/{s0..s9}/ep00000..，每个末级目录放一个视频和一个 txt。
Directory _buildFixture(int epDirs) {
  final root = Directory.systemTemp.createTempSync('xiaodouyin_scan_');
  for (var i = 0; i < epDirs; i++) {
    final group = p.join(root.path, 'g${i % 5}');
    final sub = p.join(group, 's${(i ~/ 5) % 10}');
    final ep = p.join(sub, 'ep${i.toString().padLeft(5, '0')}');
    Directory(ep).createSync(recursive: true);
    File(p.join(ep, 'video.mp4')).writeAsStringSync('x');
    File(p.join(ep, 'note.txt')).writeAsStringSync('x');
  }
  // 根目录放一个视频
  File(p.join(root.path, 'root.mp4')).writeAsStringSync('x');
  return root;
}

void main() {
  test('file_scan benchmark (Windows)', () async {
    const sizes = [100, 500, 1400];
    for (final target in sizes) {
      final root = _buildFixture(target);
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });

      final samples = <int>[];
      var folderCount = 0;
      var videoCount = 0;
      for (var run = 0; run < 3; run++) {
        final sw = Stopwatch()..start();
        final result = await FileService(customVideoDir: root.path)
            .scanVideoDirs(maxDepth: FileService.folderScanMaxDepth);
        sw.stop();
        samples.add(sw.elapsedMicroseconds);
        folderCount = result.length;
        videoCount = result.values.fold<int>(0, (sum, v) => sum + v.length);
      }
      final summary = summarizeMicros(samples);
      logPerf('file_scan', {
        'target_ep_dirs': target,
        'folders_found': folderCount,
        'videos_found': videoCount,
        ...summary.toJson(),
      });
      expect(folderCount, greaterThan(0));
      expect(videoCount, folderCount);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
