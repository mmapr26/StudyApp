import WebKit

/// 学习进度：从两个网页里实时读。
/// 首选读页面顶栏的「已勾 x / 总数」；读不到时兜底数 localStorage 勾选集合。
/// 教基键 beisong-v1（628 条）；体育键 tiyu-fuxi-v1（1830 张，旧键 tiyu-v1 也试一下）。
@MainActor
final class ProgressStore: ObservableObject {
    static let beisongTotal = 628
    static let tiyuTotal = 1830

    /// nil = 还没读到（页面没加载完）；读到后为已勾数量
    @Published var beisongChecked: Int?
    @Published var tiyuChecked: Int?

    func refreshAll(from store: WebViewStore) {
        readProgress(
            webView: store.beisongWebView,
            storageKeys: ["beisong-v1"],
            total: Self.beisongTotal
        ) { [weak self] n in self?.beisongChecked = n }
        readProgress(
            webView: store.tiyuWebView,
            storageKeys: ["tiyu-fuxi-v1", "tiyu-v1"],
            total: Self.tiyuTotal
        ) { [weak self] n in self?.tiyuChecked = n }
    }

    private func readProgress(
        webView: WKWebView,
        storageKeys: [String],
        total: Int,
        done: @escaping (Int?) -> Void
    ) {
        // 1) 顶栏文字：页面里本来就有「已勾 0 / 628 · 0%」
        let headerJS = """
        (function(){
          var t = document.body ? document.body.innerText : '';
          var m = t.match(/已勾\\s*(\\d+)\\s*\\/\\s*(\\d+)/);
          return m ? m[1] : '';
        })()
        """
        webView.evaluateJavaScript(headerJS) { result, _ in
            if let s = result as? String, let n = Int(s) {
                Task { @MainActor in done(n) }
                return
            }
            // 2) 兜底：localStorage 里勾选集合的长度（数组或对象两种格式都认）
            let keys = storageKeys.map { "'\($0)'" }.joined(separator: ",")
            let lsJS = """
            (function(){
              try {
                var keys = [\(keys)];
                for (var i = 0; i < keys.length; i++) {
                  var raw = localStorage.getItem(keys[i]);
                  if (!raw) continue;
                  var v = JSON.parse(raw);
                  if (Array.isArray(v)) return String(v.length);
                  if (v && typeof v === 'object') {
                    var c = 0;
                    for (var k in v) { if (v[k]) c++; }
                    return String(c);
                  }
                  if (typeof v === 'number') return String(v);
                }
                return '';
              } catch (e) { return ''; }
            })()
            """
            webView.evaluateJavaScript(lsJS) { result2, _ in
                Task { @MainActor in
                    if let s2 = result2 as? String, let n2 = Int(s2) {
                        done(n2)
                    } else {
                        done(nil)
                    }
                }
            }
        }
    }
}
