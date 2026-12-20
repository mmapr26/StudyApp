// 口径出处：StudyApp/Models/QuizBankSelection.swift 文件头——
// 私人包内置题库优先于样例 / 旧 revision / 同 revision 更小题量的
// 本机缓存；仅本机 revision 更高（或同 revision 题量不少于内置）
// 才保留本机；内置损坏产出诊断、不静默样例；同步失败文案在已有
// 完整题库时明确「当前本地题库可继续离线刷」。
import XCTest
@testable import Study

final class QuizBankSelectionTests: XCTestCase {

    private func question(_ id: String) -> QuizQuestion {
        QuizQuestion(
            id: id, subject: .beisong, partId: "edu",
            chapterId: "ch-edu-1", order: 1,
            type: .single, stem: "题干 \(id)",
            options: [QuizOption(key: "A", text: "甲"),
                      QuizOption(key: "B", text: "乙")],
            answer: ["A"], explanation: "解析 \(id)")
    }

    private func bank(sourceKind: String, revision: Int, count: Int,
                      label: String = "测试题库") -> QuizBankEnvelope {
        QuizBankEnvelope(
            schemaVersion: 1, revision: revision,
            sourceKind: sourceKind, sourceLabel: label,
            savedAt: Date(timeIntervalSince1970: 0),
            questions: (0..<count).map { question("\(sourceKind)-\(revision)-\($0)") })
    }

    private var sample: QuizBankEnvelope {
        bank(sourceKind: "sample", revision: 1, count: 8, label: "自写样例题")
    }

    /// 内置按 rev6 / 100 题缩比模拟（选择逻辑只看 revision 与题量关系）。
    private var bundled: QuizBankEnvelope {
        bank(sourceKind: "private", revision: 6, count: 100, label: "私有题库")
    }

    // MARK: 选择逻辑

    func testNoLocalWithBundledUsesBundledAndPersists() {
        let selection = QuizBankSelector.select(
            local: nil, bundled: bundled, sample: sample)
        XCTAssertEqual(selection.origin, .bundled)
        XCTAssertEqual(selection.bank.questions.count, 100)
        XCTAssertEqual(selection.bank.revision, 6)
        XCTAssertEqual(selection.bank.sourceKind, "bundled")
        XCTAssertEqual(selection.bank.sourceLabel, "正式题库")
        XCTAssertTrue(selection.shouldPersistBundled)
        XCTAssertNil(selection.diagnostic)
        XCTAssertEqual(selection.bundledInfo,
                       QuizBundledBankInfo(revision: 6, questionCount: 100))
    }

    func testSampleActiveWithBundledUsesBundled() {
        // 用户实锤场景之一：本机 active-bank 是样例题，内置全量必须顶上。
        let selection = QuizBankSelector.select(
            local: sample, bundled: bundled, sample: sample)
        XCTAssertEqual(selection.origin, .bundled)
        XCTAssertEqual(selection.bank.questions.count, 100)
        XCTAssertTrue(selection.shouldPersistBundled)
    }

    func testOlderRevisionLocalWithBundledUsesBundled() {
        // 旧同步 / 旧导入缓存（rev5）不能盖掉内置 rev6。
        let local = bank(sourceKind: "private", revision: 5, count: 100)
        let selection = QuizBankSelector.select(
            local: local, bundled: bundled, sample: sample)
        XCTAssertEqual(selection.origin, .bundled)
        XCTAssertEqual(selection.bank.revision, 6)
        XCTAssertTrue(selection.shouldPersistBundled)
    }

    func testSameRevisionSmallerLocalWithBundledUsesBundled() {
        // 同 rev6 但只有残缺题量（按需下载合并出的小缓存）不能盖掉内置。
        let local = bank(sourceKind: "private", revision: 6, count: 12)
        let selection = QuizBankSelector.select(
            local: local, bundled: bundled, sample: sample)
        XCTAssertEqual(selection.origin, .bundled)
        XCTAssertEqual(selection.bank.questions.count, 100)
        XCTAssertTrue(selection.shouldPersistBundled)
    }

    func testHigherRevisionLocalWinsOverBundled() {
        // 真正的更新（同步到 rev7）不被内置 rev6 盖掉。
        let local = bank(sourceKind: "private", revision: 7, count: 100)
        let selection = QuizBankSelector.select(
            local: local, bundled: bundled, sample: sample)
        XCTAssertEqual(selection.origin, .local)
        XCTAssertEqual(selection.bank.revision, 7)
        XCTAssertFalse(selection.shouldPersistBundled)
        XCTAssertEqual(selection.bundledInfo?.revision, 6)
    }

    func testSameRevisionFullLocalWinsOverBundled() {
        let local = bank(sourceKind: "imported", revision: 6, count: 100)
        let selection = QuizBankSelector.select(
            local: local, bundled: bundled, sample: sample)
        XCTAssertEqual(selection.origin, .local)
        XCTAssertFalse(selection.shouldPersistBundled)
    }

