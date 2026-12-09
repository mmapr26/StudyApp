# StudyApp 进度跨设备同步设计稿（审查报告 P2-11）

> 状态：**设计稿，未实现**。本文只描述方案，不含实现代码；文中出现的字段名、路径、规则均为待评审的设计约定。
> 依据：2026-12-09 对 `study-app-anatomy-wt` 工作区现行代码的只读盘点（文件与行号口径以该工作区为准）。
> 范围：勾选进度、刷题作答记录、收藏、会话、卡片文字覆盖等**用户私有数据**的跨设备同步；以及**共享内容**（教基/体育卡片与目录）编辑写回的并发协议。
> 非目标：题库分发（已有 `quizPrivate` 私有通道，见 `docs/quiz-private-channel.md`）、内容分发（`content.json` revision 机制）、墨迹/头像等二进制数据的云存储（仅在 §7 列为待评审项）。

---

## 1. 现状盘点（代码实测，非推测）

### 1.1 总览表

| 数据 | 存储位置（本机） | 现状：是否上云 | 结构载体 |
|---|---|---|---|
| 卡片勾选进度 | `Documents/progress.json` | **仅本地**。文件头注释明示：与网页 localStorage 不是同一份、不会自动同步 | `ProgressStore` |
| 刷题作答记录 | `Documents/quiz/records.json` | **仅本地** | `QuizStore.records` |
| 收藏题目 | `Documents/quiz/favorites.json` | **仅本地**（v2.9.0 新增） | `QuizStore.favoriteIds` |
| 刷题会话（未完成的一轮） | `Documents/quiz/session.json` | **仅本地** | `QuizStore.session` |
| 题库本体（缓存） | `Documents/quiz/active-bank.json` | 云端只读下发（`quizPrivate`），不回写 | `QuizBankEnvelope` |
| 卡片文字覆盖（详情页改字） | `Documents/overrides.json` | **仅本地**。文件头注释明示：只存本机、不写 Firestore、不登录 | `CardOverridesStore.textOverrides` |
| Pencil 墨迹 | `Documents/annotations/<cardId>.drawing` | **仅本地** | `CardOverridesStore`（PKDrawing 二进制） |
| 覆盖层（文本框/形状/图片） | `Documents/annotations/<cardId>.overlay.json`、图片在 `annotations/images/<uuid>.img` | **仅本地** | `OverlayDocument` |
| 目录与卡片编辑（加卡/拖顺序/目录增删改名） | 写回 Firestore 共享集合 `beisong` / `tiyu`，本机留增量缓存 `Documents/cloud-overlay.json` | **已上云，但走的是共享内容集合，不是用户私有集合**；且无并发校验（见 §3.1） | `CloudSyncStore` |
| 昵称 | UserDefaults 键 `nickname`（`@AppStorage`） | 仅本地 | `ProfileView` |
| 头像 | `Documents/avatar.jpg`（最长边 512、JPEG 0.85） | 仅本地 | `AvatarStore` |
| 显示设置 / 笔工具设置 / 侧栏展开态等 | UserDefaults（`display.*`、`annotation.toolSettings.v1` 等） | 仅本地，且 `DisplaySettings` 注释明示「iPhone 与 iPad 各自独立保存（不跨设备同步）」——**按现有产品口径，这类设备相关偏好不纳入同步范围** | 多处 |

结论：**目前跨设备能对齐的只有共享内容本身（卡片/目录）；用户自己的学习进度、作答、收藏、改字全部是单机数据，删 App 或换设备即丢，iPhone 与 iPad 之间互不可见。**

### 1.2 各数据集的真实字段与量级

#### （1）勾选进度 —— `StudyApp/ProgressStore.swift`（全文 63 行）

- 内存：`checked: Set<String>`，元素为卡片 id。教基 id 形如 `bs-<章>-<序号>`，体育用原题号（`zg-1` / `TK-0001` / `PD-0001` / `t1` 等），以 `bs-` 前缀区分教基/体育计数。
- 落盘：`progress.json` 是排序后的字符串数组（`[String]`），**没有任何时间戳、没有取消勾选记录（无墓碑）、没有设备信息**。勾/取消勾都即时整表重写（原子写）。
- 已有清理逻辑：`prune(knownIds:)` 在内容加载后剔除已不存在的卡 id；`knownIds` 为空时不执行（防误判全删）。同步设计必须与 prune 协同（见 §2.4、§5）。
- 量级：上限 = 全部卡片数。本工作区内置 `content.json`（revision 7 快照）含教基 629 张 + 体育 2143 张 ≈ 2772 张；云端增量卡在此之外追加。文件量级为「每 id 十余字节」，全勾满也只是数十 KB。

#### （2）刷题作答记录 —— `StudyApp/QuizModels.swift` 中 `QuizAttemptRecord` / `QuizStore`

