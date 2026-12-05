import Foundation

// MARK: - Firestore REST 客户端（不引入 Firebase SDK）
//
// 端点：https://firestore.googleapis.com/v1/projects/mmapr26-site/databases/(default)/documents
//   读：GET /{collection}/{docId}（公开读，不用令牌）
//   写：PATCH /{collection}/{docId}（带 Authorization: Bearer <idToken>，body 为全量 fields；
//       与网页编辑器的 fdb.collection().doc().set() 等价：整文档覆盖式写入）
// 文档值格式：{stringValue, integerValue（字符串）, doubleValue, booleanValue,
//   nullValue, arrayValue{values}, mapValue{fields}, timestampValue}。

// MARK: - 值

enum FirestoreValue: Equatable {
    case string(String)
    case integer(Int64)
    case double(Double)
    case bool(Bool)
    case null
    case array([FirestoreValue])
    case map([String: FirestoreValue])
    case timestamp(String)

    /// 从 REST 返回的 {xxxValue: ...} 解码。
    init?(json: [String: Any]) {
        if let v = json["stringValue"] as? String { self = .string(v); return }
        if let v = json["integerValue"] as? String, let n = Int64(v) { self = .integer(n); return }
        if let v = json["integerValue"] as? Int { self = .integer(Int64(v)); return }
        if let v = json["doubleValue"] as? Double { self = .double(v); return }
        if let v = json["doubleValue"] as? Int { self = .double(Double(v)); return }
        if let v = json["booleanValue"] as? Bool { self = .bool(v); return }
        if json["nullValue"] != nil { self = .null; return }
        if let v = json["timestampValue"] as? String { self = .timestamp(v); return }
        if let arr = json["arrayValue"] as? [String: Any] {
            let values = (arr["values"] as? [[String: Any]] ?? []).compactMap { FirestoreValue(json: $0) }
            self = .array(values); return
        }
        if let m = json["mapValue"] as? [String: Any] {
            let fields = (m["fields"] as? [String: [String: Any]] ?? [:]).compactMapValues { FirestoreValue(json: $0) }
            self = .map(fields); return
        }
        return nil
    }

    /// 编码成 REST 格式。
    func toJSON() -> [String: Any] {
        switch self {
        case .string(let s): return ["stringValue": s]
        case .integer(let n): return ["integerValue": String(n)]
        case .double(let d): return ["doubleValue": d]
        case .bool(let b): return ["booleanValue": b]
        case .null: return ["nullValue": NSNull()]
        case .timestamp(let t): return ["timestampValue": t]
        case .array(let items): return ["arrayValue": ["values": items.map { $0.toJSON() }]]
        case .map(let fields): return ["mapValue": ["fields": fields.mapValues { $0.toJSON() }]]
        }
    }

    /// 从普通 Swift 值转换（String/Int/Double/Bool/[Any]/[String:Any]/NSNull）。
    static func fromAny(_ value: Any) -> FirestoreValue {
        switch value {
        case let s as String: return .string(s)
        case let n as Int: return .integer(Int64(n))
        case let n as Int64: return .integer(n)
        case let d as Double: return .double(d)
        case let b as Bool: return .bool(b)
        case is NSNull: return .null
        case let arr as [Any]: return .array(arr.map { FirestoreValue.fromAny($0) })
        case let dict as [String: Any]: return .map(dict.mapValues { FirestoreValue.fromAny($0) })
        default: return .string(String(describing: value))
        }
    }

    /// 转回普通 Swift 值（String/Int64/Double/Bool/[Any]/[String:Any]/NSNull）。
    func toAny() -> Any {
        switch self {
        case .string(let s): return s
        case .integer(let n): return n
        case .double(let d): return d
        case .bool(let b): return b
        case .null: return NSNull()
        case .timestamp(let t): return t
        case .array(let items): return items.map { $0.toAny() }
        case .map(let fields): return fields.mapValues { $0.toAny() }
        }
    }

    // MARK: 便捷取值

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }
    var intValue: Int? {
        if case .integer(let n) = self { return Int(n) }
        if case .double(let d) = self { return Int(d) }
        return nil
    }
    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }
    var arrayValue: [FirestoreValue]? {
        if case .array(let a) = self { return a }
        return nil
    }
    var mapValue: [String: FirestoreValue]? {
        if case .map(let m) = self { return m }
        return nil
    }
}

// MARK: - 文档

