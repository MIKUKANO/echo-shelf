<img src="docs/tingyu.svg" width="88" alt="听屿">

# 听屿 · Tingyu


一款面向有声书与播客的模块化 **Flutter** 客户端，采用克制排版与独立订阅式音源架构。

## 核心设计

- **本体与音源解耦**：
  - 本体仓库（本仓库）：`https://github.com/MIKUKANO/echo-shelf`
  - 官方音源订阅仓库：`https://github.com/MIKUKANO/echo-shelf-sources`
  - 默认订阅地址：`https://raw.githubusercontent.com/MIKUKANO/echo-shelf-sources/main/index.min.json`
- **模块化代码结构**：
  - `lib/core/theme/`：纸感/护眼双色板、排版尺度、磨砂玻璃 Dock 与书籍封面卡片
  - `lib/core/models/`：书籍、章节、播放进度与源清单模型
  - `lib/core/storage/`：本地偏好、书架与源配置持久化
  - `lib/core/source/`：`AudioSourceProvider` 统一音源接口、仓库索引拉取、通用声明式 JSON 解析器及内置本地音频扫描
  - `lib/features/`：书架（`bookshelf`）、发现（`discover`）、书籍详情（`book_detail`）、音源订阅（`sources`）、播放器（`player`）、设置（`settings`）
- **源级独立鉴权**：支持声明式配置字段（`auth.mode` 与 `auth.fields`），凭证仅保存在本机。

## 开发路线

1. **Step 1（已完成）**：双仓库初始化、模块化工程骨架、源协议规范、GitHub Actions 自动构建 Android APK。
2. **Step 2（已完成）**：真实订阅仓库网络拉取、源配置弹窗、LibriVox / RSS / 本地音频目录解析、书架与书籍详情页。
3. **Step 3（已完成）**：基于 `just_audio` + `audio_service` 实现后台播放、锁屏控制、沉浸式全屏播放器、倍速、跳过片头片尾与断点记忆。
4. **Step 4（已完成）**：离线章节缓存与下载队列、播放历史记录、Android 原生文件夹选择与权限引导。
5. **Step 5（已完成）**：对齐 v1.1/v1.2 声明式音源规范（通用 JSON 解析器、WebView 网页登录、多音质选择、QMC2 加密流本机解密），分离内置本地音频库，默认零预装音源按需安装。
6. **Step 6（已完成）**：深度应用档案与牛奶玻璃视觉设计，重构全屏播放器、播放选项与自定义缓存目录。
7. **Step 7（已完成）**：方案 A 原创视觉与物理动效全面重构（弹簧可拖拽 `GlassDock`、3D 档案波浪书架 `ArchiveWaveShelf`、液态高光玻璃与果冻按压控件），并内置 GitHub Releases 检查更新。
8. **Step 8（v0.7.1）**：升级 App 内锁定直登与多方式凭据登录（防外部浏览器跳出 + 桌面扫码视图 + 剪贴板智能提取），统一音质为「低 / 中 / 高」与纯净标准格式展示，并修复底栏渐隐、顶栏叠字、波浪书架竖排书脊及大字体兼容显示问题。
9. **v0.8.0 · 听屿**：更新名称、应用图标、发现页和立体书架。支持在应用内下载并校验对应架构的安装包，再交给 Android 确认安装。

## GitHub Actions 自动构建

推送至 `main` 后，GitHub Actions 自动分析、测试、构建并验签。版本号和构建号都高于最新正式版时，自动创建对应标签并发布 GitHub Release，附三个 APK 和更新清单。相同版本的提交只更新 Actions 构建产物。新版本未提高构建号时会阻止发布。

发版时同步修改 `pubspec.yaml` 和 `lib/core/update/app_version.dart`，例如从 `0.8.0+10` 更新到 `0.8.1+11`。可在 `docs/releases/v0.8.1.md` 写更新说明。也支持在主分支手动运行工作流，或推送匹配版本号的标签。

正式构建使用 JDK 21、固定的 PKCS12 发布密钥和别名 `tingyu`。Actions 读取 `TINGYU_KEYSTORE_BASE64` 和 `TINGYU_STORE_PASSWORD`，本地构建读取 `TINGYU_STORE_FILE` 和 `TINGYU_STORE_PASSWORD`。请独立备份密钥和口令，保持包名与发布证书不变。更新时同步递增 pubspec 和 AppVersion 的版本号与构建号。CI 核对三个 APK 的证书并随正式版本发布 `tingyu-update.json`。

旧版使用了不同的调试证书。首次迁移前请保存本地数据，签名不一致时需要卸载旧版。后续请安装同一架构的正式包。

## 懒人听书加密音质联调

用真实账号 Cookie 可直接验证「接口 → ekey → 本机解密 → 标准音频」整条链路：

```bash
dart run tool/lrts_verify.dart --cookie "<m.lrts.me 的完整 Cookie>" --book <bookId> --quality 3
```

脚本会调用 `getListenPath`、按音源声明解密，输出 `.ogg` / `.flac` / `.m4a` 标准音频（存在 `ffprobe` 时自动校验）。`--section` 可指定章节序号，`--out` 可指定输出目录。

## 致谢

- 感谢作者 [mikufoxxx](https://github.com/mikufoxxx) 的开源项目 [Wenku8_Flutter](https://github.com/mikufoxxx/Wenku8_Flutter)（基于 [MewX/light-novel-library_Wenku8_Android](https://github.com/MewX/light-novel-library_Wenku8_Android)），本项目的磨砂玻璃交互与排版风格深受启发。