    func testPersistedBundledCopyStaysBundledWithoutRepersist() {
        // 首次采用内置落盘后的副本：下次启动来源仍是内置、不重复落盘。
        let copy = bank(sourceKind: "bundled", revision: 6, count: 100,
                        label: "正式题库")
        let selection = QuizBankSelector.select(
            local: copy, bundled: bundled, sample: sample)
        XCTAssertEqual(selection.origin, .bundled)
        XCTAssertFalse(selection.shouldPersistBundled)
        XCTAssertNil(selection.diagnostic)
    }

    func testNoBundledWithLocalUsesLocalWithoutDiagnostic() {
        // 公开包无内置文件是正常状态，不报诊断。
        let local = bank(sourceKind: "private", revision: 6, count: 100)
        let selection = QuizBankSelector.select(
            local: local, bundled: nil, sample: sample)
        XCTAssertEqual(selection.origin, .local)
        XCTAssertNil(selection.diagnostic)
        XCTAssertNil(selection.bundledInfo)
    }

    func testNoBundledNoLocalFallsBackToSampleWithoutDiagnostic() {
        let selection = QuizBankSelector.select(
            local: nil, bundled: nil, sample: sample)
        XCTAssertEqual(selection.origin, .sample)
        XCTAssertEqual(selection.bank.questions.count, 8)
        XCTAssertNil(selection.diagnostic)
    }

    // MARK: 内置损坏 → 诊断状态（不静默样例）

    func testCorruptBundledWithSampleFallbackShowsDiagnostic() {
        let selection = QuizBankSelector.select(
            local: sample, bundled: nil,
            bundledDiagnostic: "内置题库文件解码失败，未使用该题库。",
            sample: sample)
        XCTAssertEqual(selection.origin, .sample)
        let diagnostic = try? XCTUnwrap(selection.diagnostic)
        XCTAssertTrue(diagnostic?.contains("内置题库文件解码失败") == true)
        XCTAssertTrue(diagnostic?.contains("自写样例题") == true)
        XCTAssertNil(selection.bundledInfo)
    }

    func testCorruptBundledWithValidLocalKeepsLocalAndShowsDiagnostic() {
        let local = bank(sourceKind: "private", revision: 6, count: 100)
        let selection = QuizBankSelector.select(
            local: local, bundled: nil,
            bundledDiagnostic: "内置题库校验未通过（3 处问题），未使用该题库。",
            sample: sample)
        XCTAssertEqual(selection.origin, .local)
        XCTAssertTrue(selection.diagnostic?.contains("校验未通过") == true)
        XCTAssertTrue(selection.diagnostic?.contains("可离线刷") == true)
    }

    func testCorruptLocalCacheWithSampleFallbackShowsDiagnostic() {
        let selection = QuizBankSelector.select(
            local: nil,
            localDiagnostic: "本机题库缓存读取失败，未使用缓存题库。",
            bundled: nil, sample: sample)
        XCTAssertEqual(selection.origin, .sample)
        XCTAssertTrue(selection.diagnostic?.contains("本机题库缓存") == true)
    }

    // MARK: 解码器（注入格式容错 + 损坏可诊断）

    func testDecodeCorruptDataFailsWithDiagnostic() {
        let result = QuizBankLoader.decode(
            data: Data("not json".utf8), sourceName: "内置题库",
            fallbackSourceKind: "bundled", fallbackSourceLabel: "正式题库")
        guard case .failure(let failure) = result else {
            return XCTFail("损坏数据应解码失败")
        }
        XCTAssertTrue(failure.diagnostic.contains("内置题库"))
        XCTAssertEqual(failure.logDetail, "decode_failed")
    }

    func testDecodeValidationFailureFailsWithDiagnostic() throws {
        // 重复 id：解码能过、校验不过，必须产出诊断而不是静默样例。
        let bad = QuizBankEnvelope(
            schemaVersion: 1, revision: 6, sourceKind: "private",
            sourceLabel: "私有题库", savedAt: Date(timeIntervalSince1970: 0),
            questions: [question("dup"), question("dup")])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let result = QuizBankLoader.decode(
            data: try encoder.encode(bad), sourceName: "内置题库",
            fallbackSourceKind: "bundled", fallbackSourceLabel: "正式题库")
        guard case .failure(let failure) = result else {
            return XCTFail("校验未通过应失败")
        }
        XCTAssertTrue(failure.diagnostic.contains("校验未通过"))
        XCTAssertTrue(failure.logDetail.hasPrefix("validation_failed"))
    }

