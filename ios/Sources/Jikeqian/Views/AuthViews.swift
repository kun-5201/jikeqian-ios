import SwiftUI

struct AuthView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @State private var isRegister = false

    // 登录
    @State private var account = ""
    @State private var password = ""
    // 注册
    @State private var username = ""
    @State private var regPassword = ""
    @State private var mobile = ""
    @State private var email = ""
    @State private var captcha = ""
    @State private var agreed = false
    @State private var countdown = 0
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 8) {
                        Image(systemName: "key.fill")
                            .font(.system(size: 44))
                            .foregroundColor(.accentColor)
                        Text("极客签").font(.largeTitle.bold())
                        Text("iOS 证书与签名平台").foregroundColor(.secondary)
                    }
                    .padding(.top, 40)

                    Picker("", selection: $isRegister) {
                        Text("登录").tag(false)
                        Text("注册").tag(true)
                    }
                    .pickerStyle(.segmented)

                    if isRegister {
                        registerForm
                    } else {
                        loginForm
                    }
                }
                .padding()
            }
            .noticeAlert(notice)
        }
    }

    private var loginForm: some View {
        VStack(spacing: 14) {
            TextField("用户名", text: $account)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding()
                .background(Color(.secondarySystemBackground))
                .cornerRadius(10)
            SecureField("密码", text: $password)
                .padding()
                .background(Color(.secondarySystemBackground))
                .cornerRadius(10)
            Button {
                if account.trimmingCharacters(in: .whitespaces).isEmpty {
                    notice.say("请输入用户名"); return
                }
                if password.isEmpty {
                    notice.say("请输入密码"); return
                }
                Task { await doLogin() }
            } label: {
                Group {
                    if busy { ProgressView().tint(.white) } else { Text("登录").bold() }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.accentColor)
                .foregroundColor(.white)
                .cornerRadius(10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy)

            Button("忘记密码？") {
                notice.say("站内暂未开放找回密码，请联系客服处理。")
            }
            .font(.footnote)
        }
    }

    private var registerForm: some View {
        VStack(spacing: 14) {
            field("用户名（3-30个字符）", text: $username)
            SecureField("密码（6-30个字符）", text: $regPassword)
                .padding()
                .background(Color(.secondarySystemBackground))
                .cornerRadius(10)
            field("手机号", text: $mobile, keyboard: .phonePad)
            field("邮箱", text: $email, keyboard: .emailAddress)
            HStack(spacing: 10) {
                field("邮箱验证码（4位数字）", text: $captcha, keyboard: .numberPad)
                Button(countdown > 0 ? "\(countdown)秒后重发" : "发送验证码") {
                    Task { await sendCode() }
                }
                .disabled(countdown > 0 || email.isEmpty)
                .font(.footnote)
            }
            Toggle(isOn: $agreed) {
                Text("我已经阅读并同意《用户协议》和《隐私授权》")
                    .font(.footnote)
            }
            Button {
                Task { await doRegister() }
            } label: {
                Group {
                    if busy { ProgressView().tint(.white) } else { Text("注册").bold() }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.accentColor)
                .foregroundColor(.white)
                .cornerRadius(10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy)
        }
    }

    private func field(_ title: String, text: Binding<String>,
                       keyboard: UIKeyboardType = .default) -> some View {
        TextField(title, text: text)
            .keyboardType(keyboard)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding()
            .background(Color(.secondarySystemBackground))
            .cornerRadius(10)
    }

    private func doLogin() async {
        busy = true
        defer { busy = false }
        do {
            try await store.login(account: account.trimmingCharacters(in: .whitespaces),
                                  password: password)
        } catch {
            notice.say(error.localizedDescription)
        }
    }

    private func sendCode() async {
        do {
            try await store.sendEmailCode(email: email.trimmingCharacters(in: .whitespaces))
            notice.say("验证码已发送到邮箱，请查收（没看到翻一下垃圾邮件）。")
            countdown = 60
            Task {
                while countdown > 0 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    countdown -= 1
                }
            }
        } catch {
            notice.say(error.localizedDescription)
        }
    }

    private func doRegister() async {
        if username.range(of: "^\\w{3,30}$", options: .regularExpression) == nil {
            notice.say("用户名必须 3-30 个字符（字母、数字、下划线）"); return
        }
        if regPassword.count < 6 || regPassword.count > 30 || regPassword.contains(" ") {
            notice.say("密码必须 6-30 个字符且不能有空格"); return
        }
        if mobile.count != 11 {
            notice.say("请输入正确的手机号"); return
        }
        if !email.contains("@") {
            notice.say("请输入正确的邮箱"); return
        }
        if captcha.count != 4 {
            notice.say("请输入 4 位邮箱验证码"); return
        }
        busy = true
        defer { busy = false }
        do {
            try await store.register(username: username, password: regPassword,
                                     mobile: mobile, email: email, captcha: captcha)
        } catch {
            notice.say(error.localizedDescription)
        }
    }
}