- 内存：`records: [String: QuizAttemptRecord]`，键为题目 id。
- `QuizAttemptRecord` 真实字段（Codable，日期以 ISO8601 编码）：
  - `firstSelected: [String]?`（首次所选选项 key）、`firstCorrect: Bool?`、`firstAnsweredAt: Date?`
  - `lastSelected: [String]`、`lastCorrect: Bool?`、`lastAnsweredAt: Date?`
  - `attempts: Int`、`wrongCount: Int`、`correctStreak: Int`、`mastered: Bool`
- 派生口径（不另存）：错题本 = `wrongCount > 0 && !mastered`；掌握规则 = 曾答错后须在错题重练（选项重排）中连对 2 次才置 `mastered`。这些口径由 `recordAnswer(...)` 单点维护，同步层**不得**改写其语义。
- 落盘：`records.json` 为整个字典的 JSON（sortedKeys、原子写），每次作答整表重写。**记录内没有独立的「记录更新时间」字段**，最接近的是 `lastAnsweredAt`（业务时间，非同步时间）。
- 量级：上限 = 题库题数，每题一条、每条约十个字段；全量 JSON 为百 KB 量级（题库本体不在仓库内，此处只给量级口径，不给假精确值）。

#### （3）收藏 —— 同文件 `QuizStore.favoriteIds`

- 内存：`favoriteIds: Set<String>`；落盘 `favorites.json` 为排序后的 `[String]`。
- 与作答记录相互独立（注释明示）；**没有收藏时间字段**，`toggleFavorite` 只做集合增删。

#### （4）刷题会话 —— `QuizSessionState`（Codable）

- 字段：`categoryId / categoryTitle / subject / partId? / chapterId / subchapterId? / mode / filter / questionIds / index / selections / revealedIds / optionOrders / submitted / finished / startedAt / updatedAt`。
- 是唯一自带 `updatedAt` 的本地进度结构。落盘 `session.json`，无会话时删文件。

#### （5）卡片文字覆盖与墨迹 —— `StudyApp/CardOverridesStore.swift`

- `overrides.json` 结构（`OverridesFile`）：`text: [cardId: [field: String]]` + `inkWidths: [cardId: CGFloat]`。
- 字段名约定：教基 `body` / `detail.<i>` / `koujue` / `yihun` / `mm.<节>.<点>`；体育 `answer` / `explanation` / `mnem` / `warn` / `lines.<i>`。写空串 = 删除该字段覆盖（恢复原文）——即覆盖层本身已有「删除即消失、无墓碑」的语义。
- 墨迹：每卡一个 `.drawing` 二进制文件 + `inkWidths` 记宽度；覆盖层：每卡一个 `.overlay.json`，图片另存文件。量级随标注卡数线性增长，二进制部分不适合塞进 Firestore 文档（见 §7）。

#### （6）目录与卡片编辑（已上云部分） —— `CloudSyncStore.swift` / `CloudBeisong.swift` / `CloudTiyu.swift`

- 共享集合 `beisong`：6 个文档（`meta`、`edu-a`、`edu-b`、`psy`、`edpsy`、`xiaosimen`）。内容文档结构 `{part, chapters: [FirestoreChapter], trees: [FirestoreTree], treeIndices}`；`meta` 为 `{version, updatedAt, parts, keyMigration}`。卡片顺序由导图树承载，`items` 数组顺序决定卡 id，拖动只改树不改数组。
- 共享集合 `tiyu`：22 个文档（`meta` + 21 个科目文档）。科目文档 `{subject, part, updatedAt, subchapters: [{name, ids}], cards: {cardId: {...}}, mindmap}`；`meta` 为 `{version, updatedAt, source, structureVersion, totalCards, totalMindmap, nextIds: {zg, tk, pd, k18}, subjects: [{id, name, cards, mindmap}], changedSubjects}`。单卡字段带 `updatedAt`（ISO8601 字符串）与 `updatedBy`（如 `"app"`）。
- 同步方式：启动后台拉全部 28 个文档 → 与 base `content.json` 比对 → 重建本地 `CloudOverlay`（落盘 `cloud-overlay.json`，结构含 `beisongChapters / beisongDeletedChapterIds / beisongAddedChapters / tiyuAddedCards / tiyuOrder / tiyuStructure / updatedAt`）→ `ContentStore` 合并显示。读为公开读（不带令牌）；写必须登录。
- 写方式：先读文档（**优先读内存缓存 `beisongDocCache / tiyuDocCache`，缓存只在自己写后更新，不主动失效**）→ 本地改 → `FirestoreClient.setDocument` **整文档覆盖写**。加体育卡是两文档写：科目文档 + `meta`（取号 `nextIds.zg`、计数 `totalCards`），非事务、非原子。

#### （7）网络与身份层

