import Foundation

// MARK: - 题库来源选择（私人包内置优先，可单测）
//
// 背景（v2.13.6 实锤）：用户 iPad 刷题页只有自写样例题 8 题，点同步弹
// 「私有题库同步失败」。旧逻辑先读 Documents/quiz/active-bank.json，
// 仅当本机题库 sourceKind == "sample" 时才读 Bundle 内置 quiz-bank.json；
// 本机只要留有一份非 sample 的旧版 / 小题量缓存（旧同步、旧导入、
// 按需下载合并出的残缺题库），私人包内置的全量题库就永远不会被读到。
// 内置文件解码 / 校验失败时也静默回退样例题，无任何可诊断状态。
//
// 新口径：
// - Bundle 内置题库存在且校验通过时，优先级高于样例题、旧 revision
//   本机缓存、同 revision 但题量更少的本机缓存；
// - 仅当本机同步 / 导入题库 revision 更高，或同 revision 且题量不少于
//   内置时，才保留本机题库（真正的更新不被内置盖掉）；
// - 首次采用内置时由 QuizStore 落盘 active-bank.json，后续零网络；
// - 内置文件存在但读取 / 解码 / 校验失败时，产出可诊断文案（日志 +
//   刷题页非阻断提示），绝不静默样例；
// - 公开包没有内置文件是正常状态，不报诊断，样例口径保留。

/// 当前生效题库的来源（刷题页头部文案与按钮语义据此区分）。
enum QuizBankOrigin: String {
    /// 私人包 Bundle 内置题库（或其落盘副本）。
    case bundled
    /// 本机同步 / 导入 / 按需下载合并的题库。
    case local
    /// 自写样例题（公开包未灌入正式题库时）。
    case sample
}

/// 内置题库元信息（只留 revision / 题量，不在内存里再囤一份全量题目）。
struct QuizBundledBankInfo: Equatable {
    let revision: Int
    let questionCount: Int
}

/// 一次题库选择的结果：生效题库 + 来源 + 非阻断诊断 + 是否需落盘。
struct QuizBankSelection {
    let bank: QuizBankEnvelope
    let origin: QuizBankOrigin
    /// 非阻断诊断文案（刷题页头部展示）；无问题时为 nil。
    let diagnostic: String?
    /// 采用了 Bundle 内置题库、且本机尚无等效副本时为 true，
    /// 调用方应落盘 active-bank.json，后续启动零网络直达。
    let shouldPersistBundled: Bool
    /// 内置题库元信息；包内无内置（公开包）或内置损坏时为 nil。
    let bundledInfo: QuizBundledBankInfo?
}

enum QuizBankSelector {
    /// 本机题库是否应压过内置题库：revision 更高，或同 revision
    /// 且题量不少于内置。样例题永远不压内置。
    static func localShouldWin(localRevision: Int, localQuestionCount: Int,
                               localSourceKind: String,
                               bundledRevision: Int, bundledQuestionCount: Int) -> Bool {
        if localSourceKind == "sample" { return false }
        if localRevision > bundledRevision { return true }
        return localRevision == bundledRevision
            && localQuestionCount >= bundledQuestionCount
    }

