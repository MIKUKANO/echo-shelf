<p align="center"><img src="docs/tingyu.svg" width="88" alt="听屿"></p>
<h1 align="center">听屿 · Tingyu</h1>
<p align="center">把本地有声书和订阅节目放在同一个书架上。</p>
<p align="center">
  <a href="https://github.com/MIKUKANO/echo-shelf/releases/latest">下载 Android 版</a> ·
  <a href="https://github.com/MIKUKANO/echo-shelf-sources">音源仓库</a> ·
  <a href="docs/releases">版本记录</a>
</p>

## 开始听书

听屿是用 Flutter 开发的 Android 听书播放器。从 v0.8.5 开始，首次安装时仓库和远程音源列表均为空。使用本地文件无需订阅或登录。

| 想做什么 | 操作 |
| --- | --- |
| 听手机里的书 | 在「书架」导入本地有声书，选择包含音频的目录 |
| 添加网络内容 | 从[音源仓库复制订阅链接](https://github.com/MIKUKANO/echo-shelf-sources#一键复制订阅链接)，打开「音源 → 添加仓库」，粘贴链接，点「添加并同步」，再安装需要的音源 |
| 找书 | 在「发现」切换音源、搜索或浏览分类和榜单。栏目随音源提供的内容变化 |
| 整理书架 | 在列表向左滑动即可移出。封面、列表和立体书架也支持长按管理。移出后可撤销，保留缓存、文件和收听进度 |
| 继续收听 | 点击书架「继续收听」卡片的封面可从上次位置播放，点击书名可查看详情 |
| 查看云端书目 | 在「书架」点音源名旁的「我的收藏」或「最近收听」。支持的栏目由音源声明，点开后才加载，可批量加入本地书架 |
| 登录音源 | 在「音源」打开已安装音源的配置。按音源支持情况选择密码、短信或网页登录。第三方授权入口由音源网站提供 |
| 调整收听方式 | 在播放器选择倍速、跳过片头片尾，在「我的 → 播放设置」调整快进快退时长 |
| 离线收听 | 在书籍详情选择章节缓存，在「我的 → 离线缓存 → 缓存位置」选择目录 |
| 更新应用 | 在「我的 → 检查更新」下载适合当前设备的安装包，按系统提示安装 |

### 封面与书籍资料

本地书库推荐每本书一个目录，放入音频、`cover.jpg` 和可选的 `metadata.json`。听屿能读取 Audiobookshelf 的常用书籍字段，也能从 `metadata.opf` 或 `content.opf` 补齐资料。已有目录更新资料后，重新导入即可。参见[目录示例与离线缓存说明](docs/book-metadata.md)。

### 升级与数据

- **应用和音源分别更新。** 覆盖升级正式版会保留原有订阅、书架和缓存。若缺少分类、榜单，或提示旧音源不兼容，请进入「音源」刷新仓库，再点对应音源的「更新」。
- 移除仓库会停止从该地址接收更新，已安装音源可以继续使用。卸载音源会清除应用为其保存的配置和登录信息，保留书架和离线缓存。
- 自定义目录请在系统选择器内选一个可写子目录。切换位置后，已有文件可在离线缓存页选择「整理到当前目录」。
- 正式版覆盖更新需要相同包名和签名。体验版与正式版分别存储数据。

## 本地开发

客户端可独立构建。客户端支持的音源接口见[音源接口契约](docs/SOURCE_SPEC.md)，音源仓库的清单、协议和调试步骤见[音源开发指南](https://github.com/MIKUKANO/echo-shelf-sources/blob/main/docs/DECLARATIVE_SOURCE_SPEC.md)。

使用 Flutter stable、Android SDK 和 JDK 21。Windows 下建议将工程放在纯英文路径，避免 Android Gradle 插件拒绝构建。

```sh
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter run
```

[Android 工作流](.github/workflows/android-ci.yml)负责检查、测试、构建和验签。发版时同步递增 `pubspec.yaml` 与 `lib/core/update/app_version.dart` 的版本号和构建号，并在 `docs/releases/` 添加更新说明。相同版本的主分支提交只生成构建产物。

## 致谢

- 感谢作者 [mikufoxxx](https://github.com/mikufoxxx) 的开源项目 [Wenku8_Flutter](https://github.com/mikufoxxx/Wenku8_Flutter)（基于 [MewX/light-novel-library_Wenku8_Android](https://github.com/MewX/light-novel-library_Wenku8_Android)），本项目的磨砂玻璃交互与排版风格深受启发。