- `FirestoreClient.swift`：自研 REST 客户端（项目 `mmapr26-site`，零第三方依赖）。能力只有三个：`getDocument`（单文档读）、`setDocument`（PATCH 整文档覆盖）、`deleteDocument`。
  - **不支持**：列表/查询、字段级部分更新（无 `updateMask`）、写前置条件（无 `currentDocument.updateTime` precondition）、批量/事务、服务端时间戳。
  - `FirestoreDocument` 解析只保留 `name` + `fields`，**响应里的 `updateTime` / `createTime` 被丢弃**——这是 §3 协议落地前必须先补的能力。
- `FirebaseAuthStore.swift`：Identity Toolkit REST 登录；refreshToken 存钥匙串，idToken 只在内存、过期自动刷新；UserDefaults 只存邮箱用于显示。
  - **关键缺口：登录响应里的 `localId`（即 uid）没有被解码、没有保存**（`SignInResponse` 只有 `idToken / refreshToken / expiresIn / email`）。全仓没有任何 uid 概念。私有集合按 uid 隔离前，必须先补这一环（解析 `localId` 或 idToken 的 `sub` claim，二选一，见 §7）。
- 现有规则口径（据 `docs/quiz-private-channel.md`）：仓库内**没有** Firestore rules 文件、没有 `firebase.json`，规则在线上控制台维护；`beisong / tiyu` 为公开读 + 本人写，`quizPrivate` 为仅本人邮箱（`mmmapr26@gmail.com`）读写，且文档已立规：**新规则只能与现有规则合并、做规则测试，不得整份覆盖**。本设计稿 §4 沿用此纪律。

---

## 2. 目标方案

### 2.1 原则

1. **离线优先、本地仍是事实缓存**：所有现有本地文件（`progress.json`、`quiz/*.json`、`overrides.json`、`cloud-overlay.json`）格式与读写路径不变，断网、未登录时行为与今天完全一致。同步层是本地数据的一面**镜像 + 合并器**：本地变更照常落盘后异步推送；云端变更拉回后先与本地合并、再写回本地文件，由现有 Store 重新加载/发布。任何同步失败不阻塞学习、不丢本地数据。
2. **私有数据与共享内容分开**：进度类数据进**用户私有集合**（仅本人 uid 可读写）；卡片/目录内容继续走共享集合 `beisong / tiyu`，其并发问题用 §3 的写回协议解决，不与进度同步混用一套规则。
3. **字段级最后写入胜出（LWW）**：合并粒度细到「一条勾选、一道题的记录、一个收藏、一个覆盖字段」，每条带自己的更新时间与设备标识；不做整文档版本号一刀切（避免一台设备的一次勾选覆盖另一台设备的全部进度）。
4. **删除要有墓碑**：取消勾选、取消收藏、删除覆盖字段都必须以「带时间戳的删除标记」参与合并，否则另一台设备的旧镜像会把已删数据「复活」。墓碑到期清理（见 §2.4）。
5. **可关、可退**：同步总开关默认关，灰度开启；关掉即回到今天的纯本地行为（见 §6 回滚）。

### 2.2 私有集合设计

集合命名（待评审，二选一，推荐 A）：

- **方案 A（推荐）：`userSync/{uid}` 单文档族 + 分域子文档。**
  路径形态：`userSync/{uid}` 为根，域数据放其子集合文档：`userSync/{uid}/domains/progress`、`.../domains/quizRecords`、`.../domains/favorites`、`.../domains/session`、`.../domains/overrides`、`.../domains/meta`。
  优点：规则一条 match 即可按 uid 隔离整棵树；路径自带归属。
  代价：现 `FirestoreClient` 只支持「集合/文档」两级路径，需要扩展为任意深度路径（改动面见 §6.3）。
- 方案 B：扁平集合 `userSync`，文档 id 为 `{uid}_progress` 等。无需改客户端路径逻辑，但规则要用文档 id 前缀校验归属，易写错、审计差，不推荐。

以下按方案 A 描述。

#### 各域文档结构（字段设计）

所有域文档统一信封字段：

| 字段 | 类型 | 口径 |
|---|---|---|
| `schemaVersion` | Int | 域内结构版本，从 1 起；客户端遇到更高版本只读不写（防旧版 App 覆盖新结构） |
| `updatedAt` | Timestamp（服务端时间） | 文档级最后一次成功写入时间，由服务端时间戳赋值，仅用于诊断与「云端是否有更新」的粗判，**不参与逐条合并裁决** |
| `entries` | Map | 逐条数据，见各域 |

逐条条目统一形态（LWW 的最小单元）：

| 字段 | 类型 | 说明 |
|---|---|---|
| `v` | 域内值 | 如勾选为 Bool、收藏为 Bool、覆盖为 String |
| `t` | Int64 | **客户端毫秒时间戳（epoch ms）**，该条最后一次被修改的时刻；合并裁决主键 |
| `d` | String | 设备标识（App 首次启动生成并持久化的随机 id，不是设备硬件标识），同毫秒并列时的决胜字段 |
| `del` | Bool，可选 | 墓碑标记：`true` 表示该条已删除（`v` 可省略） |

