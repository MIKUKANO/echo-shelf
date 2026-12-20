# 听屿音源接口契约

听屿本体只实现通用解析器，音源仓库只维护 JSON 清单。新增音源不需要修改 Flutter 代码，清单放在 `echo-shelf-sources/sources/<id>/manifest.json`，并通过仓库索引发布。

## 客户端提供的能力

`api_json` 音源可以声明以下动作。所有 `path` 必须是 `baseUrl` 同源的相对路径，客户端负责请求、状态校验、分页、字段映射、登录凭据、错误分类、播放地址解析、音质选择、下载和离线缓存。

动作默认使用 GET。POST 动作可在 `body` 中声明 JSON 字段，字段值支持 `{bookId}`、`{chapterId}`、`{page}`、`{pageSize}`、`{offset}`、`{query}`、`{period}` 和 `{quality}` 占位符。POST 只允许 HTTPS 同源接口。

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
