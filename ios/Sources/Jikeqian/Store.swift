import Foundation
import SwiftUI

@MainActor
final class Store: ObservableObject {
    @Published var loggedIn: Bool? = nil   // nil 检查中
    @Published var profile = Profile()
    @Published var userId: String = ""

    var token: String {
        get { profile.token.isEmpty ? (Keychain.load(key: "apiToken") ?? "") : profile.token }
        set {
            profile.token = newValue
            if newValue.isEmpty { Keychain.delete(key: "apiToken") }
            else { Keychain.save(newValue, key: "apiToken") }
        }
    }

    func checkSession() async {
        do {
            let p = try await fetchProfile()
            profile = p
            if !p.token.isEmpty { Keychain.save(p.token, key: "apiToken") }
            loggedIn = true
        } catch {
            loggedIn = false
        }
    }

    /// 解析个人资料页（展示形态：用户名/邮箱/手机号/余额/Token/通知开关）
    func fetchProfile() async throws -> Profile {
        let html = try await API.shared.getHTML("/user/profile.html")
        var p = Profile()
        if let t = HTML.firstMatch("id=\"user-token\"[^>]*>([^<]+)<", in: html) {
            p.token = t.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let text = HTML.stripTags(html)
        // 文案形态：用户名 X / 邮箱地址 X / 手机号码 X / 当前余额：¥X
        p.username = HTML.firstMatch("用户名\\s+([^\\s]+)", in: text) ?? ""
        p.email = HTML.firstMatch("邮箱地址\\s+([^\\s]+)", in: text) ?? ""
        p.mobile = HTML.firstMatch("手机号码\\s+([^\\s]+)", in: text) ?? ""
        p.nickname = HTML.firstMatch("昵称\\s+([^\\s]+)", in: text) ?? ""
        p.bio = HTML.firstMatch("个人简介\\s+(.+)", in: text) ?? ""
        p.registerTime = HTML.firstMatch("注册时间\\s+([0-9\\-: ]+)", in: text) ?? ""
        // 编辑表单形态（部分账号模板）：row[...] 输入框当前值
        func rowValue(_ key: String) -> String {
            let esc = NSRegularExpression.escapedPattern(for: key)
            return HTML.decodeEntities(
                HTML.firstMatch("name=\"\(esc)\"[^>]*value=\"([^\"]*)\"", in: html) ?? "")
        }
        let nick = rowValue("row[nickname]")
        if !nick.isEmpty { p.nickname = nick }
        let bio = rowValue("row[bio]")
        if !bio.isEmpty { p.bio = bio }
        let em = rowValue("row[email]")
        if !em.isEmpty { p.email = em }
        let mo = rowValue("row[mobile]")
        if !mo.isEmpty { p.mobile = mo }
        if let b = HTML.firstMatch("当前余额：?\\s*¥?([0-9.]+)", in: text) {
            p.balance = Double(b) ?? 0
        }
        // 通知开关初始态：标签后跟 已开启/已关闭
        if let s = HTML.firstMatch("邮箱通知\\s+(已开启|已关闭)", in: text) {
            p.emailNoticeOn = (s == "已开启")
        }
        if let s = HTML.firstMatch("微信通知\\s+(已开启|已关闭)", in: text) {
            p.wxNoticeOn = (s == "已开启")
        }
        return p
    }

    func login(account: String, password: String) async throws {
        let page = try await API.shared.getHTMLAllowGuest("/login.html")
        let token = HTML.formToken(in: page)
        let env = try await API.shared.postForm("/login.html", [
            ("account", account),
            ("password", password),
            ("keeplogin", "1"),
            ("url", ""),
            ("__token__", token),
        ])
        if env.ok {
            await checkSession()
            if loggedIn != true { throw APIError.message("登录成功但会话未生效，请重试") }
            return
        }
        // 非 JSON 时可能已整页跳转登录成功，用会话检查兜底
        if env.msg.isEmpty {
            await checkSession()
            if loggedIn == true { return }
            throw APIError.message("登录失败，请检查用户名和密码")
        }
        throw APIError.message(env.msg)
    }

    func sendEmailCode(email: String) async throws {
        let env = try await API.shared.postForm("/api/ems/send.html", [
            ("email", email), ("event", "register"),
        ])
        if !env.ok { throw APIError.message(env.msg.isEmpty ? "验证码发送失败" : env.msg) }
    }

    func register(username: String, password: String, mobile: String,
                  email: String, captcha: String) async throws {
        let page = try await API.shared.getHTMLAllowGuest("/register.html")
        let token = HTML.formToken(in: page)
        let env = try await API.shared.postForm("/register.html", [
            ("username", username),
            ("password", password),
            ("mobile", mobile),
            ("email", email),
            ("captcha", captcha),
            ("invite_user_id", "0"),
            ("url", ""),
            ("__token__", token),
        ])
        if env.ok {
            await checkSession()
            if loggedIn != true {
                // 注册成功未自动登录则用刚注册的账号登录
                try await login(account: username, password: password)
            }
            return
        }
        throw APIError.message(env.msg.isEmpty ? "注册失败" : env.msg)
    }

    func logout() async {
        _ = try? await API.shared.raw("/user/logout.html")
        API.shared.clearCookies()
        Keychain.delete(key: "apiToken")
        profile = Profile()
        userId = ""
        loggedIn = false
    }

    func handleAuthError(_ error: Error) {
        if let e = error as? APIError, case .needLogin = e {
            loggedIn = false
        }
    }
}
