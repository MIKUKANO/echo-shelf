# EchoShelf · 回声书架

一款面向有声书与播客的模块化 **Flutter** 客户端，视觉与交互借鉴 [Wenku8_Flutter](https://github.com/MIKUKANO/Wenku8_Flutter) 的克制排版与磨砂玻璃美学，音源采用类似 Mihon 的**独立仓库订阅制**。

## 核心设计

- **本体与音源解耦**：
  - 本体仓库（本仓库）：`https://github.com/MIKUKANO/echo-shelf`
  - 官方音源订阅仓库：`https://github.com/MIKUKANO/echo-shelf-sources`
  - 默认订阅地址：`https://raw.githubusercontent.com/MIKUKANO/echo-shelf-sources/main/index.min.json`
- **模块化代码结构**：
  - `lib/core/theme/`：纸感/护眼双色板、排版尺度与 `GlassSurface` / `GlassDock` 磨砂玻璃组件
  - `lib/core/models/`：书籍、章节、播放进度与源清单模型
  - `lib/core/source/`：`AudioSourceProvider` 统一音源接口、`SourceCredentialStore` 凭证存储抽象、订阅仓库注册表
  - `lib/features/`：书架（`bookshelf`）、发现（`discover`）、音源订阅（`sources`）、播放器（`player`）、设置（`settings`）
- **原账号权益模式**：支持源级声明式鉴权配置（`auth.mode` 与 `auth.fields`），凭证仅保存在本地安全存储，用于访问账号自身权限内的资源。

## 模块化路线图

1. **Step 1（已完成）**：双仓库初始化、模块化工程骨架、源协议规范、GitHub Actions 自动构建 Android APK。
2. **Step 2**：打磨借鉴 `Wenku8_Flutter` 的书架与详情 UI、接入订阅仓库真实网络拉取与本地音频库（MP3 / M4B / FLAC）扫描。
3. **Step 3**：基于 `just_audio` + `audio_service` 实现后台播放、锁屏控制、倍速、跳过片头片尾与定时关闭。
4. **Step 4**：本地 SQLite 书架与进度持久化、离线章节缓存管理与 WebDAV/备份同步。

## GitHub Actions 自动构建

每次推送至 `main` 分支或触发 `workflow_dispatch`，GitHub Actions 会自动执行：
1. `flutter analyze`
2. `flutter test`
3. `flutter build apk --release --split-per-abi`

构建完成后可在仓库 **Actions** 页面下载 `echo-shelf-android-apk` 产物；推送 `v*` 标签会自动创建 GitHub Release 并附带 APK。
