<p align="center"><img src="docs/tingyu.svg" width="88" alt="听屿"></p>
<h1 align="center">听屿 · Tingyu</h1>
<p align="center">把本地有声书和订阅节目放在同一个书架上。</p>
<p align="center">
  <a href="https://github.com/MIKUKANO/echo-shelf/releases/latest">下载 Android 版</a> ·
  <a href="docs/SOURCE_SPEC.md">音源协议</a> ·
  <a href="docs/releases">版本记录</a>
</p>

## 开始听书

听屿是用 Flutter 开发的 Android 听书播放器。从 v0.8.5 开始，首次安装时仓库和远程音源列表均为空。使用本地文件无需订阅或登录。

| 想做什么 | 操作 |
| --- | --- |
| 听手机里的书 | 在「书架」导入本地有声书，选择包含音频的目录 |
| 添加网络内容 | 打开「音源 → 添加仓库」，粘贴自己信任的 JSON 索引地址，点「添加并同步」，再安装需要的音源 |
| 找书 | 在「发现」切换音源、搜索或浏览分类和榜单。栏目随音源提供的内容变化 |
| 调整收听方式 | 在播放器选择倍速、跳过片头片尾，在「我的 → 播放设置」调整快进快退时长 |
| 离线收听 | 在书籍详情选择章节缓存，在「我的 → 离线缓存 → 缓存位置」选择目录 |
| 更新应用 | 在「我的 → 检查更新」下载适合当前设备的安装包，按系统提示安装 |

### 升级与数据

- **应用和音源分别更新。** 升级到 v0.8.5 后，原有订阅、书架和缓存会保留。若缺少分类、榜单，或提示旧音源不兼容，请进入「音源」刷新仓库，再点对应音源的「更新」。
- 移除仓库会停止从该地址接收更新，已安装音源可以继续使用。卸载音源会清除应用为其保存的配置和登录信息，保留书架和离线缓存。
- 自定义目录请在系统选择器内选一个可写子目录。切换位置后，已有文件可在离线缓存页选择「整理到当前目录」。
- 正式版覆盖更新需要相同包名和签名。体验版与正式版分别存储数据。

## 本体与音源如何分工

| 本体负责 | 音源清单负责 |
| --- | --- |
| 本地导入、书架、进度、系统媒体控制与下载队列 | 服务地址、栏目、榜单周期与字段映射 |
| JSON 规则解析、RSS 解析、仓库同步与配置存储 | 需要登录的操作、音质选择和章节地址 |
| 显示当前音源支持的功能 | 为当前服务提供实际可用的功能 |

本仓库不分发音源索引，也无需克隆其他仓库就能构建。新增站点、调整分类或修订接口字段，请优先修改独立维护的清单。只有通用能力不足时才扩展[音源协议](docs/SOURCE_SPEC.md)，同时补充兼容性测试。

## 本地开发

使用 Flutter stable、Android SDK 和 JDK 21。Windows 下建议将工程放在纯英文路径，避免 Android Gradle 插件拒绝构建。

```sh
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter run
```

需要检查一个外部仓库与本体的兼容性时，将索引保存到本地，执行下方离线测试。路径相对于应用项目根目录。

```sh
flutter test --dart-define=SOURCE_INDEX=../catalog/index.min.json test/source_isolation_test.dart
```

[Android 工作流](.github/workflows/android-ci.yml)负责检查、测试、构建和验签。发版时同步递增 `pubspec.yaml` 与 `lib/core/update/app_version.dart` 的版本号和构建号，并在 `docs/releases/` 添加更新说明。相同版本的主分支提交只生成构建产物。

## 致谢

- 感谢作者 [mikufoxxx](https://github.com/mikufoxxx) 的开源项目 [Wenku8_Flutter](https://github.com/mikufoxxx/Wenku8_Flutter)（基于 [MewX/light-novel-library_Wenku8_Android](https://github.com/MewX/light-novel-library_Wenku8_Android)），本项目的磨砂玻璃交互与排版风格深受启发。
