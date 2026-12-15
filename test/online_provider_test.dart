import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:xiaodouyin/data/services/online_api_service.dart';
import 'package:xiaodouyin/providers/online_provider.dart';

class _FakeApi extends OnlineApiService {
  _FakeApi({this.failVideoCalls = const {}, this.imageDelayMs = const {}});

  final Set<int> failVideoCalls;
  final Map<String, int> imageDelayMs;
  final Map<String, int> calls = {};
  final Map<String, int> _inFlight = {};
  final Map<String, int> maxInFlight = {};
  int _imageCalls = 0;

  Future<T> _track<T>(String kind, Future<T> Function() body) async {
    calls[kind] = (calls[kind] ?? 0) + 1;
    final active = (_inFlight[kind] ?? 0) + 1;
    _inFlight[kind] = active;
    maxInFlight[kind] = math.max(maxInFlight[kind] ?? 0, active);
    try {
      return await body();
    } finally {
      _inFlight[kind] = (_inFlight[kind] ?? 1) - 1;
    }
  }

  @override
  Future<String> fetchVideoUrl(String categoryId) {
    final call = (calls['video'] ?? 0) + 1;
    return _track('video', () async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      if (failVideoCalls.contains(call)) {
        throw Exception('video fail #$call');
      }
      return 'https://example.test/video/$call.mp4';
    });
  }

  @override
  Future<String> fetchImageUrl(String categoryId) {
    _imageCalls++;
    final seq = _imageCalls;
    return _track('image', () async {
      final isFirst = calls['image'] == 1;
      final delay = imageDelayMs[categoryId] ?? 20;
      await Future<void>.delayed(
        Duration(milliseconds: isFirst ? 5 : delay),
      );
      return 'https://example.test/$categoryId/img_$seq.jpg';
    });
  }

  @override
  Future<bool> isMediaUrlAlive(String url) async => true;
}

void main() {
  test('视频初始化与翻页预加载并发请求且合并通知', () async {
    final api = _FakeApi();
    final provider = OnlineProvider(api);
    var notifications = 0;
    provider.addListener(() => notifications++);

    await provider.initVideoSwipeList('jk');
    expect(provider.videoUrlList.length, 3);
    expect(api.maxInFlight['video'], greaterThan(1));
    expect(notifications, 2);

    api.calls.clear();
    api.maxInFlight.clear();
    notifications = 0;
    await provider.onVideoPageChanged(1);
    expect(provider.videoUrlList.length, 6);
    expect(api.maxInFlight['video'], greaterThan(1));
    expect(notifications, 2);
  });

  test('视频首条失败进入错误态；后续失败保留已成功的结果', () async {
    final failFirst = OnlineProvider(_FakeApi(failVideoCalls: {1}));
    await failFirst.initVideoSwipeList('jk');
    expect(failFirst.error, isNotNull);
    expect(failFirst.videoUrlList, isEmpty);
    expect(failFirst.isLoading, isFalse);

    final failSecond = _FakeApi(failVideoCalls: {2});
    final partial = OnlineProvider(failSecond);
    await partial.initVideoSwipeList('jk');
    expect(partial.error, isNull);
    expect(partial.videoUrlList.length, 1);
    expect(partial.isLoading, isFalse);
  });

  test('图片后台补货并发请求且只通知一次', () async {
    final api = _FakeApi(imageDelayMs: {'meizi': 25});
    final provider = OnlineProvider(api);
    var notifications = 0;
    provider.addListener(() => notifications++);

    final init = provider.initImageSwipeList('meizi');
    await init;
    while (provider.imageUrlList.length < 6) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(provider.imageUrlList.length, 6);
    expect(api.maxInFlight['image'], greaterThan(1));
    expect(notifications, 3);
  });

  test('切换图片分类后，旧分类的后台补货不会污染新列表', () async {
    final api = _FakeApi(imageDelayMs: {'A': 120, 'B': 15});
    final provider = OnlineProvider(api);

    await provider.initImageSwipeList('A');
    expect(provider.imageUrlList.length, 1);
    // 此时 A 的后台补货仍在进行中，立即切换到 B
    await provider.initImageSwipeList('B');
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(provider.imageUrlList.length, 6);
    expect(provider.imageUrlList.every((u) => u.contains('/B/')), isTrue);

    // 等 A 的旧补货完成，列表仍应只有 B 的图片
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(provider.imageUrlList.length, 6);
    expect(provider.imageUrlList.every((u) => u.contains('/B/')), isTrue);
  });
}
