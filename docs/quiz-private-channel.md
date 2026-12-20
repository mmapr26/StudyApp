# StudyApp 刷题私有题库通道（v2.8.0）

商业题库不进公开仓库、公开 `content.json`、公开网页或公开安装包。公开包只带自写样例题；正式题库优先私人包 Bundle 内置 `quiz-bank.json`（离线可刷），登录后的 Firestore 私有集合 `quizPrivate` 同步为可选更新，也可用户本机导入 JSON。

## Schema

每题至少包含：

- `id`：按来源稳定，不编码映射后的章节。
- `subject`：`beisong` / `tiyu`。
- `partId`：教基四大部分；体育可为空。
- `chapterId`：教基为超格 32 章 id；体育为学科名/id。
- `subchapterId`：体育子章节名/id；教基可为空。
- `order`：章内顺序。
- `originalChapter` / `originalPage` / `cardKey`：来源追溯与卡片关联。
- `source` / `year` / `type` / `stem`。
- `options`：对象数组 `{key, text, imageURL?}`，预留选项图片。
- `answer`：统一数组；单选/判断 1 个，多选多个。
- `explanation`：允许为空。
- `knowledgeTags` / `qualityFlags`：数组。
- `groupId` / `material` / `stemImageURL`：材料题与题干图预留。

题库 envelope 还可带 `mappings`（题目→知识点映射数组，每条
`{questionId, knowledgeId, role, uncertain, reason?}`；教基 knowledgeId
为卡片 webKey，体育为卡 id）。本地导入与私人包内置题库会保留 mappings；
Firestore 私有同步经 `meta.mappingChunkIds` 下发映射分片（见下），
旧清单没有映射分片时同步后 mappings 为空、不沿用旧题库映射。

## autoFreq 自动高频标识

频次不在公开仓库 / 公开包 / `content.json` 里预置，而是在本机由私有题库
所带的 `mappings` 现算（`StudyApp/AutoFreq.swift`）：只算
`role=primary` 且 `uncertain=false`，按题次计（同一题只计一次）；
高频章取章节频次 Top 5，高频知识点 primary 题次 ≥ 3（阈值写死）。
章节频次按知识点归属汇总（教基章节 id / 体育学科名），不按题目
`chapterId`。聚合只含知识点 ID + 题次、不含题目原文，但仍不把聚合文件
提交公开仓库，避免外发商业题库分布数据。徽标与人工星级分层共存，
开关在「我的 → 显示与布局 → 自动高频标识」，关掉只藏标识层徽标与题目详情考点区。
频次是现有题库映射题次，不是真题考频。数据侧复算核对：

```bash
python3 tools/quiz/autofreq_check.py --self-test
python3 tools/quiz/autofreq_check.py --bank /private/path/quiz-bank.json \
  --content StudyApp/Resources/content.json \
  --aggregates /private/path/mapping-full/aggregates.json \
  --autofreq /private/path/mapping-full/autofreq.json
```

## 徽标点击跳转

点 autoFreq 徽标（知识点「高频 N」/ 章节「高频章 N」）直接定位到该
知识点 / 章节的映射题组（`StudyApp/QuizJump.swift`）：primary +
secondary 都挂、uncertain 不挂，主考点在前，左右滑动看相邻题；
题目页以 sheet 呈现，关掉回原章节 / 知识点位置，浏览位置不动。
目标题在本机缓存时直接打开；未缓存时按需下载所在分片
（`QuizStore.ensureQuestions`：`meta.chunkIndex` 有索引只下命中分片，
无索引按 `chunkIds` 顺序扫描找到即停），下载中显示加载态，
失败显式报错并给重试（含未登录时先登录）。下载到的题目合并进
本机题库落盘，下次直达。口径核对：

```bash
python3 tools/quiz/quizjump_check.py --self-test
python3 tools/quiz/quizjump_check.py --bank /private/path/quiz-bank.json
```

## 一题多处标记