    /// 纯选择逻辑：local / bundled 为已解码且校验通过的题库（nil 表示
    /// 不存在或加载失败，失败原因经 *Diagnostic 传入），sample 为兜底样例。
    /// bundledInfoOverride：调用方已确认本机题库压过内置、只 peek 了
    /// 内置元信息而未整库解码时传入（启动性能：稳态不解码第二遍全量
    /// 题库）。此时 bundled 为 nil，但 bundledInfo 仍要报给上层，
    /// 且不产生诊断。仅在本机为非样例题库时有效。
    static func select(local: QuizBankEnvelope?,
                       localDiagnostic: String? = nil,
                       bundled: QuizBankEnvelope?,
                       bundledDiagnostic: String? = nil,
                       bundledInfoOverride: QuizBundledBankInfo? = nil,
                       sample: QuizBankEnvelope,
                       now: Date = Date()) -> QuizBankSelection {
        if let bundled {
            let info = QuizBundledBankInfo(revision: bundled.revision,
                                           questionCount: bundled.questions.count)
            if let local,
               localShouldWin(localRevision: local.revision,
                              localQuestionCount: local.questions.count,
                              localSourceKind: local.sourceKind,
                              bundledRevision: bundled.revision,
                              bundledQuestionCount: bundled.questions.count) {
                // 本机是更新的同步 / 导入题库，或已落盘的内置副本：
                // 保留本机，不重复落盘。内置副本来源仍记为内置，
                // 头部继续显示「已内置本地 · 离线可刷」。
                return QuizBankSelection(
                    bank: local,
                    origin: local.sourceKind == "bundled" ? .bundled : .local,
                    diagnostic: nil,
                    shouldPersistBundled: false,
                    bundledInfo: info)
            }
            // 采用内置：统一来源口径，头部恒显示「正式题库」，
            // 不依赖注入文件里 sourceKind / sourceLabel 的写法。
            var adopted = bundled
            adopted.sourceKind = "bundled"
            adopted.sourceLabel = "正式题库"
            adopted.savedAt = now
            return QuizBankSelection(
                bank: adopted,
                origin: .bundled,
                diagnostic: nil,
                shouldPersistBundled: true,
                bundledInfo: info)
        }

        // 无可用内置（公开包未注入，或内置文件损坏），或本机已确认
        // 压过内置而只 peek 了内置元信息（bundledInfoOverride）。
        if let local, local.sourceKind != "sample" {
            return QuizBankSelection(
                bank: local,
                origin: local.sourceKind == "bundled" ? .bundled : .local,
                diagnostic: bundledDiagnostic.map {
                    $0 + " 当前继续使用本机题库，可离线刷。"
                },
                shouldPersistBundled: false,
                bundledInfo: bundledInfoOverride)
        }
        // 回退样例：内置损坏或本机缓存损坏都要明示，不能静默样例。
        let diagnostic: String?
        if let bundledDiagnostic {
            diagnostic = bundledDiagnostic
                + " 当前仅显示自写样例题，请重新安装私人包，或导入题库后继续。"
        } else if let localDiagnostic {
            diagnostic = localDiagnostic + " 当前仅显示自写样例题。"
        } else {
            diagnostic = nil
        }
        return QuizBankSelection(
            bank: sample,
            origin: .sample,
            diagnostic: diagnostic,
            shouldPersistBundled: false,
            bundledInfo: nil)
    }
}

// MARK: - 题库文件解码（内置 / 本机缓存共用，失败可诊断）

/// 题库加载失败：diagnostic 给刷题页非阻断提示，logDetail 只含
/// 失败类别与计数，进 AppLog，不含题目内容。
struct QuizBankLoadFailure: Error {
    let diagnostic: String
    let logDetail: String
}

enum QuizBankLoader {
    /// 私人包注入路径：规范位置是 App Bundle 根目录 quiz-bank.json
    /// （即 IPA 内 Payload/Study.app/quiz-bank.json）。同时兼容
    /// Resources/ 子目录（把文件放进 StudyApp/Resources 再构建时，
    /// 同步文件夹可能保留子目录），最后枚举包内兜底查找，
    /// 避免注入位置差一层就整库读不到。
    static func bundledBankURL(bundle: Bundle = .main) -> URL? {
        if let url = bundle.url(forResource: "quiz-bank", withExtension: "json") {
            return url
        }
        if let url = bundle.url(forResource: "quiz-bank", withExtension: "json",
                                subdirectory: "Resources") {
            return url
        }
        guard let enumerator = FileManager.default.enumerator(
            at: bundle.bundleURL, includingPropertiesForKeys: nil) else {
            return nil
        }
        var candidates: [URL] = []
        for case let file as URL in enumerator where file.lastPathComponent == "quiz-bank.json" {
            candidates.append(file)
        }
        // 路径最浅者优先（根目录 > 子目录）。
        return candidates.sorted { $0.path.count < $1.path.count }.first
    }