    func testDecodeImportFormatWithoutMetaFields() throws {
        // 注入文件若是导入格式（缺 sourceKind/sourceLabel/savedAt），
        // 也必须能读，不能整库静默读不到。
        let json = """
        {"schemaVersion":1,"revision":6,"questions":[
          {"id":"q1","subject":"beisong","partId":"edu","chapterId":"ch-edu-1",
           "order":1,"type":"single","stem":"题干",
           "options":[{"key":"A","text":"甲"},{"key":"B","text":"乙"}],
           "answer":["A"],"explanation":"解析"}]}
        """
        let result = QuizBankLoader.decode(
            data: Data(json.utf8), sourceName: "内置题库",
            fallbackSourceKind: "bundled", fallbackSourceLabel: "正式题库")
        guard case .success(let envelope) = result else {
            return XCTFail("导入格式应可解码")
        }
        XCTAssertEqual(envelope.revision, 6)
        XCTAssertEqual(envelope.questions.count, 1)
        XCTAssertEqual(envelope.sourceKind, "bundled")
    }

    func testDecodeBareQuestionArray() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let result = QuizBankLoader.decode(
            data: try encoder.encode([question("q1")]), sourceName: "内置题库",
            fallbackSourceKind: "bundled", fallbackSourceLabel: "正式题库")
        guard case .success(let envelope) = result else {
            return XCTFail("裸题目数组应可解码")
        }
        XCTAssertEqual(envelope.questions.count, 1)
    }

    func testPeekMetadataAndLocalWinOverride() {
        // 稳态启动：本机已是内置副本，只 peek 内置元信息即可，
        // 选择器凭 override 报 bundledInfo 且不产生诊断。
        let json = "{\"revision\":6,\"questions\":[{},{},{}]}"
        let info = QuizBankLoader.peekMetadata(data: Data(json.utf8))
        XCTAssertEqual(info, QuizBundledBankInfo(revision: 6, questionCount: 3))
        XCTAssertNil(QuizBankLoader.peekMetadata(data: Data("not json".utf8)))

        let copy = bank(sourceKind: "bundled", revision: 6, count: 100,
                        label: "正式题库")
        let selection = QuizBankSelector.select(
            local: copy, bundled: nil,
            bundledInfoOverride: QuizBundledBankInfo(
                revision: 6, questionCount: 100),
            sample: sample)
        XCTAssertEqual(selection.origin, .bundled)
        XCTAssertEqual(selection.bundledInfo?.questionCount, 100)
        XCTAssertNil(selection.diagnostic)
        XCTAssertFalse(selection.shouldPersistBundled)
    }

    // MARK: 同步通知文案

    func testSyncFailureTextWithCompleteBankStatesOffline() {
        let text = QuizSyncNoticeText.failure(
            "检查题库更新失败，请检查网络后重试。", hasCompleteBank: true)
        XCTAssertTrue(text.contains("当前本地题库可继续离线刷"))
    }

    func testSyncNotSignedInTextWithCompleteBankStatesOffline() {
        let text = QuizSyncNoticeText.notSignedIn(hasCompleteBank: true)
        XCTAssertTrue(text.contains("未登录"))
        XCTAssertTrue(text.contains("当前本地题库可继续离线刷"))
    }

    func testSyncFailureTextWithSampleBankKeepsSampleHint() {
        let text = QuizSyncNoticeText.failure(
            "检查题库更新失败，请检查网络后重试。", hasCompleteBank: false)
        XCTAssertTrue(text.contains("自写样例题"))
        XCTAssertFalse(text.contains("当前本地题库可继续离线刷"))
    }

    func testSyncSuccessTextFormatsCount() {
        let text = QuizSyncNoticeText.success(questionCount: 11_104, revision: 7)
        XCTAssertTrue(text.contains("11,104"))
        XCTAssertTrue(text.contains("revision 7"))
    }

    func testCountFormatter() {
        XCTAssertEqual(QuizCountFormatter.string(8), "8")
        XCTAssertEqual(QuizCountFormatter.string(100), "100")
        XCTAssertEqual(QuizCountFormatter.string(11_104), "11,104")
        XCTAssertEqual(QuizCountFormatter.string(1_000_000), "1,000,000")
    }

    // MARK: UI 测试内置种子（全量题量级，确定性）

    func testBundledSeedIsFullSizeValidAndDeterministic() {
        let seed = QuizBundledBankSeed.envelope()
        XCTAssertEqual(seed.revision, 6)
        XCTAssertEqual(seed.questions.count, 11_104)
        XCTAssertEqual(seed.questions.first?.id, "uitest-bundled-00001")
        XCTAssertEqual(seed.questions.last?.id, "uitest-bundled-11104")
        XCTAssertTrue(QuizBankValidator.validate(
            schemaVersion: seed.schemaVersion,
            questions: seed.questions).isEmpty)
        // 种子走同一条选择路径：本机样例缓存 + 内置种子 → 正式题库全量。
        let selection = QuizBankSelector.select(
            local: sample, bundled: seed, sample: sample)
        XCTAssertEqual(selection.origin, .bundled)
        XCTAssertEqual(selection.bank.questions.count, 11_104)
        XCTAssertEqual(selection.bank.sourceLabel, "正式题库")
    }
}
