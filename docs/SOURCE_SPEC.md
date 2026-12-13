# EchoShelf Source Spec v1.1

EchoShelf 采用**订阅式音源仓库**架构，使 App 本体与具体音源定义分离维护、独立迭代。App 本体默认不预装任何远端音源，用户在「音源」页面订阅仓库并按需安装；本地音频扫描属于 App 内置能力，不作为音源列出。

## 1. 仓库索引格式（`index.min.json`）

订阅链接指向仓库根目录的 `index.min.json`（由音源仓库的 `scripts/build_index.py` 生成）：

```json
{
  "schemaVersion": 1,
  "repoName": "EchoShelf 官方音源仓库",
  "repoUrl": "https://github.com/MIKUKANO/echo-shelf-sources",
  "sources": [ ... ]
}
```

## 2. 音源清单字段（`SourceManifest`）

| 字段 | 类型 | 必填 | 说明 |
| :--- | :--- | :--- | :--- |
| `id` | `string` | 是 | 唯一标识，匹配 `^[a-z0-9][a-z0-9-]*$` |
| `name` | `string` | 是 | 音源显示名称 |
| `version` | `string` | 是 | 语义化版本号 |
| `lang` | `string` | 是 | 语言代码（如 `zh`、`en`） |
| `type` | `string` | 是 | `api_json` / `rss` / `opds` / `webdav` |
| `baseUrl` | `string` | 否 | 基础服务 URL |
| `description` | `string` | 是 | 简短描述 |
| `headers` | `map` | 否 | 发起 API 请求时附带的全局 HTTP 请求头 |
| `auth` | `object` | 否 | 鉴权、登录态检测与 WebView 登录配置 |
| `playback` | `object` | 否 | 离线下载能力、默认格式、流有效期、并发与多音质配置 |
| `endpoints` | `map` | 否 | 接口路径映射 |
| `rules` | `object` | 否 | v1.1 声明式 JSON 动作与字段映射规则 |

## 3. 源级独立鉴权与 WebView 登录（`auth`）

`auth` 支持 `none`、`header`、`cookie`、`basic`、`web_login` 模式，并支持扩展字段：

- `loginUrl` / `loginUserAgent`：内置 WebView 登录入口与 UA；
- `webView`：`allowExternalSchemes`（允许拉起外部 App）、`cookieDomains`、`successUrlPatterns`、`interceptRedirectHosts`；
- `checkEndpoint` / `logoutEndpoint` / `userInfoFields` / `expiredStatuses`：通用登录态校验与过期识别。

## 4. 声明式解析与多音质（`rules` & `playback`）

当 `type == "api_json"` 且包含 `rules` 时，本体自动使用通用 `DeclarativeApiSourceProvider` 驱动：

- 动作规则支持 `latest`、`search`、`detail`、`chapters`（支持按 `pageSize`/`maxPageSize` 自动分页）、`stream`；
- 字段映射支持点分路径（`data.detail`）、回退语法（`bestCover|cover`）与数组合并（`fatherTypeName,type`）；
- `stream` 支持 `{quality}` 音质参数占位符与 `rejectIfNonEmpty` 加密流拦截（如 `["ekey"]`）。

## 5. 本体 `AudioSourceProvider` 接口

- `search(query, {page})`
- `browseLatest({page})`
- `getDetail(bookId)`
- `getChapters(bookId)`
- `resolveStream(chapter)` -> 返回带可选请求头的 `AudioStreamSource`

## 6. QMC2 加密流解密（`playback.decryption`）

`api_json` 音源可在 `playback.decryption` 中声明 QMC2 解密能力：

```json
"decryption": {
  "enabled": true,
  "ekeyField": "ekey",
  "encryptedExtensions": ["mgg", "mflac", "mmp4"],
  "outputFormat": "auto"
}
```

- `ekey` 来自 `rules.stream` 的 `dataPath` 响应；支持裸 key、EncV1 与 `QQMusic EncV2,Key:` 双层封装。
- 音质档位可用 `requiresDecryption: true` 标记加密流；URL 扩展名命中 `encryptedExtensions` 时也会强制按加密流处理。
- `DeclarativeApiSourceProvider.resolveStream` 在本机解密到临时缓存后返回 `AudioStreamSource(isLocalFile: true)`；`DownloadManager` 会把该文件复制进离线缓存并记录，输出扩展名按解密后的音频头自动选择 `.mp3` / `.ogg` / `.flac` / `.m4a`。
- 流尾若带 TME 元数据尾（`musicex` 或 `QTag`）会在解密时自动剥离，只保留纯音频字节。
- 未声明 `decryption.enabled` 的旧客户端仍按 `rules.stream.rejectIfNonEmpty: ["ekey"]` 拒绝加密流。
