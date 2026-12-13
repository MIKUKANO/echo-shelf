# EchoShelf Source Spec v1

EchoShelf 采用 Mihon 风格的**订阅式音源仓库**架构，使 App 本体与具体音源定义分离维护、独立迭代。

## 1. 仓库索引格式（`index.min.json`）

订阅链接指向仓库根目录的 `index.min.json`（由音源仓库的 `scripts/build_index.py` 生成）：

```json
{
  "schemaVersion": 1,
  "repoName": "EchoShelf Official Sources",
  "repoUrl": "https://github.com/MIKUKANO/echo-shelf-sources",
  "sources": [
    {
      "id": "librivox",
      "name": "LibriVox 公开有声书",
      "version": "1.0.0",
      "lang": "en",
      "type": "api_json",
      "baseUrl": "https://librivox.org/api/feed/audiobooks",
      "description": "公版领域免费有声书库。",
      "author": "EchoShelf",
      "iconUrl": "",
      "nsfw": false,
      "auth": {
        "mode": "none",
        "fields": []
      },
      "endpoints": {}
    }
  ]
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
| `author` | `string` | 否 | 维护者名称 |
| `iconUrl` | `string` | 否 | 图标 URL |
| `nsfw` | `bool` | 否 | 是否包含成人内容，默认 `false` |
| `auth` | `object` | 否 | 鉴权与用户配置声明 |
| `endpoints` | `map` | 否 | 声明式接口路径映射 |

## 3. 源级独立鉴权配置（`auth`）

为了支持需要账号权限或自定义参数的合规源（例如私人 WebDAV、自建 Audiobookshelf、带登录态的标准站点），清单可声明 `auth`：

```json
{
  "mode": "header",
  "loginUrl": "https://example.com/login",
  "fields": [
    {
      "key": "token",
      "label": "API Token",
      "secret": true,
      "required": true,
      "placeholder": "粘贴你的账号令牌"
    }
  ]
}
```

- `mode` 支持：`none`、`header`、`cookie`、`basic`、`web_login`。
- `secret: true` 的字段在本地会通过 `SourceCredentialStore` 加密持久化，不会写入明文日志或导出文件。
- 所有请求严格遵循原账号已有权限边界，不涉及 DRM 绕过或未授权访问。

## 4. 本体 `AudioSourceProvider` 接口

本体模块通过统一接口消费所有本地源与订阅源：

- `search(query, {page})`
- `browseLatest({page})`
- `getDetail(bookId)`
- `getChapters(bookId)`
- `resolveStream(chapterId)` -> 返回带可选请求头的 `AudioStreamSource`
