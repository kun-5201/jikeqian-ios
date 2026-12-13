import Foundation
import Security

// MARK: - JSON 值（宽松解析站内各种响应形状）

enum JSONValue {
    case dict([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    init(_ any: Any) {
        switch any {
        case let d as [String: Any]:
            self = .dict(d.mapValues { JSONValue($0) })
        case let a as [Any]:
            self = .array(a.map { JSONValue($0) })
        case let s as String:
            self = .string(s)
        case let n as NSNumber:
            // JSONSerialization 把 bool 也给 NSNumber，用 objCType 区分
            if String(cString: n.objCType) == "c" {
                self = .bool(n.boolValue)
            } else {
                self = .number(n.doubleValue)
            }
        default:
            self = .null
        }
    }

    var dict: [String: JSONValue] {
        if case .dict(let d) = self { return d }
        return [:]
    }
    var array: [JSONValue] {
        if case .array(let a) = self { return a }
        return []
    }
    subscript(key: String) -> JSONValue {
        dict[key] ?? .null
    }
    var stringValue: String {
        switch self {
        case .string(let s): return s
        case .number(let n):
            if n == n.rounded() && abs(n) < 1e15 { return String(Int64(n)) }
            return String(n)
        case .bool(let b): return b ? "1" : "0"
        default: return ""
        }
    }
    var intValue: Int {
        switch self {
        case .number(let n): return Int(n)
        case .string(let s): return Int(Double(s) ?? 0)
        case .bool(let b): return b ? 1 : 0
        default: return 0
        }
    }
    var doubleValue: Double {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s) ?? 0
        default: return 0
        }
    }
    var isNull: Bool {
        if case .null = self { return true }
        return false
    }
}

struct Envelope {
    var code: Int
    var msg: String
    var data: JSONValue
    var root: JSONValue
    var rawText: String
    var ok: Bool { code == 1 }
}

enum APIError: LocalizedError {
    case message(String)
    case needLogin
    case badResponse(String)

    var errorDescription: String? {
        switch self {
        case .message(let m): return m
        case .needLogin: return "登录已失效，请重新登录"
        case .badResponse(let m): return m
        }
    }
}

// MARK: - Keychain（存用户 API Token）

enum Keychain {
    static func save(_ value: String, key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: "com.kun5201.jikeqian",
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: "com.kun5201.jikeqian",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: "com.kun5201.jikeqian",
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - 网络层
// 站点约定（SPEC §1/§9）：GET 页面不带 X-Requested-With（带了模板不同、无 __token__），
// POST 带 X-Requested-With: XMLHttpRequest；Cookie 会话持久化；响应信封 {code,msg,data}。

final class API {
    static let shared = API()
    let base = "https://dev.diannaozy.top"
    let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 600
        session = URLSession(configuration: config)
    }

    private func makeRequest(_ path: String, method: String) -> URLRequest {
        let url: URL
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            url = URL(string: path)!
        } else {
            url = URL(string: base + (path.hasPrefix("/") ? path : "/" + path))!
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                     forHTTPHeaderField: "User-Agent")
        if method != "GET" {
            req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        }
        return req
    }

