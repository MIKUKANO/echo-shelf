# 听屿音源协议 · 索引版本 1

清单是 JSON 数据。客户端按 `type` 选择通用解析器，按声明的能力展示入口。音源 ID 只标识数据归属，不参与选择站点实现。清单不支持注入脚本、原生代码或自定义页面操作。

## 可直接解析的最小示例

以下使用示例域名，展示一个公开的书库。列表返回 `{"books":[{"id":"1","title":"示例"}]}`，章节返回 `{"tracks":[{"title":"第一章","audio":"https://media.example.org/1.mp3"}]}`。

```json
{
  "schemaVersion": 1,
  "repoName": "示例目录",
  "repoUrl": "https://example.org/catalog",
  "sources": [{
    "id": "example-books",
    "name": "示例书库",
    "version": "1.0.0",
    "lang": "zh",
    "type": "api_json",
    "description": "公开音频示例",
    "baseUrl": "https://example.org/api",
    "rules": {
      "latest": {"path": "/books?page={page}", "itemsPath": "books"},
      "chapters": {
        "path": "/book?id={bookId}",
        "itemsPath": "tracks",
        "fields": {"streamUrl": "audio"}
      }
    }
  }]
}
```

## 身份和升级

- `id` 匹配 `^[a-z0-9][a-z0-9-]*$`，禁止重复及保留值 `local-audio`。书架、进度和缓存依赖稳定的音源 ID、书籍 ID 和章节 ID。
- 同名 ID 首次按订阅顺序展示。安装后以实际订阅的索引地址绑定来源，清单里的 `repoUrl` 仅作说明。更新需来源、类型、`baseUrl` 一致且数字版本更高。服务迁移请使用新 ID 或由用户明确卸载重装。
- 旧版安装记录可从本地已缓存的唯一匹配仓库恢复归属。没有 `rules` 的旧 JSON 音源需要刷新仓库并更新。若多个仓库都提供同一 ID，请先核实来源。
- 本地音频由本体提供。`rss` 使用 `auth.fields` 中的 `feedUrl` 收集用户的订阅地址。`api_json` 需要 `baseUrl` 和 `rules`。旧 `endpoints` 仅保留兼容数据。

## JSON 动作

`path` 以单个斜线开头，追加到 `baseUrl` 后。动作返回 JSON 对象，列表用 `itemsPath`，单个对象用 `dataPath`，总数用 `totalPath`。支持点路径和数组下标，如 `books.0.sections`。字符串用 `a|b` 依次尝试，标签可用逗号合并多个路径。

| 动作 | 模板参数 | 返回内容 |
| --- | --- | --- |
| `latest`、`search` | `{page}`、`{pageSize}`、`{offset}`，搜索另有 `{query}` | 书籍数组 |
| `detail` | `{bookId}` | 书籍对象 |
| `chapters` | `{bookId}` 和分页参数 | 章节数组，无分页占位符时只请求一次 |
| `stream` | `{bookId}`、`{chapterId}`、`{section}`、`{quality}` | 包含 `url` 的对象，省略此动作时直接使用章节的 `streamUrl` |

- 页码和章节序号从 1 开始，偏移从 0 开始。映射 `fields` 的键是客户端字段名，值是响应字段路径。书籍至少需要 `id` 和 `title`。作者数组可用 `authors`、`authorFirst`、`authorLast`，章节数组可用 `chapterItems` 统计集数。
- 片头片尾用 `openingDurationSec`、`endingDurationSec` 表示秒，或用 `openingDurationMs`、`endingDurationMs` 表示毫秒。毫秒优先并向下取整。章节时长 `durationSec` 用秒。
- `auth.loginUrl` 与 API 使用同一 HTTPS 来源。配置 `checkEndpoint` 时通过服务验证登录，映射 `userInfoFields.userId` 时需有有效用户标识。公开动作默认不附加本机登录信息。仅在必要动作中声明 `requiresAuth: true`。禁止将真实凭据写入清单。
- `playback.qualities` 定义可选音质，`defaultQuality` 指向其中一个 ID。`strictAudio: true` 对下载结果检查音频文件头，拒绝过短或格式不能识别的响应。跨站媒体地址不可携带源站登录信息。

## 原生表单与账号信息

