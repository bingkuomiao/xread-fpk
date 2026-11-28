# XRead 书架接口对接文档

> 适用版本：**1.0.48.205 及以上**。本文档面向其他前端/第三方对接书架，聚焦本次书架一致性改造涉及的接口与变更。
> 归档位置：`xread-fpk/docs/api-bookshelf.md`（本文件随打包工程留档，供各端对接追溯）。

## 0. 接口变更履历（归档）

| 版本 | 日期 | 变更 | 影响接口 | 对接方需注意 |
|---|---|---|---|---|
| 1.0.48.205 | 2026-11-26 | 展示文本清洗下沉后端（读写双路径） | 全部读接口、`saveBook`、`saveBooks` | 其他前端无需再清洗展示字段；前端旧清洗逻辑可保留作双保险 |
| 1.0.48.205 | 2026-11-26 | 新书置顶下沉后端（末尾追加改为 `insert(0)`） | `saveBook` | 新书保存即置顶，已存在的书更新保持原位；顺序以后端数组为准 |
| 1.0.48.205 | 2026-11-26 | 明确权威无副作用读接口契约 | `getBookshelf` | 推荐其他前端统一用此接口读书架 |
| 1.0.48.205 | 2026-11-26 | 带缓存信息接口补充契约注释 | `getShelfBookWithCacheInfo` | 附带派生字段 `cachedChapterCount` + 后台目录预取副作用 |
| 1.0.48.206 | 2026-11-27 | 接口文档正式归档（本文件） | — | 供跨端对接与历史追溯 |

> 更早的版本演进（如 1.0.48.187 的封面接口统一、1.0.48.175 的导入写回修正等）见 `manifest` 的 `changelog` 字段，本表只记录书架接口相关的契约变动。

## 1. 通用约定

| 项            | 值                                                                                             |
| ------------ | --------------------------------------------------------------------------------------------- |
| Base URL     | `/reader3`（与 Web 前端同源部署）                                                                      |
| 数据格式         | 请求/响应均为 `application/json`                                                                    |
| 认证（Header）   | `Authorization: <accessToken>`（裸 token）、`X-Secure-Key: <secureKey>`、`X-User-NS: <userNS>`（可选） |
| 认证（Query 兜底） | `accessToken` / `secureKey` / `userNS`                                                        |
| 登录态          | 读接口走 `resolve_read_user_ns`，写接口走 `resolve_write_user_ns`；未登录返回 `NEED_LOGIN`                   |

**统一响应结构**（所有接口一致）：

```json
{ "isSuccess": true, "errorMsg": "", "data": <业务数据> }
```

- `isSuccess=false` 时 `errorMsg` 为错误原因；`errorMsg === "NEED_LOGIN"` 表示需要登录。
- Web 前端的 axios 拦截器会自动解包 `data`，因此业务代码拿到的直接是 `Book[]` / `Book`，但**对接方需自行解包 `data`**。

---

## 2. 本次变更摘要

| 变更              | 影响接口                           | 说明                                                                           |
| --------------- | ------------------------------ | ---------------------------------------------------------------------------- |
| **展示文本清洗下沉到后端** | 所有读接口 + `saveBook`/`saveBooks` | 后端在**写入和读取两条路径**都对展示字段做清洗（去 HTML 标签、实体/Unicode 解码、空白压缩）。其他前端无需再各自清洗，拿到的即干净数据 |
| **新书置顶下沉到后端**   | `saveBook`                     | 单本保存时，新书从"追加末尾"改为 `insert(0)` 置顶，已存在的书更新时保持原位。所有前端走单本保存行为一致                  |
| **明确权威读接口**     | `getBookshelf`                 | 定位为"唯一、干净、无副作用"的书架读接口，**推荐其他前端优先使用**                                         |
| **带缓存信息接口标注契约** | `getShelfBookWithCacheInfo`    | 保持兼容，但明确它附带派生字段 `cachedChapterCount` 和后台目录预取副作用                              |

---

## 3. 接口详情

### 3.1 书架读接口（权威，推荐）— `GET /reader3/getBookshelf`

本次明确定位为**唯一权威读接口**。数据源为服务端书架文件，经过 URL + 展示文本清洗，纯读取、无副作用、不含派生字段。

- **入参**：无（认证头携带用户身份）
- **返回**：`data` = `Book[]`，顺序即书架物理顺序（新书在前）
- **变更**：本次加入契约注释；读路径统一经 `read_bookshelf` 做展示字段清洗

```bash
curl -H "Authorization: <token>" -H "X-Secure-Key: <key>" \
  http://<host>/reader3/getBookshelf
```

### 3.2 带缓存信息的书架读接口 — `GET /reader3/getShelfBookWithCacheInfo`

本 Web 前端历史沿用此接口。在每本书上额外注入 `cachedChapterCount`（服务端已缓存章节数），并在后台触发目录预取。

- **入参**：无
- **返回**：`data` = `(Book & { cachedChapterCount: number })[]`
- **副作用说明**：目录预取是后台 `tokio::spawn` 任务（延迟 15s、限流 8 本、间隔 800ms），**不阻塞本响应**，对书架数据本身仍是纯读取。若其他前端只需书架，请用 3.1。