各域 `entries` 的键与值：

- **progress**：键 = 卡片 id；`v` = 是否勾选。取消勾选写墓碑条目而非直接删键。
- **favorites**：键 = 题目 id；`v` = 是否收藏。取消收藏同理写墓碑。
- **quizRecords**：键 = 题目 id；`v` = 一条完整的 `QuizAttemptRecord`（字段与本地 Codable 一一对应，日期转 epoch ms）。合并粒度为**整条记录**（理由与代价见 §2.3 注）。
- **session**：不使用 `entries`，文档体即 `QuizSessionState` 全量 + 文档级 `t`（对应其自带 `updatedAt`）与 `d`；整文档 LWW。
- **overrides**：键 = `cardId + "\u{1F}" + field`（沿用 `CloudOverlay.tiyuOrder` 已用的 `\u{1F}` 分隔符习惯）；`v` = 覆盖文本；删除覆盖写墓碑。墨迹宽度 `inkWidths` 随墨迹本体走，不在本域（见 §7）。
- **meta**：`{ nickname: {v, t, d}, lastSyncBy: deviceId, schemaVersion }`。昵称纳入同步；头像不纳入（二进制，见 §7）。另存一份**账号绑定标记**（见 §5 换账号场景）：本地同步状态文件记录「本机数据当前归属的 uid」，该标记只存本地、不上云。

#### `updatedAt` 口径（统一约定，评审重点）

- 逐条裁决只认条目内的 `t`（客户端 epoch ms）+ `d` 决胜，**不用**文档级 `updatedAt`、不用 ISO 字符串比较（现有 `tiyu` 文档里的 `updatedAt` 是 ISO8601 字符串，那是共享内容域的既有格式，本设计不迁移它、也不与之混用）。
- 客户端时钟可能不准/被改：约定 `t` 取「max(当前设备时间, 本机已见过的最大 t)」单调递增（本机维护 high-water mark，随同步状态落盘），把回拨时钟的影响压到最小；极端时钟偏差列入 §5 场景与 §7 待评审。
- 文档级 `updatedAt` 用服务端时间戳（写请求时由服务端赋值），避免客户端时钟污染诊断信息。现客户端不支持服务端时间戳占位，需要扩展（§6.3）。

#### 数据量与单文档上限

- progress：约 2772+ 条 ×（id + 约 30 字节条目）≈ 数百 KB 以内，单文档可容纳（Firestore 单文档上限 1MiB），但已接近需警戒的量级：**约定监控阈值**——任一域文档序列化超过约 700KB（沿用 `quizPrivate` 分片的既有阈值口径）即触发分片预案：按卡 id 前缀/哈希拆为 `progress-0001…` 多文档，`meta` 文档记录分片清单。v1 先单文档 + 阈值告警，不预先分片。
- quizRecords 是体积大头（每条约十个字段）：同样适用上述阈值与分片预案，且分片单位按题目 id 哈希，保证同一题恒落同一片。

### 2.3 合并规则（字段级 LWW）

同步一轮 = 拉取云端域文档 → 逐条合并 → 写回本地文件 → 把合并结果中「本地胜出且云端未有」的条目推回云端。

逐条裁决（对同一键的本地条目 L 与云端条目 C）：

1. 只有一边有 → 取有的一边（若是墓碑则结果为「无此条」）。
2. 两边都有 → 比较 `(t, d)` 元组：`t` 大者胜；`t` 相等时 `d` 字典序大者胜（确定性决胜，保证所有设备收敛到同一结果）。
3. 胜者为墓碑 → 该条在生效数据中消失，但墓碑本身保留在同步镜像中（见 §2.4 清理策略）。
4. 胜者为普通条目 → 生效数据取其 `v`。

域级特例：

- **progress 与 prune 的关系**：合并产出的生效集合仍要过一遍现有 `prune(knownIds:)`——内容里已不存在的卡，其勾选条目直接丢弃且**不回推云端**（云端对应条目在下一次推送时以墓碑清除，或等墓碑清理顺带处理，二选一在实现期定，见 §7）。
- **quizRecords 的粒度注记（重要代价）**：`attempts / wrongCount / correctStreak` 是累加型字段，跨设备并发作答时整条 LWW 会丢掉败者一方的计数增量（例：两台设备各答错同一题一次，合并后 `wrongCount` 只剩胜者的 1 而非 2）。v1 接受此代价：错题本判定（`wrongCount > 0 && !mastered`）与首次对错（`first*` 取更早 `firstAnsweredAt` 一方可在合并时特判保留）受影响较小，但统计页的次数类数字可能偏少。若评审认为不可接受，备选是「按设备分片记录、读时聚合」（每台设备写自己的分片文档，`attempts` 等按分片求和，`first*` 取最早）——结构与实现都更重，列入 §7 待评审，不在本稿默认方案内。
  - 无论选哪种，`mastered` 的连对 2 次口径仍由 `recordAnswer` 在本地单点维护；同步只搬运记录，不重算口径。
