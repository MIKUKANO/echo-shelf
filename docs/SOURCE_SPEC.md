# 听屿音源接口契约

听屿本体只实现通用解析器，音源仓库只维护 JSON 清单。新增音源不需要修改 Flutter 代码，清单放在 `echo-shelf-sources/sources/<id>/manifest.json`，并通过仓库索引发布。

## 客户端提供的能力

`api_json` 音源可以声明以下动作。发现、详情、章节和播放规则的 `path` 必须是 `baseUrl` 同源的相对路径。原生登录可以在 `auth.nativeLogin.baseUrl` 声明独立的 HTTPS 登录域名。客户端负责请求、状态校验、分页、字段映射、登录凭据、错误分类、播放地址解析、音质选择、下载和离线缓存。

动作默认使用 GET。POST 动作可在 `body` 中声明 JSON 字段，字段值支持 `{bookId}`、`{chapterId}`、`{page}`、`{pageSize}`、`{offset}`、`{query}`、`{period}` 和 `{quality}` 占位符。POST 只允许 HTTPS 同源接口。

## 原生登录

需要账号登录的 `api_json` 音源可以在 `auth.nativeLogin` 中声明原生接口。`auth.mode` 使用 `native_only` 时，本体只显示原生表单，不提供网页登录入口。`web_login` 仍可同时保留网页登录作为备用方式。

`nativeLogin` 支持以下字段：

| 字段 | 说明 |
| --- | --- |
| `format` | `base64_json`、`json`、`form` 或 `md5_form`。`*_form` 使用 `application/x-www-form-urlencoded` |
| `baseUrl` | 可选的 HTTPS 登录接口根地址。未填写时使用音源 `baseUrl` |
| `path` / `method` | 只允许同源声明的相对 POST 路径 |
| `fields` | 必须包含 `account`、`password`、`ticket`、`random` 四个字段名 |
| `passwordEncoding` | `plain`、`base64` 或 `md5` |
| `extraFields` | 固定表单字段，支持 `{account}`、`{password}`、`{ticket}`、`{random}` |
| `sessionPath` / `sessionCookieName` | 登录响应没有 `Set-Cookie` 时，从 JSON 提取会话令牌并按 Cookie 保存 |
| `captchaAppId` | 腾讯滑块应用 ID。为空时不强制验证码票据 |
| `phoneCode` | 可选的手机号验证码登录声明，包含发送验证码和换取会话的两个固定接口 |

`phoneCode` 的 `requestPath` 用于发送验证码，`path` 用于手机号和验证码登录。两者都只能声明 HTTPS
接口，客户端会在发送前展示同一套交互式滑块验证，并限制重新发送倒计时。字段只允许
`phone`、`code`、`loginKey` 以及验证码所需的 `ticket`、`random` 映射。登录成功后仍会调用
`checkEndpoint` 验证账号，再保存会话 Cookie。

本体还支持把 `auth.mode` 设为 `web_login` 并同时保留 `nativeLogin`。这样登录面板会提供账号密码、短信登录和
网页登录三个入口。网页登录适合 QQ、微信、微博、小米等需要官方 SDK 或 OAuth 回调产生令牌的方式，
音源清单只声明官方登录页 URL，不在本体中伪造第三方 `accessToken` 或 `openId`。没有真实 SDK 回调时，
这些第三方方式不会被误标为“原生接口”。

例如：

```json
{
  "auth": {
    "mode": "native_only",
    "nativeLogin": {
      "format": "md5_form",
      "baseUrl": "https://api.example.org",
      "path": "/account/login",
      "method": "POST",
      "passwordEncoding": "md5",
      "fields": {
        "account": "account",
        "password": "accountPassport",
        "ticket": "swipeTicket",
        "random": "randStr"
      },
      "extraFields": {
        "tempAccount": "{account}",
        "platform": "android"
      },
      "sessionPath": "data.token|token",
      "sessionCookieName": "token"
    }
  }
}
```

本体只执行上述声明的固定字段和编码，不加载音源提供的脚本，也不把具体站点逻辑写入 Flutter 代码。验证码交互仍由系统内的最小验证页完成，账号表单、请求、Cookie 和登录成功后的回调均走原生 HTTP。