struct FirestoreDocument {
    /// 完整资源名，如 projects/mmapr26-site/databases/(default)/documents/beisong/edu-a。
    let name: String
    let fields: [String: FirestoreValue]

    var docId: String { name.components(separatedBy: "/").last ?? "" }

    /// 转普通字典（字段名 → Swift 值），便于业务层解析。
    func toDictionary() -> [String: Any] {
        fields.mapValues { $0.toAny() }
    }

    static func fromDictionary(_ dict: [String: Any], name: String) -> FirestoreDocument {
        FirestoreDocument(name: name, fields: dict.mapValues { FirestoreValue.fromAny($0) })
    }
}

// MARK: - 客户端

enum FirestoreError: Error {
    case network(Error)
    case notFound
    case permissionDenied
    case http(Int, String)
    case invalidResponse

    var userMessage: String {
        switch self {
        case .network: return "网络不通，请连上网再试"
        case .notFound: return "云端没有这份数据"
        case .permissionDenied: return "没有写入权限，请确认已用 mmmapr26@gmail.com 登录"
        case .http(_, let msg): return msg.isEmpty ? "云端同步失败，请稍后再试" : msg
        case .invalidResponse: return "云端数据格式不对，请稍后再试"
        }
    }
}

final class FirestoreClient {
    static let shared = FirestoreClient()

    private let base = FirebaseConfig.firestoreBase
    private let session = URLSession.shared

    private init() {}

    private func documentURL(collection: String, docId: String) -> URL {
        URL(string: "\(base)/\(collection)/\(docId)")!
    }

    // MARK: 读（公开集合可不用令牌；私有集合传 idToken）

    func getDocument(collection: String, docId: String, idToken: String? = nil) async throws -> FirestoreDocument {
        let url = documentURL(collection: collection, docId: docId)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if let idToken {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw FirestoreError.network(error)
        }
        guard let http = response as? HTTPURLResponse else { throw FirestoreError.invalidResponse }
        switch http.statusCode {
        case 200..<300: break
        case 404: throw FirestoreError.notFound
        case 403: throw FirestoreError.permissionDenied
        default: throw FirestoreError.http(http.statusCode, "读取云端数据失败（HTTP \(http.statusCode)）")
        }
        return try parseDocument(data: data)
    }

    // MARK: 写（整文档覆盖式 set；需 idToken）

    /// 整文档覆盖写入（与网页编辑器的 .set() 等价）。fields 为全量字段。
    func setDocument(collection: String, docId: String, fields: [String: FirestoreValue], idToken: String) async throws {
        let url = documentURL(collection: collection, docId: docId)
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["fields": fields.mapValues { $0.toJSON() }]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw FirestoreError.network(error)
        }
        guard let http = response as? HTTPURLResponse else { throw FirestoreError.invalidResponse }
        switch http.statusCode {
        case 200..<300: return
        case 401, 403: throw FirestoreError.permissionDenied
        default:
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { $0["error"] as? [String: Any] }
                .flatMap { $0["message"] as? String } ?? ""
            throw FirestoreError.http(http.statusCode, msg.isEmpty ? "写入云端失败（HTTP \(http.statusCode)）" : msg)
        }
    }

    // MARK: 删（删整个文档；需 idToken）

    /// 删除整个文档（目录编辑删学科用）。文档不存在时按成功处理（幂等）。
    func deleteDocument(collection: String, docId: String, idToken: String) async throws {
        let url = documentURL(collection: collection, docId: docId)
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        let response: URLResponse
        do {
            (_, response) = try await session.data(for: request)
        } catch {
            throw FirestoreError.network(error)
        }
        guard let http = response as? HTTPURLResponse else { throw FirestoreError.invalidResponse }
        switch http.statusCode {
        case 200..<300, 404: return
        case 401, 403: throw FirestoreError.permissionDenied
        default: throw FirestoreError.http(http.statusCode, "删除云端文档失败（HTTP \(http.statusCode)）")
        }
    }

    // MARK: 解析

    private func parseDocument(data: Data) throws -> FirestoreDocument {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = obj["name"] as? String,
              let fieldsJSON = obj["fields"] as? [String: [String: Any]] else {
            throw FirestoreError.invalidResponse
        }
        let fields = fieldsJSON.compactMapValues { FirestoreValue(json: $0) }
        return FirestoreDocument(name: name, fields: fields)
    }
}
