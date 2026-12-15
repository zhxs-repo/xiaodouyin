# 性能基准测试（tool/perf）

所有基准用例输出统一格式的单行日志，可直接收集：

```text
[PERF] {"scenario":"...","...":...}
```

## 命令

### 1. 微基准（Windows / 任意桌面平台，debug 测试 VM，用于相对对比）

```powershell
flutter test test/perf --reporter expanded
```

覆盖：

| 文件 | 场景 | 说明 |
|---|---|---|
| `test/perf/file_scan_bench_test.dart` | 文件夹扫描 | 临时目录夹具：100 / 500 / 1400 个末级目录，每目录 1 视频 + 1 txt |
| `test/perf/online_bench_test.dart` | 在线视频/图片编排 | 假 API 注入固定 150ms RTT，统计耗时、调用数、最大并发、通知次数、失效链接重试 |
| `test/perf/thumbnail_bench_test.dart` | 缩略图网格重建 | 统计父组件 10 次无关重建触发多少次 `getThumbnail` 调用；以及缩略图文件名 MD5 耗时 |
| `test/perf/danmaku_xml_bench_test.dart` | 弹幕 XML 解析 | 2 万条弹幕 XML，解析 3 次取中位数 |

### 2. Windows 桌面端集成基准（profile 模式）

```powershell
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/perf_test.dart -d windows --profile
```

覆盖：

- App 启动到 Splash 首帧 / Splash 可见耗时
- 打开文件夹页（夹具：201 个目录 / 500 个文件）到列表可见耗时
- 打开含 300 个视频的文件夹海报网格到首项可见耗时
- 各阶段 `FrameTiming` 的 build/raster p50/p90 与 >16ms 慢帧数

注意：

- Windows 上 `video_thumbnail` 无原生实现（`ThumbnailService.isSupported == false`），缩略图真实解码生成需在 Android 真机补测。
- `flutter test` 的 Dart VM 为 debug JIT，微基准绝对值仅供同机前后对比，不代表 release 性能。

## 埋点工具

`lib/core/utils/perf_trace.dart` 提供 `PerfTrace.sync/async/mark`，向 DevTools Timeline 写入事件；
加 `--dart-define=PERF_TRACE=true` 时同步输出 `PERF` 日志。

## Windows 构建环境说明

- `permission_handler_windows` 的 CMake 配置需要 `nuget.exe` 下载 `Microsoft.Windows.CppWinRT`。如果首次构建卡在 `Nuget.exe not found, trying to download or use cached version...`，把可用的 `nuget.exe` 加入 `PATH` 后重试即可。