    /// 只 peek 内置题库元信息（revision / 题量），不构造全量题目：
    /// 本机题库已确认压过内置时，启动不必整库解码第二遍。
    /// 解析不出元信息（文件损坏等）返回 nil，调用方应走完整解码
    /// 产出诊断文案。
    static func peekMetadata(data: Data) -> QuizBundledBankInfo? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        if let array = object as? [Any] {
            return QuizBundledBankInfo(revision: 1, questionCount: array.count)
        }
        guard let dict = object as? [String: Any],
              let questions = dict["questions"] as? [Any] else {
            return nil
        }
        if let rawRevision = dict["revision"], !(rawRevision is NSNumber) {
            return nil
        }
        let revision = (dict["revision"] as? NSNumber)?.intValue ?? 1
        return QuizBundledBankInfo(revision: revision,
                                   questionCount: questions.count)
    }

    /// 解码题库文件并跑统一校验器。接受三种写法，注入 / 导入格式
    /// 差几个元字段不再整库读不到：
    /// 1. 完整 envelope（schemaVersion/revision/sourceKind/sourceLabel/
    ///    savedAt/questions/mappings/chunkIndex）；
    /// 2. 导入格式（schemaVersion/revision/questions/mappings，
    ///    缺 sourceKind/sourceLabel/savedAt 时用 fallback 补齐）；
    /// 3. 裸题目数组（revision 按 1 处理）。
    static func decode(data: Data, sourceName: String,
                       fallbackSourceKind: String,
                       fallbackSourceLabel: String) -> Result<QuizBankEnvelope, QuizBankLoadFailure> {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let envelope: QuizBankEnvelope
        if let full = try? decoder.decode(QuizBankEnvelope.self, from: data) {
            envelope = full
        } else if let imported = try? decoder.decode(QuizImportEnvelope.self, from: data) {
            envelope = QuizBankEnvelope(
                schemaVersion: imported.schemaVersion ?? QuizBankValidator.supportedSchemaVersion,
                revision: imported.revision ?? 1,
                sourceKind: fallbackSourceKind,
                sourceLabel: fallbackSourceLabel,
                savedAt: Date(timeIntervalSince1970: 0),
                questions: imported.questions,
                mappings: imported.mappings ?? [])
        } else if let questions = try? decoder.decode([QuizQuestion].self, from: data) {
            envelope = QuizBankEnvelope(
                schemaVersion: QuizBankValidator.supportedSchemaVersion,
                revision: 1,
                sourceKind: fallbackSourceKind,
                sourceLabel: fallbackSourceLabel,
                savedAt: Date(timeIntervalSince1970: 0),
                questions: questions)
        } else {
            return .failure(QuizBankLoadFailure(
                diagnostic: "\(sourceName)文件解码失败，未使用该题库。",
                logDetail: "decode_failed"))
        }

        let errors = QuizBankValidator.validate(
            schemaVersion: envelope.schemaVersion, questions: envelope.questions)
        guard errors.isEmpty else {
            return .failure(QuizBankLoadFailure(
                diagnostic: "\(sourceName)校验未通过（\(errors.count) 处问题），未使用该题库。",
                logDetail: "validation_failed count=\(errors.count)"))
        }
        return .success(envelope)
    }
}

// MARK: - 同步降为可选更新后的 inline 通知文案

/// 刷题页头部非阻断通知（同步成功 / 失败 / 未登录都走这里，不弹窗）。
struct QuizSyncNotice: Equatable {
    let text: String
    let isError: Bool
}

enum QuizSyncNoticeText {
    /// 已有完整本地题库时，同步相关失败统一带这句，明确可离线继续。
    static let offlineHint = "当前本地题库可继续离线刷。"

