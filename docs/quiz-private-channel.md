# StudyApp 刷题私有题库通道（v2.8.0）

商业题库不进公开仓库、公开 `content.json`、公开网页或公开安装包。App 只带自写样例题；正式题库走登录后的 Firestore 私有集合 `quizPrivate`，或用户本机导入 JSON。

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
  "updatedAt": "..."
}
```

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
