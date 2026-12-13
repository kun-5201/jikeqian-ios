import SwiftUI

// MARK: - 工单

struct TicketView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @State private var tickets: [TicketRow] = []
    @State private var loading = false
    @State private var showSubmit = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showSubmit = true
                    } label: {
                        Label("提交新工单", systemImage: "plus.circle.fill")
                    }
                    Text("请认真填写信息，避免浪费客服人员时间。")
                        .font(.footnote).foregroundColor(.secondary)
                }
                Section("我的工单") {
                    if tickets.isEmpty && !loading {
                        EmptyHint(text: "暂无工单")
                    }
                    ForEach(tickets) { t in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t.title).bold()
                            if !t.detail.isEmpty {
                                Text(t.detail).font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("工单")
            .refreshable { await load() }
            .task { await load() }
            .noticeAlert(notice)
            .sheet(isPresented: $showSubmit) {
                SubmitTicketSheet { Task { await load() } }
                    .environmentObject(store)
            }
        }
    }

    func load() async {
        loading = true
        defer { loading = false }
        do {
            let html = try await API.shared.getHTML("/ticket.html")
            tickets = TicketView.parse(html)
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    static func parse(_ html: String) -> [TicketRow] {
        // SSR 列表：工单块里含工单号/标题/状态，形态随站内模板，宽松解析
        var result: [TicketRow] = []
        for m in HTML.allMatches("ticket[^\"']*[\"'][^>]*data-id=\"(\\d+)\"[^>]*>(.{0,800}?)</div>", in: html) {
            let text = HTML.stripTags(m[2]).replacingOccurrences(of: "\n", with: " · ")
            if text.count > 3 {
                result.append(TicketRow(id: m[1],
                                        title: String(text.prefix(50)),
                                        detail: text))
            }
        }
        if result.isEmpty {
            // 兜底：表格行
            for m in HTML.allMatches("<tr[^>]*>(.*?)</tr>", in: html) {
                let text = HTML.stripTags(m[1]).replacingOccurrences(of: "\n", with: " · ")
                if text.count > 10 && !text.contains("工单号") {
                    result.append(TicketRow(id: "\(result.count)",
                                            title: String(text.prefix(50)),
                                            detail: text))
                }
            }
        }
        return result
    }
}

struct SubmitTicketSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var title = ""
    @State private var content = ""
    @State private var udid = ""
    @State private var busy = false
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("工单标题", text: $title)
                    TextField("相关 UDID（选填）", text: $udid)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    VStack(alignment: .leading) {
                        Text("详细描述").font(.footnote).foregroundColor(.secondary)
                        TextEditor(text: $content).frame(minHeight: 120)
                    }
                }
                Button {
                    Task { await submit() }
                } label: {
                    if busy { ProgressView() } else { Text("提交工单").bold() }
                }
                .disabled(busy || title.isEmpty || content.isEmpty)
            }
            .navigationTitle("提交工单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .noticeAlert(notice)
        }
    }

    func submit() async {
        busy = true
        defer { busy = false }
        do {
            let env = try await API.shared.postForm("/ticket/submit", [
                ("udid_id", ""),
                ("udid", udid),
                ("title", title),
                ("content", content),
            ])
            if env.ok {
                let no = env.data["ticket_no"].stringValue
                notice.say(no.isEmpty ? "工单已提交" : "工单已提交，工单号 \(no)")
                onDone()
                dismiss()
            } else {
                notice.say(env.msg.isEmpty ? "提交失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

// MARK: - 我的 / 个人资料

struct ProfileView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @State private var showChangePwd = false
    @State private var confirmLogout = false
    @State private var confirmChangeToken = false
    @State private var editEmail = ""
    @State private var editMobile = ""
    @State private var editNickname = ""
    @State private var editBio = ""
    @State private var savingProfile = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 44))
                            .foregroundColor(.accentColor)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(store.profile.username.isEmpty
                                 ? "极客签用户" : store.profile.username)
                                .font(.headline)
                            Text("当前余额：\(Fmt.money(store.profile.balance))")
                                .font(.footnote).foregroundColor(.secondary)
                        }
                    }
                    LabeledContent("用户名", value: store.profile.username)
                    if !store.profile.registerTime.isEmpty {
                        LabeledContent("注册时间", value: store.profile.registerTime)
                    }
                }

                Section("个人资料") {
                    HStack {
                        Text("邮箱地址")
                        Spacer()
                        TextField("邮箱", text: $editEmail)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    HStack {
                        Text("手机号码")
                        Spacer()
                        TextField("手机号", text: $editMobile)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.phonePad)
                    }
                    HStack {
                        Text("昵称")
                        Spacer()
                        TextField("昵称", text: $editNickname)
                            .multilineTextAlignment(.trailing)
                    }
                    VStack(alignment: .leading) {
                        Text("个人简介").font(.footnote).foregroundColor(.secondary)
                        TextEditor(text: $editBio).frame(minHeight: 60)
                    }
                    Button {
                        Task { await saveProfile() }
                    } label: {
                        if savingProfile { ProgressView() } else { Text("保存修改").bold() }
                    }
                    .disabled(savingProfile)
                }

                Section("第三方 API 对接信息") {
                    Text(store.token.isEmpty ? "暂无 Token" : store.token)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                    HStack {
                        Button("复制 Token") {
                            copyToPasteboard(store.token)
                            notice.say("Token 已复制")
                        }
                        Spacer()
                        Button("更换 Token") { confirmChangeToken = true }
                    }
                }

                Section("消息通知设置") {
                    Toggle("邮箱通知", isOn: Binding(
                        get: { store.profile.emailNoticeOn },
                        set: { v in Task { await toggleNotice(email: true, on: v) } }))
                    Toggle("微信通知", isOn: Binding(
                        get: { store.profile.wxNoticeOn },
                        set: { v in Task { await toggleNotice(email: false, on: v) } }))
                }

                Section {
                    NavigationLink { WalletView() } label: {
                        Label("钱包管理", systemImage: "wallet.pass.fill")
                    }
                    NavigationLink { PoolView() } label: {
                        Label("独立账号池", systemImage: "person.crop.rectangle.stack.fill")
                    }
                    NavigationLink { KamiView() } label: {
                        Label("卡密管理", systemImage: "ticket.fill")
                    }
                    NavigationLink { ToolView() } label: {
                        Label("贴牌管理", systemImage: "paintbrush.fill")
                    }
                    NavigationLink { BatchImportView() } label: {
                        Label("证书批量导入", systemImage: "square.and.arrow.down.fill")
                    }
                    HStack {
                        Label("分站管理", systemImage: "building.2.fill")
                        Spacer()
                        Text("未上线").foregroundColor(.secondary).font(.footnote)
                    }
                }

                Section {
                    Button {
                        showChangePwd = true
                    } label: {
                        Label("修改密码", systemImage: "lock.fill")
                    }
                    Button(role: .destructive) {
                        confirmLogout = true
                    } label: {
                        Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .navigationTitle("我的")
            .refreshable {
                await store.checkSession()
                syncEditFields()
            }
            .task {
                await store.checkSession()
                syncEditFields()
            }
            .noticeAlert(notice)
            .sheet(isPresented: $showChangePwd) {
                ChangePasswordSheet().environmentObject(store)
            }
            .alert("确定要更换密钥吗？", isPresented: $confirmChangeToken) {
                Button("取消", role: .cancel) {}
                Button("确定更换") { Task { await changeToken() } }
            } message: {
                Text("更换后旧 Token 立即失效，已对接的接口需更新。")
            }
            .alert("退出登录？", isPresented: $confirmLogout) {
                Button("取消", role: .cancel) {}
                Button("退出", role: .destructive) {
                    Task { await store.logout() }
                }
            }
        }
    }

    func syncEditFields() {
        editEmail = store.profile.email
        editMobile = store.profile.mobile
        editNickname = store.profile.nickname
        editBio = store.profile.bio
    }

    func saveProfile() async {
        savingProfile = true
        defer { savingProfile = false }
        do {
            let env = try await API.shared.postForm("/user/profile.html", [
                ("row[email]", editEmail),
                ("row[mobile]", editMobile),
                ("row[nickname]", editNickname),
                ("row[bio]", editBio),
            ])
            if env.ok {
                await store.checkSession()
                syncEditFields()
                notice.say(env.msg.isEmpty ? "保存成功" : env.msg)
            } else {
                // 测试账号实测：服务端当前不支持编辑保存，如实提示
                notice.say(env.msg.isEmpty
                           ? "站内暂不支持编辑保存个人资料，修改未生效"
                           : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func changeToken() async {
        do {
            let env = try await API.shared.postForm("/user/tkchange", [])
            if env.ok {
                await store.checkSession()
                notice.say(env.msg.isEmpty ? "Token 已更换" : env.msg)
            } else {
                notice.say(env.msg.isEmpty ? "更换失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func toggleNotice(email: Bool, on: Bool) async {
        // 先更新 UI，失败回滚（与站内一致）
        if email { store.profile.emailNoticeOn = on }
        else { store.profile.wxNoticeOn = on }
        do {
            let path = email
                ? "/api/user/toggleNotificationnoticeemailstate"
                : "/api/user/toggleNotification"
            let env = try await API.shared.postJSON(path, ["noticestate": on ? 1 : 0])
            if !env.ok {
                if email { store.profile.emailNoticeOn = !on }
                else { store.profile.wxNoticeOn = !on }
                notice.say(env.msg.isEmpty ? "设置失败" : env.msg)
            }
        } catch {
            if email { store.profile.emailNoticeOn = !on }
            else { store.profile.wxNoticeOn = !on }
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

struct ChangePasswordSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var oldPwd = ""
    @State private var newPwd = ""
    @State private var renewPwd = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                SecureField("当前密码", text: $oldPwd)
                SecureField("新密码（至少6位）", text: $newPwd)
                SecureField("确认新密码", text: $renewPwd)
                Button {
                    Task { await submit() }
                } label: {
                    if busy { ProgressView() } else { Text("确认修改").bold() }
                }
                .disabled(busy)
            }
            .navigationTitle("修改密码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .noticeAlert(notice)
        }
    }

    func submit() async {
        if newPwd.count < 6 {
            notice.say("新密码至少 6 位"); return
        }
        if newPwd != renewPwd {
            notice.say("两次输入的新密码不一致"); return
        }
        busy = true
        defer { busy = false }
        do {
            // 站内读 meta[name=csrf-token]，页面未见该 meta，实际传空串
            var csrf = ""
            if let html = try? await API.shared.getHTML("/user/profile.html"),
               let m = HTML.firstMatch("name=\"csrf-token\"[^>]*content=\"([^\"]+)\"", in: html) {
                csrf = m
            }
            let env = try await API.shared.postForm("/changepwd", [
                ("oldpassword", oldPwd),
                ("newpassword", newPwd),
                ("renewpassword", renewPwd),
                ("__token__", csrf),
            ])
            if env.ok {
                notice.say(env.msg.isEmpty ? "密码已修改" : env.msg)
                dismiss()
            } else {
                notice.say(env.msg.isEmpty ? "修改失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}