同一题在每个映射知识点处都标记：primary 处显示完整考频标识
（橙色实线「高频 N」，N 只计 primary 题次、达阈值才挂）；secondary 处
显示蓝色虚线「关联 N」（N 为该知识点作为关联考点的题次，不计入考频、
不进高频判定）。一个知识点可同时挂两种徽标。点「关联 N」只跳关联题组
（题数与 N 一致）；题目详情（跳转页与刷题页解析区）反向列主考点 +
次考点，点任一考点以 sheet 打开对应卡片翻页器，关掉回题目原处；
映射知识点找不到卡片时如实列出但不可点。uncertain 映射不标记、
不挂跳转。口径核对（只输出聚合计数）：

```bash
python3 tools/quiz/multimark_check.py --self-test
python3 tools/quiz/multimark_check.py \
  --mappings /private/path/mapping-full/mappings.json \
  --content StudyApp/Resources/content.json
```

导入与私有同步共用 App 内校验器；数据侧可用：

```bash
python3 tools/quiz/validate_quiz_bank.py /private/path/quiz-bank.json --out-dir /private/path/quiz-chunks
```

## Firestore 分片

按序列化字节拆分，单片 `payloadJson` 不超过 700,000 字节；一章可多片。图片不进 Firestore，只存 URL。

`quizPrivate/meta`：

```json
{
  "schemaVersion": 1,
  "revision": 1,
  "totalQuestions": 6600,
  "chunkIds": ["chunk-0001", "chunk-0002"],
  "chunkIndex": {"question-id-1": "chunk-0001"},
  "mappingChunkIds": ["mapping-chunk-0001"],
  "updatedAt": "..."
}
```

`chunkIndex`（题目 id → 所在分片）与 `mappingChunkIds`（映射分片清单）
可选：没有索引时跳转按分片顺序扫描，没有映射分片时同步后无 mappings。
注意 `chunkIndex` 全量进 meta 文档，题量大时先估算文档大小
（Firestore 单文档上限 1MiB）；超限需改索引分片方案再灌入。

`quizPrivate/chunk-0001`：

```json
{
  "schemaVersion": 1,
  "revision": 1,
  "questionCount": 300,
  "byteCount": 650000,
  "payloadJson": "[{\"id\":\"...\"}]"
}
```

映射分片 `quizPrivate/mapping-chunk-0001` 同构，`payloadJson` 是
`QuizMapping` 数组的 JSON 字符串，同样按 700,000 字节拆片。

## 规则合并要求

`quizPrivate` 必须只允许本人账号读取。规则要与现有 `beisong` / `tiyu` 规则合并，并做规则测试；不能用一份新规则覆盖现有规则。未完成规则合并与测试前，不要上传商业题库。

规则意图示例（需按现有规则文件合并，不能直接整份替换）：

```javascript
match /quizPrivate/{docId} {
  allow read: if request.auth != null
    && request.auth.token.email == "mmmapr26@gmail.com";
  allow write: if request.auth != null
    && request.auth.token.email == "mmmapr26@gmail.com";
}
```

规则测试至少覆盖：未登录读 `quizPrivate/meta` 被拒；其他账号读被拒；本人账号可读；现有 `beisong` / `tiyu` 公开读与本人写不回归。

## 网页刷题页与离线缓存（第8项，代码已完成、未部署）

现有教基页（beisong.html）与体育页（tiyu-fuxi.html）均无刷题入口，
新建独立页 `web/quiz.html`（部署目标：站点根目录 `quiz.html`）：

- 页面代码不含任何商业题库数据；登录本人账号后从 `quizPrivate`
  拉取 meta + 题目分片 + 映射分片，校验题量后存入浏览器 IndexedDB
  （`study-quiz` 库 `active-bank`），之后打开页面可离线继续刷，
  答题记录存 localStorage；也可本地导入 `quiz-bank.json`（只存本机）。
- 非本人邮箱在前端即拒绝同步；真正的门禁仍是 Firestore 规则，
  前端检查不能替代规则。
