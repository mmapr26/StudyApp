# Firestore 规则测试

## firestore.rules 的来源

本目录 `firestore.rules` 是**原样复制**（字节一致，md5 `d05bc9650ee894ef10780526242e9e15`），未改一字。来源：

```
~/workspace/goals/goal-6/files/jiaji-beisong-qingdan-jihua/firestore.rules
```

StudyApp 本仓此前没有规则文件；`~/mmapr26-site` 在本机不存在（站点走
Firebase Hosting / Cloud Shell 部署，无本地仓）。全盘只找到上面这一份
`firestore.rules` 存档。

## 已知差异（重要）

这份存档是 2026-12-01 版（beisong 6 文档 + tiyu 22 文档，管理员 UID
写权限，其余默认拒绝），**全文没有 `quizPrivate` 段**。按
`docs/quiz-private-channel.md`（2026-12-05），quizPrivate 段应当合并进
线上规则（仅本人邮箱 `mmmapr26@gmail.com` 可读写），且记忆口径里
quizPrivate 已在 2026-12-08 同步到 revision 6——说明线上现行规则应已
合并，但合并版全文从未存回本地，本机找不到。

后果：测试里的「所有者读 quizPrivate/meta 放行」用例对这份存档副本
必然失败，已先 `test.skip` 并在用例处留注（其余用例预期全过）。这是
在钉住这个缺口：请从 Firebase 控制台导出线上现行规则全文、替换本
文件后，把该用例的 `test.skip` 改回 `test` 即转入正式断言。
**不要为了让测试变绿而手改本文件凑规则**——本文件必须
始终与线上现行规则一致。

## 跑法

CI：`.github/workflows/firestore-rules.yml`（独立 workflow，与 build
并行，push/PR 只在 `firebase/**` 变化时触发）。

本地（需 Java + firebase-tools）：

```bash
cd firebase
npm install
npx firebase emulators:exec --only firestore "npm test"
```
