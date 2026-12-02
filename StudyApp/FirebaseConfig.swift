import Foundation

/// Firebase 项目配置（mmapr26-site）。
/// apiKey 是 Firebase 的客户端标识（与网页编辑器里公开的那枚一致，所有 Firebase 客户端应用都内嵌它；
/// 真正的安全由 Firestore 安全规则 + Auth 令牌保证，apiKey 本身不是密码）。
/// 该值由脚本从 tools/sources/beisong/beisong-cards-v18-5-final.html 提取写入，勿手填、勿提交到聊天记录。
enum FirebaseConfig {
    static let apiKey = "AIzaSyCgv3UHIN-XeWx19i-ut1WMFlFt0ZbYeNY"
    static let projectId = "mmapr26-site"
    static let authDomain = "mmapr26-site.firebaseapp.com"
    static let storageBucket = "mmapr26-site.firebasestorage.app"
    static let messagingSenderId = "1083463301627"
    static let appId = "1:1083463301627:web:b995108a2eccb1efef735e"

    /// Identity Toolkit（Auth REST）根地址。
    static let identityToolkitBase = "https://identitytoolkit.googleapis.com/v1"
    /// Secure Token（刷新令牌）根地址。
    static let secureTokenBase = "https://securetoken.googleapis.com/v1"
    /// Firestore REST 根地址（database 固定为 (default)）。
    static var firestoreBase: String {
        "https://firestore.googleapis.com/v1/projects/\(projectId)/databases/(default)/documents"
    }
}