    static func notSignedIn(hasCompleteBank: Bool) -> String {
        if hasCompleteBank {
            return "未登录，未检查题库更新。\(offlineHint)"
        }
        return "未登录，未同步私有题库。登录后可同步正式题库；当前可先刷自写样例题。"
    }

    /// 失败 / 格式问题：detail 后附离线口径（已有完整题库时）或
    /// 样例口径（公开包未灌入时）。
    static func failure(_ detail: String, hasCompleteBank: Bool) -> String {
        let hint = hasCompleteBank ? offlineHint : "当前可先刷自写样例题。"
        if detail.isEmpty { return hint }
        let separator = detail.hasSuffix("。") || detail.hasSuffix("！")
            || detail.hasSuffix("？") ? " " : "。 "
        return detail + separator + hint
    }

    static func success(questionCount: Int, revision: Int) -> String {
        "题库已更新：共 \(QuizCountFormatter.string(questionCount)) 题"
            + "（revision \(revision)），已保存在本机，可离线刷。"
    }
}

/// 题量千分位格式（11,104），与地区设置无关、结果确定。
enum QuizCountFormatter {
    static func string(_ count: Int) -> String {
        let digits = String(abs(count))
        var grouped = ""
        for (index, char) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 {
                grouped.append(",")
            }
            grouped.append(char)
        }
        return count < 0 ? "-" + grouped : grouped
    }
}

// MARK: - UI 测试内置题库种子（合成自写题，不提交真题库）
//
// -uitest-bundled-bank-seed：以 revision 6 / 11,104 题的合成题库
// 模拟私人包内置，并模拟本机留有样例 active-bank 的用户场景，
// 走同一条 QuizBankSelector 选择路径，验刷题页头部显示正式题库
// 全量题量且无同步弹窗。种子只在内存生效、不落盘，
// 生成为确定性构造（id 按序号），选项数组共享同一份，
// 11,104 题构造与校验均为毫秒级，不拖慢 UI 测试启动。

enum QuizBundledBankSeed {
    static let launchArgument = "-uitest-bundled-bank-seed"
    static let questionCount = 11_104
    static let revision = 6

    static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains(launchArgument)
    }

    static func envelope(count: Int = questionCount,
                         revision: Int = revision) -> QuizBankEnvelope {
        let options = [
            QuizOption(key: "A", text: "种子选项甲"),
            QuizOption(key: "B", text: "种子选项乙"),
            QuizOption(key: "C", text: "种子选项丙"),
            QuizOption(key: "D", text: "种子选项丁"),
        ]
        let questions: [QuizQuestion] = (0..<count).map { index in
            let isTiyu = index % 3 == 2
            return QuizQuestion(
                id: String(format: "uitest-bundled-%05d", index + 1),
                subject: isTiyu ? .tiyu : .beisong,
                partId: isTiyu ? nil : "edu",
                chapterId: isTiyu ? "篮球运动" : "ch-edu-1",
                chapterTitle: isTiyu ? "篮球运动" : "第1章 教育与教育学",
                subchapterId: isTiyu ? "移动与传接球技术" : nil,
                subchapterTitle: isTiyu ? "移动与传接球技术" : nil,
                order: index + 1,
                source: "内置种子题（自写）",
                type: .single,
                stem: "内置题库种子题 \(index + 1)：下列哪一项正确？",
                options: options,
                answer: ["A"],
                explanation: "种子题解析：正确答案是 A。",
                qualityFlags: ["uitest-seed"])
        }
        // sourceKind / sourceLabel 按真实注入文件口径给 private，
        // 选择器采用内置时会统一改写为 bundled / 正式题库。
        return QuizBankEnvelope(
            schemaVersion: 1,
            revision: revision,
            sourceKind: "private",
            sourceLabel: "私有题库",
            savedAt: Date(timeIntervalSince1970: 0),
            questions: questions)
    }
}
