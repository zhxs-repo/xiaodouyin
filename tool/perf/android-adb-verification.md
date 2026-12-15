# Android adb 验证记录

- 设备：XT2125-4（`192.168.5.4:37043`），Android 12，屏幕 1080x2520（应用横屏 2400x1080 区域）
- 安装包：`build/app/outputs/flutter-apk/app-profile.apk`（profile 构建，commit `238f3a9`）
- 包名：`com.xiaodouyin.xiaodouyin`

## 1. 权限延后启动验证

全新安装后首次启动（未授予任何权限），`adb shell screencap` 截图可见：

- 系统权限弹窗「是否允许xiaodouyin读写存储设备？」位于最上层
- 弹窗背后已经渲染出 Splash 页的「短视频模式 / 本地视频 · 沉浸式播放」「长视频模式」等入口卡片

说明 `main.dart` 的 `addPostFrameCallback` 生效：首帧先渲染，随后才弹出权限流程，权限申请不再阻塞 `runApp`。

> 注：未授权时 `am start -W` 的 TotalTime 为 8388 ms，是因为系统权限 Activity 占住启动 idle 等待，不是应用首帧耗时。

## 2. 已授权冷启动耗时

先通过 adb 授权并放开 MANAGE_EXTERNAL_STORAGE：

```powershell
adb shell pm grant com.xiaodouyin.xiaodouyin android.permission.READ_EXTERNAL_STORAGE
adb shell pm grant com.xiaodouyin.xiaodouyin android.permission.WRITE_EXTERNAL_STORAGE
adb shell appops set com.xiaodouyin.xiaodouyin MANAGE_EXTERNAL_STORAGE allow
```

5 次 `adb shell am start -W -S -n com.xiaodouyin.xiaodouyin/.MainActivity`：

| 轮次 | TotalTime | WaitTime |
|---|---:|---:|
| 1 | 612 ms | 616 ms |
| 2 | 610 ms | 615 ms |
| 3 | 620 ms | 624 ms |
| 4 | 605 ms | 609 ms |
| 5 | 614 ms | 616 ms |

## 3. 真实设备功能与掉帧验证

通过 adb 在 `/sdcard/Android/data/com.xiaodouyin.xiaodouyin/files/.视频文件` 构造夹具：201 个目录、500 个文件（`00_大目录` 含 300 个 `ep000.mp4` 等，`剧集000`~`剧集199` 各 1 个视频）。

- 点击 Splash「文件夹」后：`uiautomator dump` 识别到 `文件夹 (201)`、`00_大目录 300 个视频`、`剧集000 1 个视频` 等节点，目录扫描正常
- 打开文件夹页期间 `dumpsys gfxinfo`（点击前 reset）：**3 帧，Janky 0 (0.00%)，p50 9 ms / p90 15 ms / p99 15 ms**
- 点击 `00_大目录` 进入海报网格：识别到 `ep000.mp4`、`ep001.mp4`、`ep002.mp4` 等节点；**2 帧，Janky 0 (0.00%)，p50/p90/p99 9 ms**
- `adb logcat` 未见 `FATAL EXCEPTION` / `E/flutter` / `Unhandled Exception`
- 验证后已清理设备上的夹具与临时文件
