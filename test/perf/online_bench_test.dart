import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:xiaodouyin/data/services/online_api_service.dart';
import 'package:xiaodouyin/providers/online_provider.dart';

import 'perf_utils.dart';

class _SimulatedApi extends OnlineApiService {
  _SimulatedApi({this.firstImageDead = false});

  final Duration rtt = const Duration(milliseconds: 150);
  final bool firstImageDead;
  final Map<String, int> calls = {};
  final Map<String, int> inFlight = {};
  final Map<String, int> maxInFlight = {};
  int _imageSeq = 0;

  void resetCounters() {
    calls.clear();
    inFlight.clear();
    maxInFlight.clear();
  }

  Future<T> _simulate<T>(String kind, T Function() result) async {
    calls[kind] = (calls[kind] ?? 0) + 1;
    final active = (inFlight[kind] ?? 0) + 1;
    inFlight[kind] = active;
    maxInFlight[kind] = math.max(maxInFlight[kind] ?? 0, active);
    await Future<void>.delayed(rtt);
    inFlight[kind] = active - 1;
    return result();
  }

  @override
  Future<String> fetchVideoUrl(String categoryId) =>
      _simulate('video', () => 'https://example.test/video/video_num_${calls['video']}.mp4');

  @override
  Future<String> fetchImageUrl(String categoryId) =>
      _simulate('image', () {
        _imageSeq++;
        final bad = firstImageDead && _imageSeq <= 3;
        return 'https://example.test/image/${bad ? 'bad' : 'ok'}_img_$_imageSeq.jpg';
      });

  @override
  Future<bool> isMediaUrlAlive(String url) =>
      _simulate('head', () => !url.contains('/bad_'));
}

Future<void> _waitFor(bool Function() condition, {Duration timeout = const Duration(seconds: 8)}) async {
  final sw = Stopwatch()..start();
  while (!condition()) {
    if (sw.elapsed > timeout) {
      throw TimeoutException('waitFor timeout after ${sw.elapsedMilliseconds}ms');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  test('online video init & preload benchmark (simulated 150ms RTT)', () async {
    final api = _SimulatedApi();
    final provider = OnlineProvider(api);
    var notifyCount = 0;
    provider.addListener(() => notifyCount++);

    final sw = Stopwatch()..start();
    await provider.initVideoSwipeList('jk', categoryName: 'JK');
    sw.stop();
    logPerf('online_video_init', {
      'rtt_ms': api.rtt.inMilliseconds,
      'elapsed_ms': double.parse((sw.elapsedMicroseconds / 1000).toStringAsFixed(2)),
      'list_length': provider.videoUrlList.length,
      'video_calls': api.calls['video'] ?? 0,
      'max_in_flight': api.maxInFlight['video'] ?? 0,
      'notify_count': notifyCount,
    });
    expect(provider.videoUrlList.length, 3);

    api.resetCounters();
    notifyCount = 0;
    final sw2 = Stopwatch()..start();
    await provider.onVideoPageChanged(1);
    sw2.stop();
    logPerf('online_video_preload', {
      'rtt_ms': api.rtt.inMilliseconds,
      'elapsed_ms': double.parse((sw2.elapsedMicroseconds / 1000).toStringAsFixed(2)),
      'list_length': provider.videoUrlList.length,
      'video_calls': api.calls['video'] ?? 0,
      'max_in_flight': api.maxInFlight['video'] ?? 0,
      'notify_count': notifyCount,
    });
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('online image init + first 6 benchmark (simulated 150ms RTT)', () async {
    final api = _SimulatedApi();
    final provider = OnlineProvider(api);
    var notifyCount = 0;
    provider.addListener(() => notifyCount++);

    final sw = Stopwatch()..start();
    final initFuture = provider.initImageSwipeList('meizi', categoryName: '妹子');
    await _waitFor(() => provider.imageUrlList.isNotEmpty);
    final firstMs = sw.elapsedMicroseconds;
    await initFuture;
    await _waitFor(() => provider.imageUrlList.length >= 6);
    final sixMs = sw.elapsedMicroseconds;
    await Future<void>.delayed(const Duration(milliseconds: 30));

    logPerf('online_image_init', {
      'rtt_ms': api.rtt.inMilliseconds,
      'first_image_ms': double.parse((firstMs / 1000).toStringAsFixed(2)),
      'first_six_ms': double.parse((sixMs / 1000).toStringAsFixed(2)),
      'list_length': provider.imageUrlList.length,
      'image_calls': api.calls['image'] ?? 0,
      'head_calls': api.calls['head'] ?? 0,
      'max_in_flight': api.maxInFlight['image'] ?? 0,
      'notify_count': notifyCount,
    });
    expect(provider.imageUrlList.length, greaterThanOrEqualTo(6));
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('online image dead-link retry benchmark (simulated 150ms RTT)', () async {
    final api = _SimulatedApi(firstImageDead: true);
    final provider = OnlineProvider(api);
    final sw = Stopwatch()..start();
    await provider.initImageSwipeList('meizi', categoryName: '妹子');
    sw.stop();
    logPerf('online_image_dead_link_init', {
      'rtt_ms': api.rtt.inMilliseconds,
      'elapsed_ms': double.parse((sw.elapsedMicroseconds / 1000).toStringAsFixed(2)),
      'image_calls': api.calls['image'] ?? 0,
      'head_calls': api.calls['head'] ?? 0,
      'has_error': provider.error != null,
      'list_length': provider.imageUrlList.length,
    });
  }, timeout: const Timeout(Duration(minutes: 1)));
}