|   |   |
| - | - |

|   |   |
| - | - |

### 3.3 单本查询 — `GET|POST /reader3/getShelfBook`

- **入参**：`url`（query 或 JSON body）
- **返回**：`data` = `Book`（不存在返回错误"书籍不存在"）

### 3.4 单本保存 — `POST /reader3/saveBook`

- **入参**：`Book` JSON（必填 `bookUrl`、`origin`）
- **返回**：`data` = `Book`（保存后的完整对象）
- **变更（重要）**：
  - **新书置顶**：`bookUrl`/书名作者不匹配任何现有书时，插入到书架**最前面**（`insert(0)`）；匹配到现有书则更新并**保持原位**。
  - **写路径清洗**：保存前对展示字段清洗一次。
  - **字段补全**：`tocUrl` 或 `name` 为空时会尝试向书源请求书籍信息补全。
- **并发提示**：后端为 read-modify-write 且无锁，批量写请串行调用（Web 前端用串行队列），避免并发覆盖丢书。

### 3.5 全量覆盖保存 — `POST /reader3/saveBooks`

- **入参**：`Book[]` JSON（每本必填 `bookUrl`、`origin`）
- **返回**：`data` = `Book[]`
- **⚠️ 语义警告**：这是**整表覆盖写**——后端用传入数组**替换整个书架**。只想改一本书请务必用 `saveBook`，否则会把书架清空成只剩传入的书。写路径同样做展示字段清洗。

### 3.6 删除 — `POST /reader3/deleteBook` / `POST /reader3/deleteBooks`

- 入参分别为 `Book` / `Book[]`，返回删除结果。

---

## 4. Book 数据结构

字段序列化为 **camelCase**，全部带默认值（缺失字段返回 `null`/空）。后端所有字段都会出现在 JSON 中。

| 字段                   | 类型       | 说明                                    |
| -------------------- | -------- | ------------------------------------- |
| `name`               | string   | 书名（**已清洗**）                           |
| `author`             | string   | 作者（**已清洗**）                           |
| `bookUrl`            | string   | 书籍 URL / 本地书标识，主键语义                   |
| `origin`             | string   | 书源 URL，`local-txt`/`local-epub` 表示本地书 |
| `originName`         | string?  | 书源名称（**已清洗**）                         |
| `coverUrl`           | string?  | 封面 URL                                |
| `customCoverUrl`     | string?  | 自定义封面 URL（优先于 coverUrl）               |
| `tocUrl`             | string?  | 目录 URL                                |
| `charset`            | string?  | 字符集                                   |
| `canUpdate`          | boolean? | 是否可更新                                 |
| `durChapterIndex`    | number?  | 当前章节序号（0 基）                           |
| `durChapterPos`      | number?  | 章内滚动位置                                |
| `durChapterTime`     | number?  | 最近阅读时间戳；**为空表示从未打开**（用于"未读"角标）        |
| `durChapterTitle`    | string?  | 当前章节标题（**已清洗**）                       |
| `intro`              | string?  | 简介（**已清洗**，保留换行）                      |
| `latestChapterTitle` | string?  | 最新章节标题（**已清洗**）                       |
| `lastCheckTime`      | number?  | 上次检查更新时间戳                             |
| `totalChapterNum`    | number?  | 总章节数                                  |
| `type`               | number?  | 类型                                    |
| `group`              | number?  | 分组 ID                                 |
| `wordCount`          | string?  | 字数                                    |
| `infoHtml`           | string?  | 详情 HTML                               |
| `tocHtml`            | string?  | 目录 HTML                               |
| `kind`               | string?  | 分类标签（**已清洗**）                         |
| `updateTime`         | string?  | 更新时间                                  |
| `canReName`          | string?  | 是否可改名                                 |
| `downloadUrls`       | string?  | 下载地址(JSON)                            |

> **清洗字段**共 7 个：`name`、`author`、`intro`、`originName`、`kind`、`latestChapterTitle`、`durChapterTitle`。清洗幂等，前端可再做一次清洗作双保险，无副作用。

> `cachedChapterCount` 不是 `Book` 的持久字段，仅 `getShelfBookWithCacheInfo` 动态注入；`browserCachedChapterCount` 是浏览器 IndexedDB 派生的本端字段，后端不提供、也不应写回。

---

## 5. 其他前端对接建议

1. **读书架**统一用 `GET /reader3/getBookshelf`；需要服务端缓存章节数时才用 `getShelfBookWithCacheInfo`。
2. **展示字段直接用后端返回值**，无需再清洗历史脏数据（后端读写已兜底）；若前端已有清洗逻辑可保留作双保险。
3. **单本增删改**用 `saveBook` / `deleteBook`；**不要**用 `saveBooks` 改单本（整表覆盖）。
4. **批量写**自行串行化，避免并发 read-modify-write 丢数据。
5. **顺序**以后端返回数组为准：新书在最前，打开阅读等更新操作不改变位置。
6. **"未读"标识**：`durChapterTime` 为空即未打开过；打开阅读后后端会写入时间戳，刷新书架后该标识消失。
