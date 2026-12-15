# Windows 性能基线（优化前）

- 日期：2026-12-16
- 平台：Windows 10 (10.0.26300.9457) x64
- Flutter：3.47.7 stable / Dart 3.13.5
- 微基准命令：`flutter test test/perf --reporter expanded`（debug JIT，同机相对对比）
- 集成基准命令：`flutter drive --driver=test_driver/integration_test.dart --target=integration_test/perf_test.dart -d windows --profile`

## 一、微基准结果

| 场景 | 指标 | 优化前 |
|---|---|---|
| 文件夹扫描（100 个末级目录，101 文件夹/101 视频） | 耗时 | median 130.45 ms（min 97.69 / max 172.89） |
| 文件夹扫描（500 个末级目录，501 文件夹/501 视频） | 耗时 | median 356.50 ms（min 332.26 / max 428.44） |
| 文件夹扫描（1400 个末级目录，1401 文件夹/1401 视频） | 耗时 | median 752.75 ms（min 740.23 / max 885.63） |
| 在线视频初始化（模拟 150ms RTT） | 耗时 / 请求数 / 最大并发 / notify | 456.12 ms / 3 / 1 / 2 |
| 在线视频翻页预加载（模拟 150ms RTT） | 耗时 / 请求数 / 最大并发 / notify | 455.47 ms / 3 / 1 / 4 |
| 在线图片初始化（模拟 150ms RTT） | 首图 / 前 6 张 / 图片请求 / HEAD / 最大并发 / notify | 306.29 ms / 1824.41 ms / 6 / 6 / 1 / 7 |
| 在线图片失效链接重试（模拟 150ms RTT） | 耗时 / 请求数 / HEAD / 是否报错 | 912.93 ms / 3 / 3 / true |
| 缩略图网格：父组件 10 次无关重建 | 可见项 / 总调用 / 额外调用 / 单项最多重复 / 额外比 | 9 / 99 / 90 / 11 / 10.0x |
| 缩略图文件名 MD5（5000 路径） | 每次耗时 | 2.12 us/路径（总 median 10.61 ms） |
| 弹幕 XML 解析（20000 条，约 1.43MB） | 耗时 | median 169.22 ms（min 116.00 / max 388.32） |

## 二、集成基准结果（Windows profile）

## 二、集成基准结果（Windows profile）

- 夹具：201 个目录 / 500 个文件（其中 `00_大目录` 含 300 个视频）
- 构建输出：`build\windows\x64\runner\Profile\xiaodouyin.exe`

| 阶段 | 指标 | 优化前 |
|---|---|---|
| App 启动到 Splash | 首帧耗时 / Splash 可见耗时 | 38.77 ms / 66.22 ms |
| App 启动帧（3 帧） | build p50/p90、raster p50/p90、总 p90、>16ms 帧 | 0.36 / 22.45 ms、21.11 / 41.56 ms、64.39 ms、3 |
| 打开文件夹页（201 目录/500 文件） | 列表可见耗时 | 359.87 ms |
| 文件夹页帧（10 帧） | build p50/p90、raster p50/p90、总 p90、>16ms 帧 | 5.28 / 18.82 ms、6.81 / 22.14 ms、87.12 ms、7 |
| 打开 300 视频海报网格 | 首项可见耗时 | 49.98 ms |
| 海报网格帧（3 帧） | build p50/p90、raster p50/p90、总 p90、>16ms 帧 | 4.76 / 7.09 ms、6.21 / 6.93 ms、35.24 ms、1 |

> 说明：集成基准在 profile 模式下通过 `flutter drive` 执行，首次运行可能受 shader/系统缓存影响；上表为完成全部流程的一次运行结果。

## 三、优化后对比（Windows）

### 微基准（同机、同命令，优化后复测）