- **session**：整文档 LWW（比 `updatedAt` + `d`）。两台设备同时进行不同的一轮刷题时，只保留较新的一轮——可接受（会话是易失状态），但 UI 上要有提示（见 §5）。
- **overrides**：字段级 LWW；与共享内容编辑是两回事——覆盖永远只叠加显示（`effective*` 系列读法不变），不回写共享集合。

推送方式：合并后将本域全量 `entries`（含墓碑）整文档写回（沿用现客户端整文档 PATCH）。域文档是**单用户私有**，并发写只来自同一用户的多台设备，整文档覆盖的风险由「写前先拉取合并」收敛：推送前必须刚完成一轮拉取合并，推送内容 = 合并结果，而不是本地镜像的直接上传。残留竞态（两台设备同一瞬间推送）最坏丢一轮增量，下一轮拉取合并可自愈（条目级 `t` 还在胜者文档里），不产生数据错乱——这是 v1 接受的近似；严格化方案（域文档也走 §3 的 precondition 写）列为可选加强，见 §7。

### 2.4 同步引擎与本地关系

- **触发时机**：登录成功后、App 回到前台时、本地任一域数据变更后（防抖合并为一轮）、「我的」页手动「立即同步」。与现有内容同步（`ContentStore` 启动后台拉云端增量）相互独立、互不阻塞。
- **本地同步状态**（新增本机文件，如 `Documents/sync-state.json`，不进云端）：每域的 `lastPulledAt / lastPushedAt`、本机 `deviceId`、`t` 的 high-water mark、**归属 uid**（见 §5）、同步开关与最近错误。本地业务文件格式一律不改（回滚友好，见 §6.2）。
- **未登录**：不拉不推，行为与今天一致；本地数据继续积累，登录后首轮合并统一处理。
- **失败处理**：任一域失败只标记该域待重试（指数退避或下次触发时重试），不回滚本地，不弹阻塞式报错；状态在「我的」页可见（沿用 `CloudSyncStore.syncError / lastSyncAt` 的既有展示习惯）。

---

## 3. 卡片编辑并发：baseRevision 写回协议

### 3.1 现状问题（共享集合 `beisong / tiyu`）

现写路径（`CloudSyncStore` 的加卡/移卡/改名/目录编辑等全部写操作）是无条件读-改-写：

1. 读优先命中内存缓存，缓存可能早已过期（网页编辑器或另一台设备刚改过，本机不知道）；
2. `setDocument` 整文档覆盖，**没有任何版本校验**；
3. 结果是典型的后写者胜：两端基于不同版本改同一文档，后保存的一方会把先保存一方的改动整文档冲掉，且双方都以为自己成功了。体育加卡还要连写 `meta` 取号，两端同时取号会拿到同一个新卡 id。

### 3.2 协议设计

**baseRevision 的定义**：以 Firestore 文档的**服务端 `updateTime`**（每次成功写入由服务端更新的资源元数据）作为修订号。它是服务端赋值的、不透明字符串，客户端只保存与回传比较，不解析、不自增。

> 为什么不用文档内的 `version` 字段：`beisong/meta.version`、`tiyu/meta.version` 是内容版本（对应编辑器整库版本），不是逐文档写修订；科目文档与教基内容文档内也没有可用的逐文档计数器。`updateTime` 对每个文档天然存在且服务端单调更新，是唯一零迁移的选择。代价：现 `FirestoreClient`/`FirestoreDocument` 丢弃了 `updateTime`，须先扩展解析（§6.3）。

**写回流程（每个文档独立执行）**：

1. **取基线**：开始一次编辑会话（打开加卡/编辑/目录编辑界面，或拖拽开始）时，对目标文档做一次**绕过缓存的强制新拉取**，记录 `(文档内容, baseRevision = updateTime)`。编辑基于这份内容进行。
2. **写时校验**：保存时用带前置条件的写请求：仅当云端文档当前 `updateTime` 等于 `baseRevision` 时才允许覆盖（REST 的 `currentDocument.updateTime` precondition）。现客户端不支持 precondition，须扩展（§6.3）。
3. **校验通过** → 写入成功，服务端返回新的 `updateTime`，更新本机缓存与该文档的 baseRevision（连续编辑可继续）。
4. **校验失败（服务端返回 412 / FAILED_PRECONDITION）** → **拒绝本次写入，绝不自动重试覆盖**。进入冲突表现（§3.3）。客户端在收到 412 前也不得先行更新本地 overlay（现代码有「先改 overlay、写失败再回滚」的路径，如移卡流程；协议落地时须统一为写成功后才更新 overlay，或失败回滚必须完整——二选一在实现期定并写进验收）。
5. **多文档写（体育加卡 = 科目文档 + meta）**：两文档各带各的 precondition。顺序约定：先写科目文档、后写 meta；任一步 412 或失败，按「已写出的部分不回滚、未写出的中止」处理，并触发一次全量重拉对账：新卡已在科目文档里但 meta 取号未推进时，下次取号前先扫描科目文档已用 id 防重号（现取号逻辑只信 `meta.nextIds`，协议落地时须加这道防重）。反之（meta 已写、科目未写）只会浪费一个号，无数据损坏，可接受。

