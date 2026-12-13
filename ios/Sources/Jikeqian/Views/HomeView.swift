import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @State private var dash = Dashboard()
    @State private var loading = false
    @State private var showRecharge = false
    @State private var showBuyDevice = false
    @State private var showInvite = false
    @State private var showWxBind = false
    @State private var payURL: String? = nil

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        StatCard(title: "当前余额", value: Fmt.money(dash.money))
                        StatCard(title: "剩余设备数", value: "\(dash.deviceCount)")
                        StatCard(title: "积分", value: "\(dash.points)")
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    HStack(spacing: 12) {
                        Button("充值余额") { showRecharge = true }
                            .buttonStyle(.borderedProminent)
                        Button("购买设备数") { showBuyDevice = true }
                            .buttonStyle(.bordered)
                        Button("邀请积分") { showInvite = true }
                            .buttonStyle(.bordered)
                    }
                } header: {
                    Text(store.profile.username.isEmpty ? "工作台" : "你好，\(store.profile.username)")
                }

                if !dash.announcement.isEmpty {
                    Section("平台公告") {
                        Text(dash.announcement).font(.footnote)
                    }
                }

                Section("常用功能") {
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
                    Button { showWxBind = true } label: {
                        Label("微信服务号绑定", systemImage: "qrcode")
                            .foregroundColor(.primary)
                    }
                    HStack {
                        Label("分站管理", systemImage: "building.2.fill")
                        Spacer()
                        Text("未上线").foregroundColor(.secondary).font(.footnote)
                    }
                }

                if !dash.prices.isEmpty {
                    Section {
                        ForEach(dash.prices) { row in
                            HStack {
                                Text(row.name).font(.subheadline)
                                Spacer()
                                Text("iPad \(row.ipad) · 预约 \(row.reserve) · 秒出 \(row.instant)")
                                    .font(.footnote).foregroundColor(.secondary)
                            }
                        }
                    } header: {
                        Text("证书价格")
                    } footer: {
                        Text("价格随市场波动，以添加设备时的账号实际价格为准。")
                    }
                }
            }
            .navigationTitle("极客签")
            .refreshable { await load() }
            .task { await load() }
            .noticeAlert(notice)
            .sheet(isPresented: $showRecharge) {
                RechargeSheet { url in payURL = url }
                    .environmentObject(store)
            }
            .sheet(isPresented: $showBuyDevice) {
                BuyDeviceSheet { url in payURL = url }
                    .environmentObject(store)
            }
            .sheet(isPresented: $showInvite) {
                InviteSheet(points: dash.points)
                    .environmentObject(store)
            }
            .sheet(isPresented: $showWxBind) {
                WxBindSheet()
            }
            .sheet(item: Binding(get: { payURL.map { PayItem(url: $0) } },
                                 set: { payURL = $0?.url })) { item in
                WebSheet(title: "支付", urlString: item.url)
                    .onDisappear { Task { await load() } }
            }
        }
    }

    struct PayItem: Identifiable {
        var id: String { url }
        var url: String
    }

    func load() async {
        if loading { return }
        loading = true
        defer { loading = false }
        do {
            let html = try await API.shared.getHTML("/")
            var d = Dashboard()
            d.userId = HTML.jsVar("userid", in: html) ?? ""
            d.money = Double(HTML.jsVar("usermoney", in: html) ?? "") ?? store.profile.balance
            d.deviceCount = Int(HTML.jsVar("userscore", in: html) ?? "") ?? 0
            d.points = Int(HTML.jsVar("jf", in: html) ?? "") ?? 0
            if !d.userId.isEmpty && d.userId != "0" { store.userId = d.userId }
            // 公告：重要公告区块
            if let ann = HTML.firstMatch("重要公告(.{0,600}?)24小时内不再弹出", in: HTML.stripTags(html)) {
                d.announcement = ann.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            d.prices = HomeView.parsePrices(html)
            dash = d
        } catch {
            store.handleAuthError(error)
        }
    }

    static func parsePrices(_ html: String) -> [PriceRow] {
        let text = HTML.stripTags(html).replacingOccurrences(of: "\n", with: " ")
        let names = ["摆烂版（无售后）", "高摆版（售后5天）", "躺平版（无售后）",
                     "标准版（售后40天）", "加强版（售后180天）", "稳定版（售后330天）"]
        var rows: [PriceRow] = []
        for name in names {
            guard let r = text.range(of: name) else { continue }
            let tail = String(text[r.upperBound...].prefix(60))
            let parts = tail.split(separator: " ").map(String.init)
            // 形态：iPad价 预约价 秒出价（可能只有两个）
            let vals = parts.filter { $0.contains("元") || $0 == "无货" || $0 == "无" }
            if vals.count >= 3 {
                rows.append(PriceRow(name: name, ipad: vals[0], reserve: vals[1], instant: vals[2]))
            } else if vals.count == 2 {
                rows.append(PriceRow(name: name, ipad: vals[0], reserve: vals[1], instant: "-"))
            }
        }
        return rows
    }
}

