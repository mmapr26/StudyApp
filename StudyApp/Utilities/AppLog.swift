import Foundation
import os

// MARK: - P1-6 统一日志（os.Logger + 进程内环形缓冲）
//
// subsystem 用 Bundle id；category 分 content / sync / webview / quiz / ui。
// 只记事件与耗时（解析字节数、revision、耗时毫秒、失败原因类别），
// 绝不记用户内容（卡片正文、搜索词、账号信息都不进日志）。
// 每次写 Logger 的同时把一条结构化文本同步写入内存环形缓冲（最近 500 条），
// 供「我的」页导出诊断日志；进程结束即清空，不落盘、不上传。

enum AppLogCategory: String {
    case content
    case sync
    case webview
    case quiz
    case ui
}

enum AppLog {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.workbuddy.studyapp"

    private static let loggers: [AppLogCategory: Logger] = [
        .content: Logger(subsystem: subsystem, category: "content"),
        .sync: Logger(subsystem: subsystem, category: "sync"),
        .webview: Logger(subsystem: subsystem, category: "webview"),
        .quiz: Logger(subsystem: subsystem, category: "quiz"),
        .ui: Logger(subsystem: subsystem, category: "ui"),
    ]

    /// 记一条事件（info 级）。message 只放事件名 + 数值，调用方不要拼用户内容。
    static func event(_ category: AppLogCategory, _ message: String) {
        loggers[category]?.info("\(message, privacy: .public)")
        AppLogBuffer.shared.append(category: category, level: "info", message: message)
    }

    /// 记一条失败（error 级）。reason 只放错误类别/简短描述，不放原始内容数据。
    static func error(_ category: AppLogCategory, _ message: String) {
        loggers[category]?.error("\(message, privacy: .public)")
        AppLogBuffer.shared.append(category: category, level: "error", message: message)
    }

    /// 导出文本（「我的」页诊断日志用）：带时间戳的纯文本，一行一条。
    static func exportText() -> String {
        let header = "StudyApp 诊断日志（仅事件与耗时，不含学习内容）\n"
            + "导出时间：\(ISO8601DateFormatter().string(from: Date()))\n"
            + "Bundle：\(subsystem)\n---\n"
        return header + AppLogBuffer.shared.snapshot().joined(separator: "\n")
    }
}

/// 内存环形缓冲：最多保留最近 500 条，线程安全（Logger 可能从后台队列调用）。
final class AppLogBuffer {
    static let shared = AppLogBuffer()
    private let capacity = 500
    private var lines: [String] = []
    private let lock = NSLock()
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    func append(category: AppLogCategory, level: String, message: String) {
        let line = "[\(formatter.string(from: Date()))] [\(category.rawValue)] [\(level)] \(message)"
        lock.lock()
        lines.append(line)
        if lines.count > capacity { lines.removeFirst(lines.count - capacity) }
        lock.unlock()
    }

    func snapshot() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }
}

/// UI 测试模式判定：任一启动参数以 `-uitest-` 开头即视为自动化测试。
/// 正式包不会带这类参数。用途：关掉与被测功能无关的联网/预热副作用
/// （云端 overlay 拉取、content.json 更新检查、3D WebView 预热），
/// 否则测试结果取决于真实云端内容与网络时序，且每条用例启动都白等。
enum UITestMode {
    static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-uitest-") }
    }
}