| 清单规则 | 客户端接口 | 说明 |
| --- | --- | --- |
| `latest` | `browseLatest(page)` | 首屏推荐或精选 |
| `search` | `search(query, page)` | 搜索结果 |
| `categories` / `rankings` | `browseFeed(feed, period, page)` | 分类、榜单和榜单周期 |
| `detail` | `getDetail(bookId)` | 书籍元数据 |
| `chapters` | `getChapters(bookId)` | 分页章节目录 |
| `stream` | `resolveStream(chapter)` | 播放与下载地址、登录、音质和解密 |
| `collection` / `recent` | `accountFeeds` | 登录后收藏和最近收听，用户点击时才请求 |
| `progressSync` + `recent` | `readProgress` / `writeProgress` | 续播位置和实际听书时长 |

`rss` 音源只需声明订阅地址字段，由客户端负责解析节目和音频。

## 书籍、章节和播放字段

书籍至少映射 `id`、`title`，建议同时提供 `author`、`narrator`、`coverUrl`、`description`、`tags`、`totalChapters`。章节至少映射 `id`、`title`，建议提供 `section`、`durationSec` 或 `durationMs`、`requiresAuthWhenPositive`。章节可以直接提供 `streamUrl`，也可以由 `stream` 动作动态获取地址。

客户端会把书籍快照写入离线缓存记录。音源卸载或断网后，已缓存书籍仍能显示封面和元数据。音频文件完成下载并校验后才会写入缓存记录。

## 网络和错误约定

- `401`、`403`、清单声明的过期状态应返回登录失效错误。
- `408`、`502`、`503`、`504`、超时和连接中断应视为临时错误。播放器会使用退避重试当前章节，最多 5 次。播放中断会自动恢复最多 3 次，失败后保留当前位置并显示手动重试。
- 音源返回 HTML、错误 JSON、空播放地址或不符合 `strictAudio` 的内容时，客户端不会写入缓存。
- 公开栏目不要设置 `requiresAuth`，收藏、最近收听和播放地址需要登录时必须显式设置。

## 进度和时长上报

`recent` 与 `progressSync` 同时声明后，用户可以在音源设置中分别打开“同步进度”和“上报听书时长”。客户端只统计真实播放、非缓冲、非跳转的时间。暂停、来电中断、耳机拔出、离线播放和跳转不会计入上报时长。

`progressSync.fields` 支持 `bookId`、`chapterId`、`section`、`page`、`title`、`positionSec`、`updatedAt`、`listenedSec`。`match` 用于填写服务要求的固定字段。客户端在切章、暂停、结束和累计约一分钟时发送一次。网络失败时保留本机播放进度，不覆盖更新的本机记录。

## 福利任务

懒人听书的福利不是单独的签到接口。静态分析显示，任务完成前需要服务端下发任务 ID、任务类型和计时条件，广告奖励还依赖广告 SDK 返回的 `traceId`、广告 ID、奖励 token 或验证内容。

当前客户端没有通用的福利任务执行器，也不会在后台伪造任务完成或广告验证请求。音源清单不得把这些接口伪装成普通 `latest`、`collection` 或 `progressSync` 动作。后续若要接入福利，需要新增独立的声明式任务能力，至少包含任务状态读取、用户主动开始、完成条件、一次性验证材料和领取结果校验，并保持所有动作在用户可见的福利页面内触发。未完成该协议前，音源作者应继续只提供书目、播放、收藏和进度能力。

## 离线与弱网约定

播放地址解析失败时，播放器对临时网络错误使用有限次退避重试。网络恢复前不会跳过当前章节，重试耗尽后保留当前播放位置并等待用户手动重试。离线模式只解析已经完整校验的本地音频，书架显示依赖已保存的书籍快照和封面缓存。

进度同步失败时，本机位置仍然有效。时长字段代表本次新增的实际播放秒数，客户端不会无限重发同一增量，避免服务端重复记账。音源需要更强的离线补传时，应在后续协议中声明幂等键、批量上限和服务端游标，不能通过重复提交累计时长替代。

## 源仓库验收

在 `echo-shelf-sources` 根目录执行：

```sh
python scripts/build_index.py --check
python -m unittest discover -s scripts -p "test_build_index.py"
```

客户端验证清单隔离和序列化：

```sh
flutter test --dart-define=SOURCE_INDEX=../echo-shelf-sources/index.min.json test/source_isolation_test.dart
```

源仓库不应包含 APK 解包文件、账号 Cookie、令牌、真实订阅地址或本体代码。