// MARK: - 充值

struct RechargeSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var amount = ""
    @State private var busy = false
    var onPay: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("快捷金额") {
                    HStack {
                        ForEach([10, 100, 500, 1000], id: \.self) { v in
                            Button("\(v)元") { amount = "\(v)" }
                                .buttonStyle(.bordered)
                        }
                    }
                }
                Section("自定义金额") {
                    TextField("请输入金额", text: $amount)
                        .keyboardType(.decimalPad)
                }
                Button {
                    Task { await submit() }
                } label: {
                    if busy { ProgressView() } else { Text("立即充值").bold() }
                }
                .disabled(busy)
            }
            .navigationTitle("充值余额")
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
        guard let fee = Double(amount), fee > 0 else {
            notice.say("请输入有效金额"); return
        }
        busy = true
        defer { busy = false }
        do {
            let env = try await API.shared.postForm("/index/index/index",
                                                    [("fee", amount)])
            if env.ok {
                let id = env.data["id"].stringValue
                dismiss()
                onPay("\(API.shared.base)/epay/index.php?id=\(id)&action=pay")
            } else {
                notice.say(env.msg.isEmpty ? "下单失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

// MARK: - 购买设备数

struct BuyDeviceSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var num = ""
    @State private var useBalance = false
    @State private var busy = false
    var onPay: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("设备数仅用于标准版，余额可抵扣任何证书。")
                        .font(.footnote).foregroundColor(.secondary)
                    HStack {
                        ForEach([1, 2, 10, 30, 60, 100], id: \.self) { v in
                            Button("×\(v)") { num = "\(v)" }
                                .buttonStyle(.bordered)
                        }
                    }
                    TextField("自定义数量", text: $num)
                        .keyboardType(.numberPad)
                    Picker("支付方式", selection: $useBalance) {
                        Text("在线支付").tag(false)
                        Text("余额兑换").tag(true)
                    }
                }
                Button {
                    Task { await submit() }
                } label: {
                    if busy { ProgressView() } else { Text("确认购买").bold() }
                }
                .disabled(busy)
            }
            .navigationTitle("购买设备数")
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
        guard let n = Int(num), n > 0 else {
            notice.say("请输入正确的数量！"); return
        }
        busy = true
        defer { busy = false }
        do {
            if useBalance {
                let env = try await API.shared.postForm("/", [("feetonum", "\(n)")])
                if env.ok {
                    notice.say(env.msg.isEmpty ? "兑换成功" : env.msg)
                    dismiss()
                } else {
                    notice.say(env.msg.isEmpty ? "余额不足！" : env.msg)
                }
            } else {
                let env = try await API.shared.postForm("/", [("num", "\(n)")])
                if env.ok {
                    let id = env.data["id"].stringValue
                    dismiss()
                    onPay("\(API.shared.base)/epay/index.php?id=\(id)&action=pay")
                } else {
                    notice.say(env.msg.isEmpty ? "下单失败" : env.msg)
                }
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

// MARK: - 邀请积分

struct InviteSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var link = ""
    @State private var invited = 0
    @State private var redeem = ""
    var points: Int

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("好友充值 1 设备数得 1 积分；10 积分 = 1 设备数。")
                        .font(.footnote).foregroundColor(.secondary)
                    LabeledContent("我的积分", value: "\(points)")
                    LabeledContent("已邀请人数", value: "\(invited)")
                    if !link.isEmpty {
                        Text(link).font(.footnote).textSelection(.enabled)
                        Button("复制邀请链接") {
                            copyToPasteboard(link)
                            notice.say("已复制")
                        }
                    }
                } header: {
                    Text("邀请好友得积分")
                }
                Section("积分兑换设备数") {
                    TextField("兑换设备数", text: $redeem)
                        .keyboardType(.numberPad)
                    Button("兑换") { Task { await doRedeem() } }
                }
            }
            .navigationTitle("邀请积分")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task { await load() }
            .noticeAlert(notice)
        }
    }

    func load() async {
        do {
            let env = try await API.shared.postForm("/index/index/yq",
                                                    [("id", store.userId)])
            link = env.root["url"].stringValue
            invited = env.root["num"].intValue
        } catch {
            store.handleAuthError(error)
        }
    }

    func doRedeem() async {
        guard let n = Int(redeem), n > 0 else {
            notice.say("请输入兑换数量"); return
        }
        if n * 10 > points {
            notice.say("积分不足"); return
        }
        do {
            let env = try await API.shared.postForm("/index/index/yq", [
                ("dhs", "\(n)"), ("id", store.userId),
            ])
            notice.say(env.msg.isEmpty ? (env.ok ? "兑换成功" : "兑换失败") : env.msg)
            if env.ok { await load() }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

// MARK: - 微信服务号绑定

struct WxBindSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var qrURL: String = ""
    @State private var bound: Bool? = nil
    @State private var polling = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if bound == true {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 48)).foregroundColor(.green)
                    Text("已绑定微信服务号")
                    Button("解绑", role: .destructive) { Task { await unbind() } }
                } else {
                    Text("用微信扫码绑定服务号，接收掉签/到期通知")
                        .multilineTextAlignment(.center)
                    if !qrURL.isEmpty, let url = URL(string: qrURL) {
                        AsyncImage(url: url) { img in
                            img.resizable().scaledToFit()
                        } placeholder: {
                            ProgressView()
                        }
                        .frame(width: 220, height: 220)
                        Text("长按保存二维码，再到微信扫一扫选择相册图片")
                            .font(.footnote).foregroundColor(.secondary)
                    } else {
                        ProgressView()
                    }
                    Button("刷新二维码") { Task { await loadQR() } }
                }
            }
            .padding()
            .navigationTitle("微信服务号绑定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                await check()
                if bound != true { await loadQR(); await poll() }
            }
            .onDisappear { polling = false }
            .noticeAlert(notice)
        }
    }

    func check() async {
        if let env = try? await API.shared.getJSON("/api/wxpublic/checkBind?i=0") {
            bound = env.ok
        }
    }

    func loadQR() async {
        do {
            let env = try await API.shared.getJSON("/api/wxpublic/createTempQrcode?dada=0")
            let u = env.data["url"].stringValue
            if u.isEmpty {
                notice.say("无法获取二维码，请稍后重试")
            } else {
                qrURL = u.hasPrefix("http") ? u : API.shared.base + u
            }
        } catch {
            notice.say("无法获取二维码，请稍后重试")
        }
    }

    func poll() async {
        polling = true
        while polling && bound != true {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await check()
            if bound == true {
                notice.say("绑定成功")
            }
        }
    }

    func unbind() async {
        do {
            let env = try await API.shared.postForm("/api/wxpublic/unbind/i/0", [])
            if env.ok {
                bound = false
                await loadQR()
                await poll()
            } else {
                notice.say(env.msg.isEmpty ? "解绑失败" : env.msg)
            }
        } catch {
            notice.say(error.localizedDescription)
        }
    }
}