保留 `auth.mode = web_login` 和同源 `loginUrl`，旧客户端仍可使用网页。可选的 `auth.nativeLogin` 让新版客户端优先显示 Flutter 账号密码表单。它要求同源的 `termsUrl`、`privacyUrl`，相对路径 `path`，公开的腾讯验证码 `captchaAppId` 和 `fields` 字段名映射。只支持固定的 `base64_json` 格式。用户手动完成安全验证后，客户端以 HTTPS POST 提交映射后的 `account`、`password`、`ticket` 和 `random`。密码用 UTF-8 字节做 Base64 编码，传输安全由 HTTPS 提供。

登录和验证都要求明确的成功状态。客户端用返回的会话独立请求 `auth.checkEndpoint`，确认 `userInfoFields.userId` 有效后才替换本地登录信息。密码和验证结果不持久化。账号卡片支持 `nickname`、`avatarUrl`、`feeType`、`vipExpireMs`，字段可用竖线指定备用路径。

## 收听进度与实际时长

- 仅同时声明 `rules.recent` 和 `rules.progressSync` 的音源显示同步设置。用户自行开启进度同步，时长上报另行开启。两个选项均默认为关，更换会话后重置。
- 打开书籍详情后按 `recent` 发起鉴权 GET。按 `id` 和 `progressSync.match` 过滤记录。优先匹配 `chapterId`，缺失时按从 1 开始的 `lastSection` 匹配章节。位置 `lastPositionSec` 用秒。已有本机进度时，只有可比较且更新的 `updatedAt` 才能覆盖，正在播放的书保持不动。
- `progressSync.path` 接收同源 HTTPS POST。客户端把单条记录放进以 `listField` 命名的数组，将整个对象序列化成字符串后放到同名外层字段。记录包含 `match` 中的整型常量，动态字段名按 `fields` 映射。可用键为 `bookId`、`chapterId`、`title`、`section`、`page`、`positionSec`、`updatedAt`、`listenedSec`，时间格式为本机时间 `yyyy-MM-dd HH:mm:ss`。
- 实际播放累计约一分钟、暂停、切章和结束时提交。时长只包括上次提交后实际播放的整秒，关闭时为 0。暂停、缓冲、跳转和纯离线播放不计入。网络失败保留本地进度，不自动重发时长。

## 分类与榜单

以下是可并入现有 `rules` 的片段。关键词分类依赖已有的 `search` 动作。

```json
{
  "rules": {
    "categories": [
      {
        "id": "history", "title": "历史",
        "action": {
          "path": "/books?genre={id}&page={page}&size={pageSize}",
          "itemsPath": "data.list",
          "fields": {"id": "bookId", "title": "name", "coverUrl": "cover"}
        }
      },
      {"id": "mystery", "title": "悬疑", "query": "悬疑"}
    ],
    "rankings": [
      {
        "id": "rising", "title": "飙升榜",
        "periods": {"week": "周榜", "month": "月榜", "all": "总榜"},
        "defaultPeriod": "week",
        "action": {
          "path": "/charts?type={id}&period={period}&page={page}&size={pageSize}",
          "pageSize": 30,
          "maxPageSize": 50,
          "itemsPath": "data.list",
          "fields": {"id": "bookId", "title": "name", "author": "writer"}
        }
      }
    ]
  }
}
```

- 数组顺序决定展示顺序。同一数组内的 `id` 应唯一，`title` 为用户可见的名称。无效项跳过，重复 ID 只保留首个有效项。
- 分类可选 `action` 或 `query` 之一。后者复用已有的 `rules.search` 进行关键词搜索，缺少搜索规则时隐藏。榜单必须配置 `action`，客户端按返回顺序编号。
- `action.path` 使用以单个斜线开头的音源相对路径。支持 GET 或 POST，参数写在路径的查询串中。公开栏目默认不读取登录凭据，需登录的栏目设置 `requiresAuth: true`。返回 JSON 对象，`itemsPath` 指向书籍数组，书籍须能映射出非空的 `id` 和 `title`。
- 查询参数可用 `{id}`、`{page}`、`{pageSize}`。当前发现页只请求第 1 页，默认每页 20 条，上限默认 50 条。带 `{period}` 的榜单必须提供 `periods`，键为请求值，值为展示名。默认周期无效时使用第一项。无周期的榜单省略占位符和周期字段。
- 同时存在 `latest` 和榜单时，默认展示精选入口。若精选与首榜重复，可设 `rules.showLatest: false`。只有 `latest` 时仍显示最近更新。
