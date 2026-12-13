import SwiftUI
import UniformTypeIdentifiers

// MARK: - 钱包 / 账变

struct WalletView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @State private var rows: [PaymentRow] = []
    @State private var page = 1
    @State private var lastPage = 1
    @State private var loading = false
    @State private var showRecharge = false
    @State private var payURL: String? = nil

    var body: some View {
        List {
            Section {
                StatCard(title: "当前余额", value: Fmt.money(store.profile.balance))
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                Button("充值余额") { showRecharge = true }
            }
            Section("账变记录") {
                if rows.isEmpty && !loading {
                    EmptyHint(text: "暂无账变记录")
                }
                ForEach(rows) { r in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(r.memo.isEmpty ? "账变" : r.memo).bold()
                            Spacer()
                            Text((r.money >= 0 ? "+" : "") + Fmt.money(r.money))
                                .foregroundColor(r.money >= 0 ? .green : .red)
                                .bold()
                        }
                        HStack {
                            Text(Fmt.timeString(r.createtime))
                            Spacer()
                            Text("余额 \(Fmt.money(r.after))")
                        }
                        .font(.caption).foregroundColor(.secondary)
                    }
                }
                if page < lastPage {
                    Button("加载更多") { Task { await load(reset: false) } }
                }
            }
        }
        .navigationTitle("我的钱包")
        .refreshable {
            await store.checkSession()
            await load(reset: true)
        }
        .task { await load(reset: true) }
        .noticeAlert(notice)
        .sheet(isPresented: $showRecharge) {
            RechargeSheet { url in payURL = url }
                .environmentObject(store)
        }
        .sheet(item: Binding(get: { payURL.map { HomeView.PayItem(url: $0) } },
                             set: { payURL = $0?.url })) { item in
            WebSheet(title: "支付", urlString: item.url)
                .onDisappear {
                    Task {
                        await store.checkSession()
                        await load(reset: true)
                    }
                }
        }
    }

    func load(reset: Bool) async {
        if loading { return }
        loading = true
        defer { loading = false }
        let nextPage = reset ? 1 : page + 1
        do {
            let env = try await API.shared.postForm("/payment.html",
                                                    [("page", "\(nextPage)")])
            guard env.ok else {
                notice.say(env.msg.isEmpty ? "账变加载失败" : env.msg)
                return
            }
            let newRows = env.data.array.map { PaymentRow($0) }
            lastPage = max(1, env.root["last_page"].intValue)
            page = nextPage
            rows = reset ? newRows : rows + newRows
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

// MARK: - 独立账号池

struct PoolView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @State private var accounts: [PoolAccount] = []
    @State private var fee: Int = 50
    @State private var loading = false
    @State private var showAdd = false
    @State private var shareItems: [Any]? = nil

    var body: some View {
        List {
            Section {
                Text("添加自有 Apple 开发者账号（Issuer ID + 密钥 ID + P8 文件），添加扣 \(fee) 余额。购买独立账号后请及时修改密码并绑定自己的手机号。")
                    .font(.footnote).foregroundColor(.secondary)
                Button {
                    showAdd = true
                } label: {
                    Label("添加账号", systemImage: "plus.circle.fill")
                }
            }
            Section("账号列表") {
                if accounts.isEmpty && !loading {
                    EmptyHint(text: "暂无账号")
                }
                ForEach(accounts) { acc in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(acc.title).bold()
                        if !acc.detail.isEmpty {
                            Text(acc.detail).font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .contextMenu { accountMenu(acc) }
                }
            }
        }
        .navigationTitle("独立账号池")
        .refreshable { await load() }
        .task { await load() }
        .noticeAlert(notice)
        .sheet(isPresented: $showAdd) {
            AddPoolAccountSheet(fee: fee) { Task { await load() } }
                .environmentObject(store)
        }
        .sheet(item: Binding(get: { shareItems.map { DeviceView.ShareItem(items: $0) } },
                             set: { shareItems = $0?.items })) { item in
            ShareSheet(items: item.items)
        }
        .sheet(item: $certTarget) { acc in
            PoolCertSheet(account: acc) { Task { await load() } }
                .environmentObject(store)
        }
    }

    @State private var certTarget: PoolAccount? = nil

    @ViewBuilder
    func accountMenu(_ acc: PoolAccount) -> some View {
        Button { certTarget = acc } label: {
            Label("备注 / 预留 / 证书开关", systemImage: "gearshape")
        }
        Button { Task { await syncUDID(acc, mac: false) } } label: {
            Label("同步 UDID", systemImage: "arrow.triangle.2.circlepath")
        }
        Button { Task { await syncUDID(acc, mac: true) } } label: {
            Label("同步 MAC UDID", systemImage: "desktopcomputer")
        }
        Button { Task { await downMP(acc) } } label: {
            Label("下载描述文件", systemImage: "arrow.down.circle")
        }
        Button { Task { await reserve(acc) } } label: {
            Label("预留处理", systemImage: "clock")
        }
        Button(role: .destructive) {
            Task { await deleteAccount(acc) }
        } label: { Label("删除账号", systemImage: "trash") }
    }

    func load() async {
        loading = true
        defer { loading = false }
        do {
            let html = try await API.shared.getHTML("/pool.html")
            if let f = HTML.jsVar("window.siteDlcfy", in: html), let v = Int(f) {
                fee = v
            }
            if let uid = HTML.firstMatch("window\\.userId\\s*=\\s*'([^']+)'", in: html) {
                store.userId = uid
            }
            if let tok = HTML.firstMatch("window\\.userToken\\s*=\\s*'([^']+)'", in: html),
               !tok.isEmpty {
                store.token = tok
            }
            accounts = PoolView.parseAccounts(html)
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    static func parseAccounts(_ html: String) -> [PoolAccount] {
        // SSR 账号列表：找带 data-id 的账号块；无账号时页面只有「暂无更多数据」
        var result: [PoolAccount] = []
        for m in HTML.allMatches("data-id=\"(\\d+)\"[^>]*>(.{0,1200}?)</div>\\s*</div>", in: html) {
            let text = HTML.stripTags(m[2]).replacingOccurrences(of: "\n", with: " · ")
            if text.count > 3 && !text.contains("暂无") {
                result.append(PoolAccount(id: m[1],
                                          title: String(text.prefix(60)),
                                          detail: text))
            }
        }
        return result
    }

    func simplePost(_ path: String, _ params: [(String, String)],
                    okText: String) async {
        do {
            let env = try await API.shared.postForm(path, params)
            notice.say(env.msg.isEmpty ? (env.ok ? okText : "操作失败") : env.msg)
            if env.ok { await load() }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func syncUDID(_ acc: PoolAccount, mac: Bool) async {
        await simplePost(mac ? "/api/addcer/getmacudid" : "/api/addcer/getudid",
                         [("id", acc.id), ("token", store.token)],
                         okText: "同步成功")
    }

    func downMP(_ acc: PoolAccount) async {
        do {
            let env = try await API.shared.postForm("/api/addcer/downmp", [
                ("id", acc.id), ("token", store.token),
            ])
            let url = env.root["url"].stringValue.isEmpty
                ? env.data["url"].stringValue : env.root["url"].stringValue
            if env.ok && !url.isEmpty {
                let full = url.hasPrefix("http") ? url : API.shared.base + url
                let data = try await API.shared.download(full)
                let fileURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("profile-\(acc.id).mobileprovision")
                try? data.write(to: fileURL)
                shareItems = [fileURL]
            } else {
                notice.say(env.msg.isEmpty ? "下载失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func reserve(_ acc: PoolAccount) async {
        do {
            let env = try await API.shared.getJSON("/api/getdown?yl=my\(acc.id)")
            notice.say(env.msg.isEmpty ? (env.ok ? "处理成功" : "处理失败") : env.msg)
            if env.ok { await load() }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func deleteAccount(_ acc: PoolAccount) async {
        await simplePost("/pool", [("id", acc.id)], okText: "账号已删除")
    }
}

struct AddPoolAccountSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var iss = ""
    @State private var kid = ""
    @State private var beizhu = ""
    @State private var certtype = "IOS_DISTRIBUTION"
    @State private var p8: (name: String, data: Data)? = nil
    @State private var showPicker = false
    @State private var busy = false
    @State private var confirmAdd: String? = nil
    @State private var p8Path = ""
    var fee: Int
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Issuer ID", text: $iss)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("密钥 ID（Key ID）", text: $kid)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(p8 == nil ? "选择 P8 文件" : "P8：\(p8!.name)") {
                        showPicker = true
                    }
                    TextField("备注（选填）", text: $beizhu)
                    Picker("证书类型", selection: $certtype) {
                        Text("发布证书").tag("IOS_DISTRIBUTION")
                        Text("开发证书").tag("IOS_DEVELOPMENT")
                    }
                } footer: {
                    Text("添加账号扣 \(fee) 余额。")
                }
                Button {
                    Task { await check() }
                } label: {
                    if busy { ProgressView() } else { Text("校验并添加").bold() }
                }
                .disabled(busy || iss.isEmpty || kid.isEmpty || p8 == nil)
            }
            .navigationTitle("添加独立账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .fileImporter(isPresented: $showPicker,
                          allowedContentTypes: [.data],
                          allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first,
                   let file = PickedFile.read(url) {
                    p8 = file
                }
            }
            .alert("确认添加", isPresented: Binding(get: { confirmAdd != nil },
                                                   set: { if !$0 { confirmAdd = nil } })) {
                Button("取消", role: .cancel) { confirmAdd = nil }
                Button("确认添加") {
                    confirmAdd = nil
                    Task { await add() }
                }
            } message: {
                Text(confirmAdd ?? "")
            }
            .noticeAlert(notice)
        }
    }

    func params() -> [(String, String)] {
        [
            ("uid", store.userId),
            ("iss", iss),
            ("kid", kid),
            ("p8", p8Path),
            ("beizhu", beizhu),
            ("certtype", certtype),
        ]
    }

    func check() async {
        guard let p8 = p8 else { return }
        busy = true
        defer { busy = false }
        do {
            if p8Path.isEmpty {
                let up = try await API.shared.upload("/index/upload/p8",
                                                     fileData: p8.data, filename: p8.name)
                guard up.ok else {
                    notice.say(up.msg.isEmpty ? "P8 上传失败" : up.msg); return
                }
                p8Path = up.data["apppath"].stringValue
            }
            let env = try await API.shared.postForm("/api/addcer/check", params())
            if env.ok {
                await add()
            } else {
                // code=0 时站内弹确认再 add
                confirmAdd = env.msg.isEmpty
                    ? "校验未通过，仍要添加吗？将扣 \(fee) 余额。"
                    : "\(env.msg)\n仍要添加吗？将扣 \(fee) 余额。"
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func add() async {
        busy = true
        defer { busy = false }
        do {
            let env = try await API.shared.postForm("/api/addcer/add", params())
            notice.say(env.msg.isEmpty ? (env.ok ? "添加成功" : "添加失败") : env.msg)
            if env.ok {
                onDone()
                dismiss()
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

// MARK: - 卡密

struct KamiView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @State private var rows: [KamiRow] = []
    @State private var stats: [String: Int] = [:]
    @State private var page = 1
    @State private var lastPage = 1
    @State private var filter = "all"
    @State private var loading = false
    @State private var showGenerate = false
    @State private var selected: Set<String> = []

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    StatCard(title: "可生成", value: "\(stats["total_generatable"] ?? 0)")
                    StatCard(title: "已生成", value: "\(stats["total_created"] ?? 0)")
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                HStack(spacing: 12) {
                    StatCard(title: "已激活", value: "\(stats["total_activated"] ?? 0)")
                    StatCard(title: "未激活", value: "\(stats["total_unactivated"] ?? 0)")
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 8, trailing: 12))
                Button {
                    showGenerate = true
                } label: {
                    Label("生成卡密", systemImage: "plus.circle.fill")
                }
            }
            Section("卡密列表") {
                if rows.isEmpty && !loading {
                    EmptyHint(text: "暂无卡密")
                }
                ForEach(rows) { r in
                    HStack {
                        Image(systemName: selected.contains(r.id)
                              ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(.accentColor)
                            .onTapGesture {
                                if selected.contains(r.id) { selected.remove(r.id) }
                                else { selected.insert(r.id) }
                            }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(r.kami).font(.footnote.monospaced()).bold()
                                .textSelection(.enabled)
                            HStack(spacing: 8) {
                                Text((0..<DeviceItem.shtypeNames.count).contains(r.shtype)
                                     ? DeviceItem.shtypeNames[r.shtype] : "类型\(r.shtype)")
                                Text(r.type == 1 ? "预约" : "秒出")
                                Text(r.pool == 1 ? "独立池" : (r.pool == 2 ? "自动" : "公共池"))
                                Text(r.deviceType == 1 ? "iPad" : "iPhone")
                            }
                            .font(.caption).foregroundColor(.secondary)
                            if r.activated {
                                Text("已激活：\(r.udid) \(Fmt.timeString(r.jhtime))")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            if !r.beizhu.isEmpty {
                                Text("备注：\(r.beizhu)")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        Text(r.activated ? "已使用" : "未使用")
                            .font(.caption.bold())
                            .foregroundColor(r.activated ? .secondary : .green)
                    }
                    .contextMenu {
                        Button {
                            copyToPasteboard(r.kami)
                            notice.say("卡密已复制")
                        } label: { Label("复制卡密", systemImage: "doc.on.doc") }
                        Button {
                            noteTarget = r
                            noteDraft = r.beizhu
                        } label: { Label("修改备注", systemImage: "pencil") }
                        Button(role: .destructive) {
                            Task { await deleteOne(r) }
                        } label: { Label("删除", systemImage: "trash") }
                    }
                }
                if page < lastPage {
                    Button("加载更多") { Task { await load(reset: false) } }
                }
            }
        }
        .navigationTitle("卡密管理")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if !selected.isEmpty {
                    Button("删除选中（\(selected.count)）", role: .destructive) {
                        Task { await deleteBatch() }
                    }
                }
            }
        }
        .refreshable { await load(reset: true) }
        .task { await load(reset: true) }
        .noticeAlert(notice)
        .sheet(isPresented: $showGenerate) {
            GenerateKamiSheet { Task { await load(reset: true) } }
                .environmentObject(store)
        }
        .alert("修改备注", isPresented: Binding(get: { noteTarget != nil },
                                               set: { if !$0 { noteTarget = nil } })) {
            TextField("备注", text: $noteDraft)
            Button("取消", role: .cancel) { noteTarget = nil }
            Button("保存") { Task { await saveNote() } }
        }
    }

    @State private var noteTarget: KamiRow? = nil
    @State private var noteDraft = ""

    func saveNote() async {
        guard let r = noteTarget else { return }
        noteTarget = nil
        do {
            let env = try await API.shared.postForm("/kami", [
                ("act", "set"), ("id", r.id), ("zt", ""), ("beizhu", noteDraft),
            ])
            notice.say(env.msg.isEmpty ? (env.ok ? "备注已保存" : "保存失败") : env.msg)
            if env.ok { await load(reset: true) }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func load(reset: Bool) async {
        if loading { return }
        loading = true
        defer { loading = false }
        let nextPage = reset ? 1 : page + 1
        do {
            let env = try await API.shared.postForm("/kami", [
                ("act", "list"), ("page", "\(nextPage)"), ("zttype", filter),
            ])
            guard env.ok else {
                notice.say(env.msg.isEmpty ? "卡密加载失败" : env.msg)
                return
            }
            let newRows = env.data.array.map { KamiRow($0) }
            lastPage = max(1, env.root["last_page"].intValue)
            page = nextPage
            rows = reset ? newRows : rows + newRows
            let s = env.root["stats"]
            stats = [
                "total_generatable": s["total_generatable"].intValue,
                "total_created": s["total_created"].intValue,
                "total_activated": s["total_activated"].intValue,
                "total_unactivated": s["total_unactivated"].intValue,
            ]
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func deleteOne(_ r: KamiRow) async {
        do {
            let env = try await API.shared.postForm("/kami", [
                ("act", "del"), ("id", r.id), ("zt", ""), ("beizhu", r.beizhu),
            ])
            notice.say(env.msg.isEmpty ? (env.ok ? "已删除" : "删除失败") : env.msg)
            if env.ok { await load(reset: true) }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func deleteBatch() async {
        do {
            let env = try await API.shared.postForm("/kami/delete", [
                ("ids", selected.joined(separator: ",")),
            ])
            notice.say(env.msg.isEmpty ? (env.ok ? "已删除" : "删除失败") : env.msg)
            if env.ok {
                selected = []
                await load(reset: true)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

struct GenerateKamiSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var count = "1"
    @State private var shtype = 1
    @State private var type = 0
    @State private var pool = 0
    @State private var deviceType = 0
    @State private var beizhu = ""
    @State private var busy = false
    @State private var generated = ""
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("卡密为证书兑换卡，激活后绑定 UDID。生成将扣设备数/余额。")
                        .font(.footnote).foregroundColor(.secondary)
                    HStack {
                        Text("生成数量")
                        Spacer()
                        TextField("数量", text: $count)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 100)
                    }
                    Picker("证书类型", selection: $shtype) {
                        ForEach(0..<DeviceItem.shtypeNames.count, id: \.self) { i in
                            Text(DeviceItem.shtypeNames[i]).tag(i)
                        }
                    }
                    Picker("出证方式", selection: $type) {
                        Text("秒出").tag(0)
                        Text("预约").tag(1)
                    }
                    Picker("证书池", selection: $pool) {
                        Text("公共池").tag(0)
                        Text("独立池").tag(1)
                        Text("自动").tag(2)
                    }
                    Picker("设备类型", selection: $deviceType) {
                        Text("iPhone").tag(0)
                        Text("iPad").tag(1)
                    }
                    TextField("备注（选填）", text: $beizhu)
                }
                Button {
                    Task { await generate() }
                } label: {
                    if busy { ProgressView() } else { Text("立即生成").bold() }
                }
                .disabled(busy)
                if !generated.isEmpty {
                    Section("新卡密") {
                        Text(generated).font(.footnote.monospaced())
                            .textSelection(.enabled)
                        Button("复制") {
                            copyToPasteboard(generated)
                            notice.say("已复制")
                        }
                    }
                }
            }
            .navigationTitle("生成卡密")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .noticeAlert(notice)
        }
    }

    func generate() async {
        guard let n = Int(count), n > 0, n <= 200000 else {
            notice.say("请输入正确的生成数量")
            return
        }
        busy = true
        defer { busy = false }
        do {
            let env = try await API.shared.postForm("/kami/addkami", [
                ("kami", "\(n)"),
                ("type", "\(type)"),
                ("beizhu", beizhu),
                ("shtype", "\(shtype)"),
                ("pool", "\(pool)"),
                ("deviceType", "\(deviceType)"),
            ])
            if env.ok {
                generated = env.data["kami"].stringValue
                notice.say(env.msg.isEmpty ? "生成成功" : env.msg)
                onDone()
            } else {
                notice.say(env.msg.isEmpty ? "生成失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

// MARK: - 独立池账号高级操作（备注/预留/证书开关/删证书）

struct PoolCertSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var beizhu = ""
    @State private var iphoneReserve = ""
    @State private var ipadReserve = ""
    @State private var macReserve = ""
    @State private var yy = false
    @State private var zt = false
    @State private var ismac = false
    @State private var iss = ""
    @State private var kid = ""
    @State private var p8Path = ""
    var account: PoolAccount
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("备注") {
                    TextField("备注", text: $beizhu)
                    Button("保存备注") {
                        Task {
                            await post("/index/pool/updateNote",
                                       [("id", account.id), ("beizhu", beizhu)])
                        }
                    }
                }
                Section("预留数量") {
                    HStack { Text("iPhone"); Spacer()
                        TextField("数量", text: $iphoneReserve)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing).frame(width: 90) }
                    HStack { Text("iPad"); Spacer()
                        TextField("数量", text: $ipadReserve)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing).frame(width: 90) }
                    HStack { Text("Mac"); Spacer()
                        TextField("数量", text: $macReserve)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing).frame(width: 90) }
                    Button("保存预留") {
                        Task {
                            await post("/index/pool/updateReserve", [
                                ("id", account.id),
                                ("iphone", iphoneReserve),
                                ("ipad", ipadReserve),
                                ("mac", macReserve),
                            ])
                        }
                    }
                }
                Section("证书开关") {
                    Toggle("预约", isOn: $yy)
                    Toggle("状态", isOn: $zt)
                    Toggle("Mac", isOn: $ismac)
                    Button("保存开关") {
                        Task {
                            await post("/index/pool/editCert", [
                                ("id", account.id),
                                ("yy", yy ? "1" : "0"),
                                ("zt", zt ? "1" : "0"),
                                ("ismac", ismac ? "1" : "0"),
                            ])
                        }
                    }
                }
                Section("删除证书") {
                    Text("删除证书后，涉及的 UDID 将掉签。")
                        .font(.footnote).foregroundColor(.orange)
                    TextField("Issuer ID", text: $iss)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("密钥 ID", text: $kid)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("P8 路径", text: $p8Path)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("删除证书", role: .destructive) {
                        Task {
                            await post("/api/addcer/del", [
                                ("uid", store.userId),
                                ("iss", iss),
                                ("kid", kid),
                                ("p8", p8Path),
                                ("id", account.id),
                            ])
                        }
                    }
                }
            }
            .navigationTitle("账号操作")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .noticeAlert(notice)
        }
    }

    func post(_ path: String, _ params: [(String, String)]) async {
        do {
            let env = try await API.shared.postForm(path, params)
            notice.say(env.msg.isEmpty ? (env.ok ? "操作成功" : "操作失败") : env.msg)
            if env.ok { onDone() }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}