- 部署文件清单（第10项执行，本项未部署）：仅新增 `quiz.html` 一个文件，
  不改 beisong.html / tiyu-fuxi.html；部署前先核对线上现状并备份站点文件。
  部署前提：`quizPrivate` 规则合并 + 规则测试完成且题库已灌入，
  否则页面只能走本地导入。

App 侧离线口径（v2.13.6 实锤后修订）：私人包内置题库是正式题库的
首选来源，装上即离线可刷，不依赖登录与网络；Firestore 私有同步降为
可选的「检查题库更新」，失败 / 未登录只在刷题页头部 inline 提示，
不弹窗、不影响本地题库继续刷。

- 注入位置（规范）：IPA 内 `Payload/Study.app/quiz-bank.json`
  （App Bundle 根目录）。把文件放进 `StudyApp/Resources/quiz-bank.json`
  再构建时可能落到包内 `Resources/` 子目录，App 兼容读取该位置并
  枚举包内兜底，但注入与交付断言一律以根目录为准。
  `.gitignore` 拦截该文件、只注入本人包，公开 CI 打包后有防泄漏断言，
  绝不把 `quiz-bank.json` 提交进仓库。
- 注入后回读断言（交付前必跑，任一不符禁止交付）：

  ```bash
  python3 tools/quiz/check_private_pack.py /private/path/StudyApp-private.ipa \
      --expect-revision 6 --expect-questions 11104
  python3 tools/quiz/check_private_pack.py --self-test
  ```

  断言包内恰有一份 `quiz-bank.json` 且在规范位置、JSON 可解析、
  schemaVersion 受支持、revision 与题量符合预期、题目 id 唯一。
  只输出聚合计数，不打印题目内容。
- 启动选择（`StudyApp/Models/QuizBankSelection.swift` 纯逻辑，单测钉死）：
  内置存在且校验通过时，优先于样例题、旧 revision 本机缓存、
  同 revision 但题量更少的本机缓存；仅本机同步/导入题库 revision
  更高（或同 revision 题量不少于内置）才保留本机。首次采用内置即
  落盘 `Documents/quiz/active-bank.json`（原子写），后续零网络。
  内置文件存在但读取/解码/校验失败时记日志并在刷题页头部非阻断
  提示，不静默回退样例题；公开包无内置文件不报诊断、保留样例口径。
  内置文件接受完整 envelope、导入格式（缺 sourceKind/sourceLabel/
  savedAt）与裸题目数组三种写法。
- 检查更新不做降级替换：云端 revision 未高于当前本地题库时保留
  本地并 inline 说明；成功更新后落盘 active-bank 并 inline 提示。
  导入错误仍弹窗（显式操作）；有内置时刷题页只提供「恢复内置题库」，
  不提供切回样例题。按需下载的分片题目合并后同样落盘。
  Swift 编译与模拟器 UI 测试走 CI，本地（Linux）只能做校验器/分片/
  缓存逻辑模拟验证。

## 规则现状核对（2026-12-05，只读）

- 仓库内无 Firestore rules 文件、无 firebase.json，本机无 Firebase CLI
  登录态，无法安全读取/备份线上现有规则全文，因此未盲改线上规则。
- 只读探查：未登录请求 `quizPrivate/meta` 返回 403，说明该集合当前
  不是公开可读（与生产模式默认拒绝一致）；本人账号可读、其他账号
  被拒、beisong/tiyu 不回归三项尚待规则合并后实测。
- 待执行步骤（需 Firebase 控制台或 CLI 登录后做）：①导出并备份现有
  规则全文；②在现有规则内合并上文 `quizPrivate` match（只允许本人
  邮箱读写），不整份覆盖；③规则测试覆盖未登录被拒、其他账号被拒、
  本人可读、beisong/tiyu 公开读与本人写不回归；④测试通过后再用
  校验器分片（meta + chunk + mapping-chunk）灌入 `quizPrivate`，
  绝不灌入公开可读集合。meta 含全量 chunkIndex 时先核对单文档
  1MiB 上限（revision 3 的 meta JSON 约 338KB，预估未超，灌入时复核）。
