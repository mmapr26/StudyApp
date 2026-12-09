/**
 * Firestore 规则越权用例（P1-9）。
 *
 * 被测规则：同目录 firestore.rules（来源与已知差异见同目录 README.md）。
 * 规则口径：
 *   - beisong / tiyu：公开读，仅管理员 UID 可写；
 *   - quizPrivate：仅所有者可读（线上合并版口径）；
 *   - 其余集合：默认拒绝。
 * 所有者 = mmmapr26@gmail.com 对应账号：
 *   - beisong/tiyu 规则认 UID：5y7OsHZ1ZfOB4Eo8AGbUlZEo9SI2（规则文件内写死）；
 *   - quizPrivate 规则意图（docs/quiz-private-channel.md）认邮箱 claim。
 *   测试的所有者 context 同时带上这两个身份，两种口径都能命中。
 *
 * 运行：由 CI 的 firebase-tools emulator 包裹（emulators:exec --only firestore），
 * 或本地 `firebase emulators:exec --only firestore "npm test"`（需 Java）。
 */
const fs = require('fs');
const path = require('path');
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');

const OWNER_UID = '5y7OsHZ1ZfOB4Eo8AGbUlZEo9SI2';
const OWNER_EMAIL = 'mmmapr26@gmail.com';
const OTHER_UID = 'some-other-user-uid';
const OTHER_EMAIL = 'other@example.com';

let testEnv;

function emulatorHostPort() {
  const hostPort = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
  const [host, port] = hostPort.split(':');
  return { host, port: Number(port) };
}

beforeAll(async () => {
  const { host, port } = emulatorHostPort();
  testEnv = await initializeTestEnvironment({
    projectId: 'demo-studyapp-rules',
    firestore: {
      rules: fs.readFileSync(path.join(__dirname, 'firestore.rules'), 'utf8'),
      host,
      port,
    },
  });
  // 关规则直写种子文档，保证读用例读的是真实存在的文档。
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await db.doc('beisong/meta').set({ version: 1 });
    await db.doc('tiyu/meta').set({ version: 1 });
    await db.doc('quizPrivate/meta').set({ revision: 1 });
  });
});

afterAll(async () => {
  await testEnv.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await db.doc('beisong/meta').set({ version: 1 });
    await db.doc('tiyu/meta').set({ version: 1 });
    await db.doc('quizPrivate/meta').set({ revision: 1 });
  });
});

function anonDb() {
  return testEnv.unauthenticatedContext().firestore();
}
function otherDb() {
  return testEnv
    .authenticatedContext(OTHER_UID, { email: OTHER_EMAIL })
    .firestore();
}
function ownerDb() {
  return testEnv
    .authenticatedContext(OWNER_UID, { email: OWNER_EMAIL })
    .firestore();
}

describe('未登录越权', () => {
  test('未登录写 beisong/meta 被拒', async () => {
    await assertFails(anonDb().doc('beisong/meta').set({ version: 2 }));
  });

  test('未登录写 tiyu/meta 被拒', async () => {
    await assertFails(anonDb().doc('tiyu/meta').set({ version: 2 }));
  });

  test('未登录读 quizPrivate/meta 被拒', async () => {
    await assertFails(anonDb().doc('quizPrivate/meta').get());
  });
});

describe('非所有者越权', () => {
  test('非所有者账号读 quizPrivate/meta 被拒', async () => {
    await assertFails(otherDb().doc('quizPrivate/meta').get());
  });

  test('非所有者账号写 beisong/meta 被拒', async () => {
    await assertFails(otherDb().doc('beisong/meta').set({ version: 2 }));
  });

  test('非所有者账号写 tiyu/meta 被拒', async () => {
    await assertFails(otherDb().doc('tiyu/meta').set({ version: 2 }));
  });
});

describe('所有者放行', () => {
  // 已知差异：同目录 firestore.rules 是 2026-12-01 存档版，全文没有
  // quizPrivate 段（该段按 docs/quiz-private-channel.md 应在线上规则里
  // 合并、但合并版全文未存回本地）。对这份副本，本用例必然失败，
  // 故先 skip 并在此留钉子：从 Firebase 控制台导出线上现行规则全文、
  // 替换这份副本后，把 test.skip 改回 test 即转入正式断言。
  // 规则本身不在本测试里改动（任务口径：不许改规则）。
  test.skip('所有者读 quizPrivate/meta 放行（待线上规则全文替换副本后启用）', async () => {
    await assertSucceeds(ownerDb().doc('quizPrivate/meta').get());
  });

  test('已登录编辑账号（所有者）写 beisong/meta 放行', async () => {
    await assertSucceeds(ownerDb().doc('beisong/meta').set({ version: 2 }));
  });

  test('已登录编辑账号（所有者）写 tiyu/meta 放行', async () => {
    await assertSucceeds(ownerDb().doc('tiyu/meta').set({ version: 2 }));
  });
});

describe('公开读不回归', () => {
  test('未登录读 beisong/meta 放行（公开读）', async () => {
    await assertSucceeds(anonDb().doc('beisong/meta').get());
  });

  test('未登录读 tiyu/meta 放行（公开读）', async () => {
    await assertSucceeds(anonDb().doc('tiyu/meta').get());
  });
});