**客户端侧校验（服务端 precondition 之外的第二道）**：

- 编辑会话内若检测到该文档刚被本机的一轮内容同步刷新过（overlay 重建涉及该 docId），提示「内容已更新，请确认后继续」，而不是闷头用旧基线保存去撞 412。
- 未登录、令牌过期：维持现状口径，先走登录，不进入写流程。

### 3.3 冲突时用户侧表现

- 保存被拒时弹明确提示（文案口径）：「这张卡/这一章在另一台设备或网页上刚被改过，你的修改没有保存。」
- 给三个出口，默认停在第一个，**不默认覆盖**：
  1. **重新加载**：拉最新文档、关掉本次编辑（本次输入丢弃前先给一次复制/暂存机会，至少不静默丢）；
  2. **基于新版本重做**：拉最新内容并重开编辑界面（用户手动把改动再应用一遍）；
  3. **仍要覆盖**（显式、二次确认）：以最新 `updateTime` 为新 baseRevision 整文档覆盖——界面须明示「对方刚才的修改将被替换」。
- 拖拽排序这类轻编辑同样走协议；冲突时列表自动刷新到云端顺序并给一条非阻塞提示，不弹模态框打断浏览。
- 网页编辑器一侧是同一批文档的另一个写入者：本协议只约束 App 端；网页端若不带 precondition，仍可能冲掉 App 的并发写。**这是协议的已知边界**，须在评审时决定是否同步改造网页编辑器（见 §7）。

---

## 4. 安全规则草案（文字稿）

前提纪律（沿用 `docs/quiz-private-channel.md`）：仓库内无规则文件，规则在线上维护；以下草案**只能与现有规则合并发布、发布前做规则测试，禁止整份替换**。现有 `beisong / tiyu`（公开读、本人写）与 `quizPrivate`（本人邮箱读写）条文一字不动。

草案（伪代码式文字稿，实现期转写为正式规则并做模拟器测试）：

```
// 新增：用户私有同步域
match /userSync/{uid} {
  allow read, write: if request.auth != null && request.auth.uid == uid;
  match /domains/{domain} {
    allow read, write: if request.auth != null && request.auth.uid == uid;
  }
}
```

配套约束（文字约定，评审决定是否写进规则）：

- 归属校验只认 `request.auth.uid` 与路径 `{uid}` 相等，不认邮箱（邮箱可变、且现有 App 尚未保存 uid，补齐顺序见 §6.1 第 0 期）。
- 可选的规则层加固（防误写/防滥用，非 v1 必须）：限制单文档大小、限制 `schemaVersion` 不超过当前发布版本、禁止写入路径之外的字段。是否上规则层由评审定；客户端侧校验为必备，规则层为加固。
- 规则测试用例（发布前必过）：未登录读/写 `userSync/{uid}/...` 被拒；账号 A 读/写账号 B 的 `{uid}` 被拒；本人读/写自己域被允许；`beisong / tiyu` 公开读与本人写、`quizPrivate` 本人读写三项不回归。
- 说明：当前生产实际只有一个用户账号在使用，但规则按 uid 通用写，不写死邮箱/uid 字面量（与 `quizPrivate` 的邮箱写法不同，差异原因就是 uid 模型更稳；`quizPrivate` 现有写法不动）。

---

## 5. 冲突场景清单