| 场景 | 优化前 | 优化后 | 变化 |
|---|---|---|---|
| 文件夹扫描 100 末级目录 | 130.45 ms | 67.73 ms | 1.9x 更快（-48%） |
| 文件夹扫描 500 末级目录 | 356.50 ms | 239.90 ms | 1.5x 更快（-33%） |
| 文件夹扫描 1400 末级目录 | 752.75 ms | 495.16 ms | 1.5x 更快（-34%） |
| 在线视频初始化（150ms RTT） | 456.12 ms / 并发 1 / notify 2 | 159.17 ms / 并发 3 / notify 2 | 2.9x 更快 |
| 在线视频翻页预加载（150ms RTT） | 455.47 ms / 并发 1 / notify 4 | 152.16 ms / 并发 3 / notify 2 | 3.0x 更快，notify 减半 |
| 在线图片初始化（150ms RTT） | 首图 306.29 ms / 前 6 张 1824.41 ms / 并发 1 / notify 7 | 首图 308.87 ms / 前 6 张 609.86 ms / 并发 5 / notify 3 | 前 6 张 3.0x 更快，notify 由 7 降到 3 |
| 在线图片失效链接重试（150ms RTT） | 912.93 ms / 失败 | 910.54 ms / 失败 | 保持不变（仍保留 HEAD 校验与 3 次重试） |
| 缩略图网格：10 次无关重建触发调用 | 99 次（额外 90，单项最多 11 次） | 9 次（额外 0，单项 1 次） | 重复请求减少 90.9%，单项 11x |
| 缩略图文件名 MD5（5000 路径） | 2.12 us/路径 | 1.90 us/路径 | 噪声范围内 |
| 弹幕 XML 直接解析 20000 条 | 169.22 ms | 181.70 ms | 噪声范围内（直接 parse 仍在调用线程） |

> 弹幕文件加载：`DanmakuXmlParser.loadFile` 对超过 10 万字符的 XML 改用 `compute` 后台 isolate 解析，已用 3000 条弹幕文件回归验证（`test/danmaku_xml_load_test.dart`），主 isolate 不再被大文件解析阻塞。

### 集成基准（Windows profile，优化后两次运行）

| 阶段 | 优化前（基线一次） | 优化后（两次运行） | 说明 |
|---|---|---|---|
| 打开文件夹页（201 目录/500 文件） | 359.87 ms | 175.38 ms / 209.66 ms | 约 1.7~2.1x 更快 |
| 文件夹页加载期间帧数 | 10 帧 | 4~5 帧 | 等待期间产生的中间帧更少 |
| App 启动到 Splash 首帧 / Splash 可见 | 38.77 / 66.22 ms | 32.55 / 55.22 ms 与 57.34 / 80.77 ms | 单次运行噪声较大；集成测试直接 pump App，未覆盖 `main.dart` 权限延后逻辑 |
| 打开 300 视频海报网格 | 49.98 ms | 55.02 ms / 65.03 ms | Windows 无缩略图原生实现，此路径基本不变，差异在运行噪声范围内 |

## 四、优化项与代码位置

- `lib/main.dart`：权限申请从 `runApp` 之前移到首帧之后（`addPostFrameCallback`），避免启动被系统弹窗阻塞。
- `lib/ui/widgets/video_poster_card.dart`：`_VideoThumbnail` 改为 StatefulWidget 缓存 `Future`，父组件重建/无关 setState 不再重复请求缩略图；仅在 path 变化时重新请求。
- `lib/data/services/thumbnail_service.dart`：缓存目录 Future 复用（避免每次走 platform channel + exists）、同视频在途 Future 去重、`LinkedHashMap` 实现真正 LRU（命中移到末尾）、`generateBatch` 复用 `getThumbnail` 并限制并发；增加可注入测试构造参数。
- `lib/data/services/file_service.dart`：`scanVideoDirs` 同层目录 32 并发扫描（保持原有深度/目录数/隐藏目录/.nomedia 语义与结果顺序）。
- `lib/providers/online_provider.dart`：视频初始化与翻页预加载改为并发批量请求、图片后台补货改为并发批量请求并合并 notify；修复切换分类/串流时旧在途请求回写新列表的竞态（视频 category 校验、图片 session 校验）。
- `lib/data/services/danmaku_xml_parser.dart`：`loadFile` 对大文件使用 `compute` 后台 isolate 解析。
- 新增基准/回归测试：`test/perf/`、`test/thumbnail_service_test.dart`、`test/online_provider_test.dart`、`test/danmaku_xml_load_test.dart`、`integration_test/perf_test.dart`。

## 五、未覆盖/后续建议

- 权限弹窗延后启动的收益需在 Android 真机验证（当前 Windows 无法覆盖 mobile 权限流程）。
- Windows 无 `video_thumbnail` 原生实现，缩略图真实生成/缓存命中耗时需在 Android 真机补测。
- 图片首图仍保留一次 fetch + HEAD 校验（约 2 RTT，306→309ms 基本不变），这是为保证不把失效链接放进列表；若业务允许先展示后校验，可将首图降到约 1 RTT。
- 弹幕层 200ms 通知一次的动画平滑度、进度条高频重建等属于渲染帧耗时优化，Windows 集成基准噪声较大，建议 Android profile 模式用 DevTools 继续专项测量。
