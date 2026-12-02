import Foundation
import Security

// MARK: - Firebase Auth（REST，不引入 Firebase SDK；App 零第三方依赖）
//
// 用 Identity Toolkit REST：
//   登录：POST /v1/accounts:signInWithPassword?key=API_KEY
//   刷新：POST /v1/token?key=API_KEY（grant_type=refresh_token）
// 密码只进一次网络请求体，绝不存盘、不进日志；
// refreshToken 存 iOS 钥匙串（kSecClassGenericPassword），idToken 只放内存、过期自动刷新。

@MainActor
final class FirebaseAuthStore: ObservableObject {
    static let shared = FirebaseAuthStore()

    /// 登录邮箱（mmmapr26@gmail.com）；UserDefaults 存，只为显示。
    @Published private(set) var email: String?
    /// 是否持有有效登录态（钥匙串里有 refreshToken 即视为已登录；idToken 按需刷新）。
    @Published private(set) var isSignedIn = false
    @Published var isBusy = false
    /// 最近一次登录/刷新失败的友好提示（给 UI 显示，不含敏感信息）。
    @Published var errorMessage: String?

    private var idToken: String?
    private var idTokenExpiresAt: Date?

    private let keychainService = "com.studyapp.firebase-auth"
    private let keychainAccount = "refresh-token"
    private let emailDefaultsKey = "firebase.auth.email"

    private init() {
        email = UserDefaults.standard.string(forKey: emailDefaultsKey)
        isSignedIn = loadRefreshToken() != nil
    }

    // MARK: 登录 / 登出

    /// 邮箱 + 密码登录。成功后 refreshToken 进钥匙串，idToken 放内存。
    func signIn(email: String, password: String) async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, !password.isEmpty else {
            errorMessage = "请输入邮箱和密码"
            return
        }
        do {
            let url = URL(string: "\(FirebaseConfig.identityToolkitBase)/accounts:signInWithPassword?key=\(FirebaseConfig.apiKey)")!
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = [
                "email": trimmedEmail,
                "password": password,
                "returnSecureToken": true,
            ]
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AuthError.network }
            guard (200..<300).contains(http.statusCode) else {
                throw AuthError.fromIdentityToolkit(data: data, status: http.statusCode)
            }
            let decoded = try JSONDecoder().decode(SignInResponse.self, from: data)
            saveRefreshToken(decoded.refreshToken)
            idToken = decoded.idToken
            idTokenExpiresAt = Date().addingTimeInterval(TimeInterval(decoded.expiresInSeconds))
            self.email = decoded.email
            UserDefaults.standard.set(decoded.email, forKey: emailDefaultsKey)
            isSignedIn = true
        } catch let error as AuthError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = "登录失败，请检查网络后重试"
        }
    }

    /// 登出：清钥匙串 + 内存令牌 + 登录态。
    func signOut() {
        deleteRefreshToken()
        idToken = nil
        idTokenExpiresAt = nil
        email = nil
        UserDefaults.standard.removeObject(forKey: emailDefaultsKey)
        isSignedIn = false
        errorMessage = nil
    }

    // MARK: 取有效 idToken（写 Firestore 时用；过期自动刷新）

    /// 返回可用的 idToken；快过期或已过期时用 refreshToken 自动换新的。
    /// 未登录时抛 .notSignedIn；刷新失败时抛错并保持登录态（可能是断网，refreshToken 还在）。
    func validIdToken() async throws -> String {
        if let token = idToken, let exp = idTokenExpiresAt, exp.timeIntervalSinceNow > 60 {
            return token
        }
        guard let refreshToken = loadRefreshToken() else { throw AuthError.notSignedIn }
        let url = URL(string: "\(FirebaseConfig.secureTokenBase)/token?key=\(FirebaseConfig.apiKey)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AuthError.refreshFailed
        }
        let decoded = try JSONDecoder().decode(RefreshResponse.self, from: data)
        saveRefreshToken(decoded.refreshToken)
        idToken = decoded.idToken
        idTokenExpiresAt = Date().addingTimeInterval(TimeInterval(decoded.expiresInSeconds))
        isSignedIn = true
        return decoded.idToken
    }

    // MARK: Keychain（只存 refreshToken）

    private func saveRefreshToken(_ token: String) {
        guard let data = token.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attrs as CFDictionary, nil)
    }

    private func loadRefreshToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func deleteRefreshToken() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - 响应模型

private struct SignInResponse: Decodable {
    let idToken: String
    let refreshToken: String
    let expiresIn: String
    let email: String

    var expiresInSeconds: Int { Int(expiresIn) ?? 3600 }
}

private struct RefreshResponse: Decodable {
    let idToken: String
    let refreshToken: String
    let expiresIn: String

    private enum CodingKeys: String, CodingKey {
        case idToken = "id_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }

    var expiresInSeconds: Int { Int(expiresIn) ?? 3600 }
}

// MARK: - 错误

enum AuthError: Error {
    case network
    case notSignedIn
    case refreshFailed
    case invalidCredentials
    case tooManyAttempts
    case unknown(String)

    /// Identity Toolkit 返回的错误体 {error: {code, message}} 转友好文案。
    static func fromIdentityToolkit(data: Data, status: Int) -> AuthError {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = obj["error"] as? [String: Any],
           let message = err["message"] as? String {
            if message.contains("INVALID_LOGIN_CREDENTIALS") || message.contains("INVALID_PASSWORD") || message.contains("EMAIL_NOT_FOUND") {
                return .invalidCredentials
            }
            if message.contains("TOO_MANY_ATTEMPTS_TRY_LATER") {
                return .tooManyAttempts
            }
            return .unknown(message)
        }
        return .unknown("HTTP \(status)")
    }

    var userMessage: String {
        switch self {
        case .network: return "网络不通，请连上网再试"
        case .notSignedIn: return "请先登录"
        case .refreshFailed: return "登录已过期，请重新登录"
        case .invalidCredentials: return "邮箱或密码不对，请核对后重试"
        case .tooManyAttempts: return "尝试次数太多，请稍后再试"
        case .unknown: return "登录失败，请稍后再试"
        }
    }
}
