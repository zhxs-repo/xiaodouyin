Flutter 打包 APK 的关键是：**先生成 Android 签名密钥，再配置 Gradle 签名，最后执行 `flutter build apk --release`**。

### 1. 生成签名密钥

在项目外或 `android/` 目录下执行：

```bash
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

生成后记住：**keystore 路径、密码、别名、密码**，后面都要用到。

### 2. 创建 `android/key.properties`

在 `android/` 目录下新建 `key.properties`：

```properties
storePassword=你的密钥库密码
keyPassword=你的密钥密码
keyAlias=upload
storeFile=../upload-keystore.jks
```

`storeFile` 路径要指向真实的 `.jks` 文件。这个文件不要提交到 Git。

### 3. 配置 `android/app/build.gradle`

在 `android/app/build.gradle` 顶部添加：

```groovy
def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))
}
```

然后在 `android {}` 里配置：

```groovy
android {
    ...
    signingConfigs {
        release {
            keyAlias keystoreProperties['keyAlias']
            keyPassword keystoreProperties['keyPassword']
            storeFile file(keystoreProperties['storeFile'])
            storePassword keystoreProperties['storePassword']
        }
    }
    buildTypes {
        release {
            signingConfig signingConfigs.release
            shrinkResources true
            minifyEnabled true
            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'
        }
    }
}
```

如果用了 MethodChannel、原生 SDK 或反射，混淆后报错时要在 `proguard-rules.pro` 里补充 `-keep` 规则。

### 4. 执行打包

在项目根目录执行：

```bash
flutter clean
flutter pub get
flutter build apk --release
```

生成后的 APK 通常在：

```text
build/app/outputs/flutter-apk/app-release.apk
```

### 5. 常用打包命令

| 需求             | 命令                                                         | 说明                                 |
| ---------------- | ------------------------------------------------------------ | ------------------------------------ |
| 正式 APK         | `flutter build apk --release`                                | 包含所有架构，体积较大               |
| 按架构分包       | `flutter build apk --release --split-per-abi`                | 生成 arm64、arm32、x86_64 多个小 APK |
| Google Play 上架 | `flutter build appbundle --release`                          | 生成 `.aab` 文件                     |
| 仅 arm64         | `flutter build apk --release --target-platform android-arm64` | 适合只适配现代安卓手机               |

### 常见问题

- **打包失败**：先执行 `flutter doctor` 检查 Android 环境。
- **签名不生效**：确认 `buildTypes.release` 里写了 `signingConfig signingConfigs.release`。
- **路径报错**：Windows 下 `storeFile` 路径尽量用 `/`，不要用 `\\`。
- **安装失败**：不要安装 `app-debug.apk` 作为正式包，正式包要用 `app-release.apk`。
- **上架国内应用市场**：发布前检查 `versionCode`、包名、图标、权限、隐私合规和 APP 备案。

如果你是第一次打包，建议先用 `flutter build apk --release` 跑通流程；如果要上架 Google Play，用 `flutter build appbundle --release` 更合适。

------