    func raw(_ path: String, method: String = "GET",
             body: Data? = nil, contentType: String? = nil) async throws -> (Data, HTTPURLResponse) {
        var req = makeRequest(path, method: method)
        if let body = body {
            req.httpBody = body
            if let ct = contentType {
                req.setValue(ct, forHTTPHeaderField: "Content-Type")
            }
        }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw APIError.badResponse("服务器无响应")
        }
        return (data, http)
    }

    /// GET 页面 HTML（不带 X-Requested-With）
    func getHTML(_ path: String) async throws -> String {
        let (data, _) = try await raw(path)
        let html = String(data: data, encoding: .utf8) ?? ""
        if html.contains("请登录后再操作") {
            throw APIError.needLogin
        }
        return html
    }

    /// GET 不抛登录异常的版本（登录/注册页、工作台未登录模板）
    func getHTMLAllowGuest(_ path: String) async throws -> String {
        let (data, _) = try await raw(path)
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func parseEnvelope(_ data: Data) -> Envelope {
        let text = String(data: data, encoding: .utf8) ?? ""
        if let obj = try? JSONSerialization.jsonObject(with: data) {
            let root = JSONValue(obj)
            return Envelope(code: root["code"].intValue,
                            msg: root["msg"].stringValue,
                            data: root["data"],
                            root: root,
                            rawText: text)
        }
        // 非 JSON：可能是整页 HTML（登录失效提示页等）
        if text.contains("请登录后再操作") {
            return Envelope(code: -401, msg: "登录已失效，请重新登录",
                            data: .null, root: .null, rawText: text)
        }
        return Envelope(code: 0, msg: "", data: .null, root: .null, rawText: text)
    }

    static func formEncode(_ params: [(String, String)]) -> Data {
        let s = params.map { k, v in
            "\(k.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? k)=\(v.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? v)"
        }.joined(separator: "&")
        return Data(s.utf8)
    }

    @discardableResult
    func postForm(_ path: String, _ params: [(String, String)]) async throws -> Envelope {
        let (data, _) = try await raw(path, method: "POST",
                                      body: API.formEncode(params),
                                      contentType: "application/x-www-form-urlencoded")
        let env = parseEnvelope(data)
        if env.code == -401 { throw APIError.needLogin }
        return env
    }

    @discardableResult
    func postJSON(_ path: String, _ object: [String: Any]) async throws -> Envelope {
        let body = try JSONSerialization.data(withJSONObject: object)
        let (data, _) = try await raw(path, method: "POST", body: body,
                                      contentType: "application/json")
        let env = parseEnvelope(data)
        if env.code == -401 { throw APIError.needLogin }
        return env
    }

    @discardableResult
    func getJSON(_ path: String) async throws -> Envelope {
        // 列表类 GET 接口：站内 $.get 带 X-Requested-With，这里手动补
        var req = makeRequest(path, method: "GET")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        let (data, _) = try await session.data(for: req)
        let env = parseEnvelope(data)
        if env.code == -401 { throw APIError.needLogin }
        return env
    }

    /// multipart 上传单文件，字段名默认 file
    func upload(_ path: String, fileData: Data, filename: String,
                field: String = "file") async throws -> Envelope {
        let boundary = "----JikeqianBoundary\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(field)\"; filename=\"\(filename)\"\r\n".utf8))
        body.append(Data("Content-Type: application/octet-stream\r\n\r\n".utf8))
        body.append(fileData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let (data, _) = try await raw(path, method: "POST", body: body,
                                      contentType: "multipart/form-data; boundary=\(boundary)")
        let env = parseEnvelope(data)
        if env.code == -401 { throw APIError.needLogin }
        return env
    }

    /// 下载文件流（证书包等）
    func download(_ path: String) async throws -> Data {
        var req = makeRequest(path, method: "GET")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw APIError.message("下载失败（HTTP \(http.statusCode)）")
        }
        if let text = String(data: data, encoding: .utf8), text.contains("请登录后再操作") {
            throw APIError.needLogin
        }
        return data
    }

    func clearCookies() {
        if let cookies = HTTPCookieStorage.shared.cookies {
            for c in cookies where c.domain.contains("diannaozy") {
                HTTPCookieStorage.shared.deleteCookie(c)
            }
        }
    }
}

// MARK: - HTML 工具

enum HTML {
    static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    static func allMatches(_ pattern: String, in text: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { m in
            (0..<m.numberOfRanges).map { i in
                if let r = Range(m.range(at: i), in: text) { return String(text[r]) }
                return ""
            }
        }
    }

    static func stripTags(_ html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: "(?is)<script.*?</script>", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?is)<style.*?</style>", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?is)<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?is)</(p|div|li|tr|h[1-6])>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        s = decodeEntities(s)
        let lines = s.components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: "[ \\t\\u{00a0}]+", with: " ", options: .regularExpression)
                      .trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    static func decodeEntities(_ s: String) -> String {
        var r = s
        let map: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"),
        ]
        for (k, v) in map { r = r.replacingOccurrences(of: k, with: v) }
        return r
    }

    /// 抠表单 __token__
    static func formToken(in html: String) -> String {
        if let t = firstMatch("name=\"__token__\"[^>]*value=\"([^\"]+)\"", in: html) { return t }
        if let t = firstMatch("value=\"([^\"]+)\"[^>]*name=\"__token__\"", in: html) { return t }
        return ""
    }

    /// 抠内嵌 JS 变量：name = 值 / name: 值
    static func jsVar(_ name: String, in html: String) -> String? {
        firstMatch("\\b\(name)\\s*[:=]\\s*'?\"?([^'\";,\\n}]+)", in: html)?
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - 通用格式化

enum Fmt {
    static func money(_ v: Double) -> String {
        String(format: "¥%.2f", v)
    }
    static func time(_ ts: Int) -> String {
        if ts <= 0 { return "-" }
        let d = Date(timeIntervalSince1970: TimeInterval(ts))
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f.string(from: d)
    }
    static func timeString(_ raw: String) -> String {
        if let ts = Int(raw), ts > 1000000000 { return time(ts) }
        return raw.isEmpty ? "-" : raw
    }
}