| # | 场景 | 预期行为 |
|---|---|---|
| 1 | 双设备同时改**同一张共享卡/同一章**（App 两台，或 App + 网页） | 后保存者收到 §3 的 precondition 拒绝（412），走 §3.3 三出口；先保存者无感知。网页端未改造前，其并发写仍可能覆盖 App——已知边界（§7） |
| 2 | 双设备同时改**不同**文档（如一台改教基 edu-a、一台改体育某科目） | 互不影响，各自写各自文档，正常成功；下次各自拉取后收敛 |
| 3 | 双设备对**同一卡勾选状态**一勾一取消 | 字段级 LWW：以 `(t, d)` 较新的一条为准，两台最终一致；不弹冲突框（进度类不打断用户） |
| 4 | 两台设备离线各刷同一道题，之后先后重连 | 记录整条 LWW 收敛；计数可能偏少（§2.3 注记的已接受代价）；错题/掌握判定以胜者记录为准，不重算 |
| 5 | **离线很久后重连**（数周，期间内容已升级、部分卡被删/改 id） | 先拉后合并再推；已删卡的勾选被 prune 丢弃且不回推；覆盖字段指向已删卡时沿用现有孤儿清理（`orphanIds / clearOrphans`）口径；时钟 high-water mark 保证本机旧条目不会因设备时钟回拨而「假装最新」 |
| 6 | 离线期间在网页端把进度相关卡片改了 id | 同 #5：旧 id 条目按不存在处理；不做 id 迁移猜测（`beisong/meta.keyMigration` 是内容侧迁移表，是否用于进度条目迁移列 §7） |
| 7 | **换账号登录**（登出 A、登入 B） | **绝不把 A 的未推数据推给 B**：同步状态里的归属 uid 与当前登录 uid 不一致时，暂停同步并提示用户二选一——「把本机进度并入当前账号」（显式确认后才以本机条目参与 B 的合并）或「不用本机旧进度」（仅拉 B 的云端数据覆盖本地镜像，本地业务文件先自动备份一份带时间戳的副本再覆盖）。登出本身不删本地数据（维持现行为），但登出后同步保持暂停直到新账号作出选择 |
| 8 | 同账号在 App 与**网页刷题页**各刷各的 | 网页端答题记录现存浏览器 localStorage、与本设计不在同一通道；v1 不同步网页记录（见 §7 是否纳入），App 双设备间先收敛 |
| 9 | 两台设备同时进行**不同的刷题会话** | session 整文档 LWW，较新的一轮胜出；被覆盖一方下次打开刷题页时提示「会话已在另一台设备更新」，不静默跳题 |
| 10 | 删除重装 App | 本地全清；登录后首轮拉取云端镜像恢复进度/记录/收藏/覆盖（这是本设计的核心收益）；未登录则与今天一样从零开始 |
| 11 | 同步中途令牌过期/断网 | 该轮中止，已合并到本地的部分保留，未推送部分留在待推状态，下次触发续推；不产生半写状态（域文档整文档写，单次写本身原子） |
| 12 | 一台设备时钟被大幅调快后产生「未来时间」条目 | 该条会在 LWW 中长期胜出——风险已知。缓解：`t` 的 high-water 只防回拨不防快进；是否引入「服务端时间校准偏移」列 §7 待评审 |

---

## 6. 分期落地计划、回滚与改动面

### 6.1 分期（每期独立可发版、可回滚，顺序有依赖）

- **第 0 期（地基，不改变用户可见行为）**
  - `FirebaseAuthStore` 补 uid 保存（钥匙串/UserDefaults 口径与 refreshToken 分开说明）；`FirestoreClient` 扩展：解析并回传文档 `updateTime`、支持多级路径、支持带 precondition 的写、支持服务端时间戳占位。
  - 线上规则**合并**新增 `userSync` match 并完成 §4 规则测试。
  - 新增本机 `deviceId` 生成与同步状态文件骨架；同步总开关（默认关）。
- **第 1 期（进度 + 收藏，风险最低）**
  - progress、favorites 两域的拉取合并与推送；「我的」页同步状态展示（上次同步时间/失败提示，沿用现有展示习惯）。开关灰度打开。
- **第 2 期（作答记录 + 会话）**
  - quizRecords、session 两域接入；错题本/统计在双设备实测下验收口径不漂移。
- **第 3 期（文字覆盖）**
  - overrides 域接入；墨迹与覆盖层是否同步在本期开始前单独评审（§7），不默认纳入。
- **第 4 期（共享内容写回协议，与进度同步解耦、可并行排期）**
  - `CloudSyncStore` 全部写路径切到 §3 的 baseRevision 协议（含缓存绕过、412 表现、加卡防重号）；网页编辑器是否同步改造按 §7 评审结论执行。

### 6.2 回滚方式

- **功能级回滚**：关同步总开关 → App 立即回到纯本地行为；本地业务文件格式从未改动，无需数据迁移回滚。
- **数据级回滚**：云端 `userSync` 数据只是镜像，删除整棵 `userSync/{uid}` 不影响任何设备继续本地使用（下次开启同步会以本地为准重新建镜像——需在实现期明确「云端为空 + 本地有数据」的首推语义，防止误删后被空镜像反向覆盖：约定本地条目齐全时以本地为初始镜像）。
- **规则级回滚**：规则发布前备份现有全文；回滚 = 恢复备份并单独摘除 `userSync` match，不动其余条文。
- **版本级回滚**：`schemaVersion` 高于客户端支持版本时该域只读不写，旧版 App 不会破坏新结构；发版回退到旧包时进度同步自动停摆、本地学习不受影响。
- **第 4 期单独回滚**：precondition 写可降级为现无条件写（开关控制），但降级即恢复 §3.1 的覆盖风险，只作应急手段，须在发布说明中明示。

