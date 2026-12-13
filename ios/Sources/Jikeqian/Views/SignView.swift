import SwiftUI
import UniformTypeIdentifiers

struct SignView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @State private var apps: [SignApp] = []
    @State private var loading = false
    @State private var search = ""
    @State private var installTarget: SignApp? = nil
    @State private var showPicker = false
    @State private var uploading = false
    @State private var renameTarget: SignApp? = nil
    @State private var renameText = ""
    @State private var weightTarget: SignApp? = nil
    @State private var weightText = ""

    var filtered: [SignApp] {
        if search.isEmpty { return apps }
        let q = search.lowercased()
        return apps.filter {
            $0.name.lowercased().contains(q) || $0.bid.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if filtered.isEmpty && !loading {
                    EmptyHint(text: "暂无应用，点右上角上传 IPA")
                }
                ForEach(filtered) { app in
                    HStack(spacing: 12) {
                        // 先显示文字，图标后渲染
                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.name).bold()
                            Text(app.desc.isEmpty ? app.bid : app.desc)
                                .font(.caption).foregroundColor(.secondary)
                                .lineLimit(1)
                            HStack(spacing: 8) {
                                if !app.version.isEmpty { Text(app.version) }
                                if !app.size.isEmpty { Text(app.size) }
                            }
                            .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        if !app.icon.isEmpty, let url = URL(string: app.icon) {
                            AsyncImage(url: url) { img in
                                img.resizable().scaledToFit()
                            } placeholder: {
                                Color(.secondarySystemBackground)
                            }
                            .frame(width: 44, height: 44)
                            .cornerRadius(10)
                        }
                        Button("安装") { installTarget = app }
                            .buttonStyle(.borderedProminent)
                    }
                    .contextMenu {
                        Button { installTarget = app } label: {
                            Label("签名安装", systemImage: "signature")
                        }
                        Button {
                            renameTarget = app
                            renameText = app.name
                        } label: { Label("改名", systemImage: "pencil") }
                        Button {
                            weightTarget = app
                            weightText = ""
                        } label: { Label("改权重", systemImage: "arrow.up.arrow.down") }
                        Button(role: .destructive) {
                            Task { await deleteApp(app) }
                        } label: { Label("删除应用", systemImage: "trash") }
                    }
                }
            }
            .navigationTitle("应用管理")
            .searchable(text: $search, prompt: "搜索应用名 / 包名")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { showPicker = true } label: {
                            Label(uploading ? "上传中…" : "上传应用（IPA）",
                                  systemImage: "square.and.arrow.up")
                        }
                        NavigationLink { SignRecordsView() } label: {
                            Label("签名记录", systemImage: "list.bullet.rectangle")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                }
            }
            .refreshable { await load() }
            .task { await load() }
            .noticeAlert(notice)
            .sheet(item: $installTarget) { app in
                InstallSheet(app: app).environmentObject(store)
            }
            .alert("改名", isPresented: Binding(get: { renameTarget != nil },
                                               set: { if !$0 { renameTarget = nil } })) {
                TextField("应用名称", text: $renameText)
                Button("取消", role: .cancel) { renameTarget = nil }
                Button("保存") { Task { await rename() } }
            }
            .alert("改权重", isPresented: Binding(get: { weightTarget != nil },
                                                 set: { if !$0 { weightTarget = nil } })) {
                TextField("权重数值", text: $weightText)
                    .keyboardType(.numberPad)
                Button("取消", role: .cancel) { weightTarget = nil }
                Button("保存") { Task { await setWeight() } }
            }
            .fileImporter(isPresented: $showPicker,
                          allowedContentTypes: [.data],
                          allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first,
                   let file = PickedFile.read(url) {
                    Task { await uploadIPA(file) }
                }
            }
        }
    }

    func load() async {
        if loading { return }
        loading = true
        defer { loading = false }
        do {
            let html = try await API.shared.getHTML("/sign.html")
            apps = SignView.parseApps(html)
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    static func parseApps(_ html: String) -> [SignApp] {
        // 每项形态：app-item data-app-id / data-app-image，内含 app-name/app-description/app-size/app-version，
        // 安装按钮 openSignForm('id','name','bid')
        var result: [SignApp] = []
        let blocks = html.components(separatedBy: "class=\"app-item\"")
        for block in blocks.dropFirst() {
            let chunk = String(block.prefix(3000))
            guard let form = HTML.allMatches(
                "openSignForm\\('([^']*)',\\s*'([^']*)',\\s*'([^']*)'\\)", in: chunk).first
            else { continue }
            let iconPath = HTML.firstMatch("data-app-image=\"([^\"]+)\"", in: chunk) ?? ""
            let desc = HTML.stripTags(
                HTML.firstMatch("class=\"app-description\">(.*?)</div>", in: chunk) ?? "")
            let size = HTML.stripTags(
                HTML.firstMatch("class=\"app-size\">(.*?)</span>", in: chunk) ?? "")
            let version = HTML.stripTags(
                HTML.firstMatch("class=\"app-version\">(.*?)</span>", in: chunk) ?? "")
            result.append(SignApp(
                id: form[1],
                name: form[2],
                bid: form[3],
                icon: iconPath.hasPrefix("http") ? iconPath : API.shared.base + iconPath,
                desc: desc,
                size: size,
                version: version))
        }
        return result
    }

    func uploadIPA(_ file: (name: String, data: Data)) async {
        uploading = true
        defer { uploading = false }
        do {
            notice.say("正在上传 \(file.name)，大文件请耐心等待…")
            let up = try await API.shared.upload("/index/upload/ipa",
                                                 fileData: file.data, filename: file.name)
            guard up.ok else {
                notice.say(up.msg.isEmpty ? "上传失败" : up.msg); return
            }
            let env = try await API.shared.postForm("/index/upload/checkApp", [
                ("ipaPath", up.data["apppath"].stringValue),
            ])
            notice.say(env.msg.isEmpty ? (env.ok ? "上传成功" : "解析失败") : env.msg)
            if env.ok { await load() }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func rename() async {
        guard let app = renameTarget else { return }
        renameTarget = nil
        do {
            let env = try await API.shared.postForm("/sign", [
                ("id", app.id), ("name", renameText),
            ])
            notice.say(env.msg.isEmpty ? (env.ok ? "已改名" : "改名失败") : env.msg)
            if env.ok { await load() }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func setWeight() async {
        guard let app = weightTarget else { return }
        weightTarget = nil
        do {
            let env = try await API.shared.postForm("/sign", [
                ("id", app.id), ("px", weightText),
            ])
            notice.say(env.msg.isEmpty ? (env.ok ? "权重已更新" : "更新失败") : env.msg)
            if env.ok { await load() }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func deleteApp(_ app: SignApp) async {
        do {
            let env = try await API.shared.postForm("/index/sign/index", [
                ("id", app.id), ("ipa", app.bid),
            ])
            notice.say(env.msg.isEmpty ? (env.ok ? "已删除" : "删除失败") : env.msg)
            if env.ok { await load() }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

// MARK: - 签名安装

struct InstallSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var udid = ""
    @State private var devices: [DeviceItem] = []
    @State private var appbid = ""
    @State private var appname = ""
    @State private var busy = false
    @State private var installURL = ""
    var app: SignApp

    var body: some View {
        NavigationStack {
            Form {
                Section("应用") {
                    LabeledContent("名称", value: app.name)
                    LabeledContent("包名", value: app.bid)
                }
                Section("选择设备") {
                    if devices.isEmpty {
                        Text("暂无已添加设备，可手动填 UDID（需已添加过证书）")
                            .font(.footnote).foregroundColor(.secondary)
                    } else {
                        ForEach(devices) { d in
                            Button {
                                udid = d.udid
                            } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(d.pname.isEmpty ? d.shtypeName : d.pname)
                                            .foregroundColor(.primary)
                                        Text(d.udid).font(.caption.monospaced())
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    if udid == d.udid {
                                        Image(systemName: "checkmark")
                                            .foregroundColor(.accentColor)
                                    }
                                }
                            }
                        }
                    }
                    TextField("UDID", text: $udid)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.caption.monospaced())
                }
                Section("可选改包") {
                    TextField("改包名（选填）", text: $appbid)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("改应用名（选填）", text: $appname)
                }
                Section {
                    Button {
                        Task { await sign() }
                    } label: {
                        if busy { ProgressView() } else { Text("签名并安装").bold() }
                    }
                    .disabled(busy || udid.isEmpty)
                    if !installURL.isEmpty {
                        Text("安装链接有效期 1 小时")
                            .font(.footnote).foregroundColor(.secondary)
                        Button("打开安装链接") {
                            if let url = URL(string: installURL) {
                                UIApplication.shared.open(url)
                            }
                        }
                        Button("复制安装链接") {
                            copyToPasteboard(installURL)
                            notice.say("已复制")
                        }
                    }
                }
            }
            .navigationTitle("签名安装")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .task { await loadDevices() }
            .noticeAlert(notice)
        }
    }

    func loadDevices() async {
        let ts = Int(Date().timeIntervalSince1970 * 1000)
        if let env = try? await API.shared.getJSON(
            "/index/device/listPage?page=1&zttype=all&_t=\(ts)"), env.ok {
            devices = env.data["data"].array.map { DeviceItem($0) }
            if devices.count == 1 { udid = devices[0].udid }
        }
    }

    func sign() async {
        busy = true
        defer { busy = false }
        do {
            var params: [(String, String)] = [
                ("appid", app.id),
                ("udid", udid.trimmingCharacters(in: .whitespaces)),
                ("token", store.token),
            ]
            if !appbid.isEmpty { params.append(("appbid", appbid)) }
            if !appname.isEmpty { params.append(("appname", appname)) }
            let env = try await API.shared.postForm("/api/ipasign", params)
            if env.ok {
                installURL = env.data["url"].stringValue
                if installURL.isEmpty {
                    notice.say(env.msg.isEmpty ? "签名成功，但未返回安装链接" : env.msg)
                } else if let url = URL(string: installURL) {
                    _ = await UIApplication.shared.open(url)
                }
            } else {
                notice.say(env.msg.isEmpty ? "签名失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

// MARK: - 签名记录

struct SignRecordsView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @State private var records: [SignRecord] = []
    @State private var selected: Set<String> = []
    @State private var loading = false

    var body: some View {
        List {
            if records.isEmpty && !loading {
                EmptyHint(text: "没有找到签名记录")
            }
            ForEach(records) { r in
                HStack {
                    Image(systemName: selected.contains(r.id)
                          ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(.accentColor)
                    Text(r.text).font(.footnote)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if selected.contains(r.id) { selected.remove(r.id) }
                    else { selected.insert(r.id) }
                }
            }
        }
        .navigationTitle("签名记录")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("全选") { selected = Set(records.map { $0.id }) }
                    Button("复制选中") { Task { await batch("copy") } }
                        .disabled(selected.isEmpty)
                    Button("删除选中", role: .destructive) {
                        Task { await batch("del") }
                    }
                    .disabled(selected.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .noticeAlert(notice)
    }

    func load() async {
        loading = true
        defer { loading = false }
        do {
            let html = try await API.shared.getHTML("/sign/list")
            records = SignRecordsView.parse(html)
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    static func parse(_ html: String) -> [SignRecord] {
        // SSR 表格行：取带 checkbox value 的行
        var result: [SignRecord] = []
        for m in HTML.allMatches("<tr[^>]*>(.*?)</tr>", in: html) {
            let row = m[1]
            guard let id = HTML.firstMatch("value=\"(\\d+)\"", in: row) else { continue }
            let text = HTML.stripTags(row).replacingOccurrences(of: "\n", with: " · ")
            if !text.isEmpty {
                result.append(SignRecord(id: id, text: text))
            }
        }
        return result
    }

    func batch(_ type: String) async {
        do {
            let ids = selected.joined(separator: ",")
            if type == "copy" {
                let (data, _) = try await API.shared.raw(
                    "/sign/list", method: "POST",
                    body: API.formEncode([("id", ids), ("type", "copy")]),
                    contentType: "application/x-www-form-urlencoded")
                let text = String(data: data, encoding: .utf8) ?? ""
                copyToPasteboard(text)
                notice.say("已复制选中记录")
            } else {
                let env = try await API.shared.postForm("/sign/list", [
                    ("id", ids), ("type", "del"),
                ])
                notice.say(env.msg.isEmpty ? (env.ok ? "已删除" : "删除失败") : env.msg)
                if env.ok {
                    selected = []
                    await load()
                }
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}
