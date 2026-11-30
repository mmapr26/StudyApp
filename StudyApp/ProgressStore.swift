import Foundation

// MARK: - 学习进度（本机勾选）
///
/// 原生版进度存在 App 沙盒 Documents/progress.json，删 App 才丢；
/// 和网页 localStorage 不是同一份（网页勾选不会自动同步过来，也不会被覆盖）。
/// 卡片 id：教基 bs-<章>-<序号>，体育用原题号（zg-1 / TK-0001 / PD-0001 / t1）。
/// 覆盖安装保留 Documents，进度跟着走；删除重装会清空。
@MainActor
final class ProgressStore: ObservableObject {
    static let beisongTotal = 628
    static let tiyuTotal = 1830

    @Published private(set) var checked: Set<String> = []
    @Published var selfTest = false

    private let fileManager = FileManager.default

    var fileURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("progress.json")
    }

    init() {
        load()
    }

    var beisongChecked: Int { checked.filter { $0.hasPrefix("bs-") }.count }
    var tiyuChecked: Int { checked.count - beisongChecked }

    func isChecked(_ id: String) -> Bool { checked.contains(id) }

    func toggle(_ id: String) {
        if checked.contains(id) {
            checked.remove(id)
        } else {
            checked.insert(id)
        }
        save()
    }

    func checkedCount(in ids: [String]) -> Int {
        ids.reduce(0) { $0 + (checked.contains($1) ? 1 : 0) }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let ids = try? JSONDecoder().decode([String].self, from: data) else { return }
        checked = Set(ids)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(checked.sorted()) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