### 6.3 预计改动面（文件级）

| 文件 | 预计改动 |
|---|---|
| `StudyApp/FirebaseAuthStore.swift` | 解码并保存 uid（`localId`）；登出/换账号时通知同步层做归属校验 |
| `StudyApp/FirestoreClient.swift` | `FirestoreDocument` 增加 `updateTime`；多级文档路径；带 precondition 的写方法；服务端时间戳值类型 |
| 新增 `StudyApp/ProgressSyncStore.swift`（暂名） | 同步引擎：deviceId、同步状态、各域合并（LWW）、推拉调度、归属 uid 校验 |
| `StudyApp/ProgressStore.swift` | 变更钩子（toggle/prune 后通知同步层标脏）；接受合并结果写回本地集合 |
| `StudyApp/QuizModels.swift`（`QuizStore`） | `recordAnswer / toggleFavorite / session` 变更钩子；合并结果写回 `records / favoriteIds / session` |
| `StudyApp/CardOverridesStore.swift` | 第 3 期：`setText / clearTextOverrides` 变更钩子与合并写回 |
| `StudyApp/CloudSyncStore.swift` | 第 4 期：全部写路径改走 baseRevision 协议；文档缓存支持强制新拉取与写后失效 |
| `StudyApp/ContentStore.swift` | 基本不动（内容合并链路不变）；仅可能需要暴露「某 docId 刚被刷新」信号给编辑冲突预检 |
| `StudyApp/ProfileView.swift` | 同步状态区：开关、上次同步时间、失败提示、换账号归属二选一弹窗入口 |
| `StudyApp/LoginView.swift` | 登录成功后触发首轮同步/归属校验的衔接（如有） |
| `StudyApp.xcodeproj/project.pbxproj` | 新增文件登记 |
| `StudyAppUITests/` | 新增双端合并与冲突用例（模拟器侧以种子数据 + 本地合并单测为主；真实双设备/规则测试为人工验收项） |
| 线上 Firestore 规则（控制台，无仓库文件） | 合并新增 `userSync` match + 规则测试记录 |
| `docs/` | 本稿评审通过后补一页实现期口径文档（分片阈值监控、墓碑清理周期等运行口径） |

明确**不动**的：`content.json` 格式与 revision 分发、`quizPrivate` 通道与规则、网页三页（beisong/tiyu/quiz）的既有同步逻辑（除非 §7 评审决定改造网页编辑器写回）。

---

## 7. 待评审（拿不准、留给后续评审拍板）

1. **uid 的取得方式**：解析登录响应的 `localId` 字段，还是解 idToken 的 `sub` claim？前者改动小，后者每次刷新令牌都能自校验。且现有规则（`quizPrivate`）用的是邮箱口径，新私有域改用 uid 后，线上规则将长期存在「邮箱 / uid」两套写法，是否接受？
2. **作答记录的计数丢失**：§2.3 的整条 LWW 会在双设备并发刷同一题时少计 `attempts / wrongCount`。接受 v1 代价，还是直接上「按设备分片、读时聚合」？这决定第 2 期的结构，不宜开工后改。
3. **域文档推送是否也要 precondition**：§2.3 v1 用「推前必拉 + 整文档写」近似收敛；若评审要求严格无丢失，域文档可复用 §3 协议，代价是多一轮往返与冲突重试逻辑。
4. **网页端是否纳入**：网页刷题页的答题记录（localStorage）与网页编辑器（共享文档的另一写入者）都不在本稿默认范围内。尤其编辑器不改造时，§3 协议只能防住 App 之间的冲突——是否接受这一边界，或把网页编辑器改造并入第 4 期？
5. **墨迹 / 覆盖层 / 头像的二进制同步**：Firestore 文档不适合存 PKDrawing 与图片；若要同步需引入 Cloud Storage 通道（现项目零先例、规则与客户端都要新建）。v1 明确不做，是否排期另立项？
6. **时钟可信度**：LWW 的 `t` 完全依赖客户端时钟。除 high-water 外，是否引入登录/同步时向服务端时间校准的偏移量？引入后条目 `t` 的语义要统一改口径，影响全部域。
7. **墓碑保留期与 prune 墓碑化**：墓碑保留多久清理（建议值 180 天，未定）；`prune` 丢弃的已删卡条目，是即时以墓碑回推云端还是等清理周期顺带处理？
8. **分片触发后的迁移方式**：域文档超 700KB 阈值时，在线迁移（双写过渡）还是停机迁移？单用户场景影响小，但方式需先定。
9. **换账号时「并入本机进度」的默认项**：§5 #7 给了二选一，哪个作默认高亮、备份副本保留多久，属产品口径，需用户拍板。
10. **集合命名**：`userSync/{uid}/domains/{domain}`（方案 A） vs 其他命名；一旦上线不可改名（只能迁移），请在第 0 期前定死。
