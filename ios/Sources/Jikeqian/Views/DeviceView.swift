import SwiftUI
import UniformTypeIdentifiers

struct DeviceView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @State private var devices: [DeviceItem] = []
    @State private var page = 1
    @State private var lastPage = 1
    @State private var total = 0
    @State private var filter = "all"
    @State private var search = ""
    @State private var loading = false
    @State private var showAdd = false
    @State private var showUpload = false
    @State private var shareItems: [Any]? = nil
    @State private var permissionText: String? = nil
    @State private var bundleTarget: DeviceItem? = nil

    var filtered: [DeviceItem] {
        if search.isEmpty { return devices }
        let q = search.lowercased()
        return devices.filter {
            $0.udid.lowercased().contains(q) || $0.pname.lowercased().contains(q)
                || $0.beizhu.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("状态", selection: $filter) {
                        Text("全部").tag("all")
                        Text("正常").tag("normal")
                        Text("掉签").tag("hidden")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: filter) { _ in Task { await load(reset: true) } }
                }
                if filtered.isEmpty && !loading {
                    EmptyHint(text: devices.isEmpty ? "暂无设备，点右上角添加" : "没有符合条件的设备")
                }
                ForEach(filtered) { d in
                    deviceRow(d)
                }
                if page < lastPage {
                    Button("加载更多（共 \(total) 台）") {
                        Task { await load(reset: false) }
                    }
                }
            }
            .navigationTitle("设备管理")
            .searchable(text: $search, prompt: "搜索 UDID / 证书名 / 备注")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { showAdd = true } label: {
                            Label("添加设备", systemImage: "plus")
                        }
                        Button { showUpload = true } label: {
                            Label("上传自有证书", systemImage: "square.and.arrow.up")
                        }
                        NavigationLink { BatchImportView() } label: {
                            Label("证书批量导入（迁入）", systemImage: "arrow.down.doc")
                        }
                        Button { Task { await exportUDIDs() } } label: {
                            Label("导出全部 UDID", systemImage: "doc.on.doc")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                }
            }
            .refreshable { await load(reset: true) }
            .task { await load(reset: true) }
            .noticeAlert(notice)
            .sheet(isPresented: $showAdd) {
                AddDeviceSheet { Task { await load(reset: true) } }
                    .environmentObject(store)
            }
            .sheet(isPresented: $showUpload) {
                UploadCertSheet { Task { await load(reset: true) } }
                    .environmentObject(store)
            }
            .sheet(item: $bundleTarget) { d in
                BundleSheet(device: d).environmentObject(store)
            }
            .alert("修改备注", isPresented: $showNote) {
                TextField("备注", text: $noteDraft)
                Button("取消", role: .cancel) {}
                Button("保存") { Task { await saveNote() } }
            }
            .sheet(item: Binding(get: { permissionText.map { TextItem(text: $0) } },
                                 set: { permissionText = $0?.text })) { item in
                NavigationStack {
                    ScrollView {
                        Text(item.text)
                            .font(.footnote)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .textSelection(.enabled)
                    }
                    .navigationTitle("证书权限")
                    .navigationBarTitleDisplayMode(.inline)
                }
            }
            .sheet(item: Binding(get: { shareItems.map { ShareItem(items: $0) } },
                                 set: { shareItems = $0?.items })) { item in
                ShareSheet(items: item.items)
            }
        }
    }

    struct TextItem: Identifiable {
        var id: String { String(text.prefix(40)) }
        var text: String
    }
    struct ShareItem: Identifiable {
        var id: String { items.map { "\($0)" }.joined(separator: "|") }
        var items: [Any]
    }

    @ViewBuilder
    func deviceRow(_ d: DeviceItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(d.pname.isEmpty ? d.shtypeName : d.pname).bold()
                Spacer()
                Text(d.isNormal ? "正常" : "掉签")
                    .font(.caption.bold())
                    .foregroundColor(d.isNormal ? .green : .red)
            }
            Text(d.udid).font(.caption.monospaced()).foregroundColor(.secondary)
                .textSelection(.enabled)
            HStack(spacing: 10) {
                Text(d.shtypeName)
                Text(d.chi == 1 ? "独立池" : "公共池")
                if !d.beizhu.isEmpty { Text("备注：\(d.beizhu)") }
            }
            .font(.caption).foregroundColor(.secondary)
            Text("添加 \(Fmt.time(d.tjtime)) · 到期 \(Fmt.time(d.dqtime))")
                .font(.caption).foregroundColor(.secondary)
        }
        .contextMenu { deviceMenu(d) }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                Task { await deleteDevice(d) }
            } label: { Label("删除", systemImage: "trash") }
        }
    }

    @ViewBuilder
    func deviceMenu(_ d: DeviceItem) -> some View {
        Button {
            copyToPasteboard(d.udid)
            notice.say("UDID 已复制")
        } label: { Label("复制 UDID", systemImage: "doc.on.doc") }
        Button { Task { await editNote(d) } } label: {
            Label("修改备注", systemImage: "pencil")
        }
        if d.chi == 0 {
            Button { Task { await compensation(d) } } label: {
                Label("一键补签", systemImage: "arrow.triangle.2.circlepath")
            }
        }
        Button { Task { await checkAndDownload(d) } } label: {
            Label("检测并下载证书", systemImage: "checkmark.shield")
        }
        Button { Task { await downloadCert(d) } } label: {
            Label("下载证书包", systemImage: "arrow.down.circle")
        }
        Button { Task { await checkPermission(d) } } label: {
            Label("权限检测", systemImage: "list.bullet.rectangle")
        }
        Button { bundleTarget = d } label: {
            Label("切换描述文件", systemImage: "doc.badge.gearshape")
        }
        Button(role: .destructive) {
            Task { await deleteDevice(d) }
        } label: { Label("删除设备", systemImage: "trash") }
    }

    func load(reset: Bool) async {
        if loading { return }
        loading = true
        defer { loading = false }
        let nextPage = reset ? 1 : page + 1
        do {
            let ts = Int(Date().timeIntervalSince1970 * 1000)
            let env = try await API.shared.getJSON(
                "/index/device/listPage?page=\(nextPage)&zttype=\(filter)&_t=\(ts)")
            guard env.ok else {
                notice.say(env.msg.isEmpty ? "设备列表加载失败" : env.msg)
                return
            }
            let rows = env.data["data"].array.map { DeviceItem($0) }
            total = env.data["total"].intValue
            lastPage = max(1, env.data["last_page"].intValue)
            page = nextPage
            devices = reset ? rows : devices + rows
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func deleteDevice(_ d: DeviceItem) async {
        do {
            let ts = Int(Date().timeIntervalSince1970 * 1000)
            let env = try await API.shared.postForm("/index/device/delete.html",
                                                    [("kid", d.id), ("_t", "\(ts)")])
            notice.say(env.msg.isEmpty ? (env.ok ? "已删除" : "删除失败") : env.msg)
            if env.ok { await load(reset: true) }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    @State private var noteDraft = ""
    func editNote(_ d: DeviceItem) async {
        // 用系统弹窗输入新备注（借 notice 通道不合适，这里直接走 sheet 状态）
        noteTarget = d
        noteDraft = d.beizhu
        showNote = true
    }
    @State private var noteTarget: DeviceItem? = nil
    @State private var showNote = false

    func saveNote() async {
        guard let d = noteTarget else { return }
        do {
            let env = try await API.shared.postForm("/index/device/updatenote.html", [
                ("id", d.rowId.isEmpty ? d.id : d.rowId),
                ("beizhu", noteDraft),
            ])
            notice.say(env.msg.isEmpty ? (env.ok ? "备注已保存" : "保存失败") : env.msg)
            if env.ok { await load(reset: true) }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func compensation(_ d: DeviceItem) async {
        do {
            let ts = Int(Date().timeIntervalSince1970 * 1000)
            let env = try await API.shared.postForm("/api/Compensation",
                                                    [("kid", d.id), ("_t", "\(ts)")])
            notice.say(env.msg.isEmpty ? (env.ok ? "补签成功" : "补签失败") : env.msg)
            if env.ok { await load(reset: true) }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func checkAndDownload(_ d: DeviceItem) async {
        do {
            let ts = Int(Date().timeIntervalSince1970 * 1000)
            let env = try await API.shared.postForm("/api/getcertificate", [
                ("id", d.id), ("token", store.token), ("_t", "\(ts)"),
            ])
            if env.ok {
                let data = try await API.shared.download("/api/getdown?zsid=\(d.id)")
                shareFile(data, name: "certificate-\(d.id).zip")
            } else {
                notice.say(env.msg.isEmpty ? "检测失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func downloadCert(_ d: DeviceItem) async {
        do {
            let data = try await API.shared.download("/api/getdown?all=\(d.id)")
            shareFile(data, name: "certificate-\(d.id).zip")
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func shareFile(_ data: Data, name: String) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? data.write(to: url)
        shareItems = [url]
    }

    func checkPermission(_ d: DeviceItem) async {
        do {
            let env = try await API.shared.postForm("/index/certificate/checkPermission",
                                                    [("kid", d.id)])
            if env.code == 200 || env.ok {
                var parts: [String] = []
                for key in ["certificate_info", "mobile_provision_info",
                            "permissions_info", "certificates_info"] {
                    let html = env.data[key].stringValue
                    if !html.isEmpty {
                        parts.append(HTML.stripTags(html))
                    }
                }
                permissionText = parts.isEmpty ? "无权限信息" : parts.joined(separator: "\n\n")
            } else {
                notice.say(env.msg.isEmpty ? "权限检测失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func exportUDIDs() async {
        do {
            let countEnv = try await API.shared.getJSON("/device/getUDIDsCount")
            let totalCount = countEnv.data["total"].intValue
            var all: [String] = []
            var offset = 0
            while offset < max(totalCount, 1) {
                let env = try await API.shared.getJSON(
                    "/device/getUDIDsBatch?offset=\(offset)&limit=500")
                let batch: [String]
                if !env.data.array.isEmpty {
                    batch = env.data.array.map { $0.stringValue }
                } else {
                    batch = env.data.stringValue
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                }
                if batch.isEmpty { break }
                all += batch
                offset += batch.count
                if totalCount == 0 { break }
            }
            if all.isEmpty {
                notice.say("没有可导出的 UDID")
            } else {
                shareItems = [all.joined(separator: "\n")]
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

// MARK: - 添加设备

struct AddDeviceSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var udid = ""
    @State private var beizhu = ""
    @State private var shtype = 1
    @State private var mode = "添加此UDID"   // 秒出/预约
    @State private var deviceType = "iphone"
    @State private var chi = 0
    @State private var busy = false
    @State private var forceConfirm: String? = nil
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("UDID", text: $udid)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("设备备注（选填）", text: $beizhu)
                    Picker("设备类型", selection: $deviceType) {
                        Text("iPhone").tag("iphone")
                        Text("iPad").tag("ipad")
                    }
                }
                Section("证书类型") {
                    Picker("证书类型", selection: $shtype) {
                        ForEach(0..<DeviceItem.shtypeNames.count, id: \.self) { i in
                            Text(DeviceItem.shtypeNames[i]).tag(i)
                        }
                    }
                    Picker("出证方式", selection: $mode) {
                        Text("秒出").tag("添加此UDID")
                        Text("预约").tag("预约此UDID")
                    }
                    Picker("证书池", selection: $chi) {
                        Text("公共池").tag(0)
                        Text("独立池").tag(1)
                    }
                }
                Section {
                    Text("添加设备将从余额/设备数中扣费。UDID 一经添加无法取消、换绑或退款，请确认 UDID 无误。质保期内掉签重新添加不扣余额、不限次数。")
                        .font(.footnote).foregroundColor(.orange)
                    Button {
                        Task { await submit(force: false) }
                    } label: {
                        if busy { ProgressView() } else { Text("确认添加").bold() }
                    }
                    .disabled(busy || udid.isEmpty)
                }
            }
            .navigationTitle("添加设备")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .noticeAlert(notice)
            .alert("提示", isPresented: Binding(get: { forceConfirm != nil },
                                               set: { if !$0 { forceConfirm = nil } })) {
                Button("取消", role: .cancel) { forceConfirm = nil }
                Button("强制添加") {
                    forceConfirm = nil
                    Task { await submit(force: true) }
                }
            } message: {
                Text(forceConfirm ?? "")
            }
        }
    }

    func submit(force: Bool) async {
        let cleanUdid = udid.trimmingCharacters(in: .whitespacesAndNewlines)
        if (shtype == 4 || shtype == 6) && mode == "预约此UDID" {
            notice.say("摆烂版不支持预约，请选秒出")
            return
        }
        busy = true
        defer { busy = false }
        do {
            var type = mode
            if force {
                type = "强制此UDID"
            } else {
                // 添加前查重
                let check = try await API.shared.postForm("/device/ckudid",
                                                          [("udid", cleanUdid)])
                if check.ok && !check.msg.isEmpty {
                    forceConfirm = check.msg
                    return
                }
            }
            let env = try await API.shared.postForm("/device", [
                ("udid", cleanUdid),
                ("beizhu", beizhu),
                ("shtype", "\(shtype)"),
                ("type", type),
                ("deviceType", deviceType),
                ("chi", "\(chi)"),
            ])
            if env.ok {
                notice.say(env.msg.isEmpty ? "添加成功" : env.msg)
                onDone()
                dismiss()
            } else {
                notice.say(env.msg.isEmpty ? "添加失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}

// MARK: - 上传自有证书

struct UploadCertSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var p12: (name: String, data: Data)? = nil
    @State private var mp: (name: String, data: Data)? = nil
    @State private var pwd = ""
    @State private var pickTarget = ""
    @State private var showPicker = false
    @State private var busy = false
    @State private var parsed: JSONValue? = nil
    @State private var selected: Set<String> = []
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("证书文件") {
                    Button(p12 == nil ? "选择 .p12 文件" : "p12：\(p12!.name)") {
                        pickTarget = "p12"; showPicker = true
                    }
                    Button(mp == nil ? "选择 .mobileprovision 文件" : "描述文件：\(mp!.name)") {
                        pickTarget = "mp"; showPicker = true
                    }
                    SecureField("证书密码", text: $pwd)
                    Button {
                        Task { await parse() }
                    } label: {
                        if busy { ProgressView() } else { Text("上传并解析") }
                    }
                    .disabled(busy || p12 == nil || mp == nil)
                }
                if let info = parsed {
                    Section("解析结果") {
                        LabeledContent("证书名称", value: info["pname"].stringValue)
                        LabeledContent("序列号", value: info["serialNumber"].stringValue)
                        LabeledContent("到期时间", value: Fmt.timeString(info["dqtime"].stringValue))
                        Text("选择要导入的 UDID（0.5 余额/台）")
                            .font(.footnote).foregroundColor(.secondary)
                        ForEach(info["udid"].array.map { $0.stringValue }, id: \.self) { u in
                            Toggle(u, isOn: Binding(
                                get: { selected.contains(u) },
                                set: { on in
                                    if on { selected.insert(u) } else { selected.remove(u) }
                                }))
                            .font(.caption.monospaced())
                        }
                        Button("确认导入所选设备") {
                            Task { await confirmImport(info) }
                        }
                        .disabled(busy || selected.isEmpty)
                    }
                }
            }
            .navigationTitle("上传自有证书")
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
                    if pickTarget == "p12" { p12 = file } else { mp = file }
                }
            }
            .noticeAlert(notice)
        }
    }

    func parse() async {
        guard let p12 = p12, let mp = mp else { return }
        busy = true
        defer { busy = false }
        do {
            let up1 = try await API.shared.upload("/index/upload/cert",
                                                  fileData: p12.data, filename: p12.name)
            guard up1.ok else {
                notice.say(up1.msg.isEmpty ? "p12 上传失败" : up1.msg); return
            }
            let up2 = try await API.shared.upload("/index/upload/cert",
                                                  fileData: mp.data, filename: mp.name)
            guard up2.ok else {
                notice.say(up2.msg.isEmpty ? "描述文件上传失败" : up2.msg); return
            }
            let env = try await API.shared.postForm("/index/certificate/customAdd", [
                ("p12path", up1.data["apppath"].stringValue),
                ("pwd", pwd),
                ("mppath", up2.data["apppath"].stringValue),
            ])
            if env.ok {
                parsed = env.data
                selected = Set(env.data["udid"].array.map { $0.stringValue })
            } else {
                notice.say(env.msg.isEmpty ? "证书解析失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func confirmImport(_ info: JSONValue) async {
        busy = true
        defer { busy = false }
        do {
            var params: [(String, String)] = [
                ("base64p12", info["base64p12"].stringValue),
                ("base64mp", info["base64mp"].stringValue),
                ("pname", info["pname"].stringValue),
                ("serialNumber", info["serialNumber"].stringValue),
                ("dqtime", info["dqtime"].stringValue),
            ]
            for u in selected { params.append(("udid[]", u)) }
            let env = try await API.shared.postForm("/certificate/upcer", params)
            notice.say(env.msg.isEmpty ? (env.ok ? "导入成功" : "导入失败") : env.msg)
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

// MARK: - 切换描述文件

struct BundleSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var notice = Notice()
    @State private var bundles: [JSONValue] = []
    @State private var loading = false
    var device: DeviceItem

    var body: some View {
        NavigationStack {
            List {
                if loading { ProgressView() }
                if bundles.isEmpty && !loading {
                    EmptyHint(text: "暂无可切换的描述文件")
                }
                ForEach(Array(bundles.enumerated()), id: \.offset) { _, b in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(b["name"].stringValue.isEmpty
                                 ? b["bundle_id"].stringValue
                                 : b["name"].stringValue)
                            if !b["bundle_id"].stringValue.isEmpty {
                                Text(b["bundle_id"].stringValue)
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        if b["status"].stringValue == "current" {
                            Text("当前").foregroundColor(.green).font(.caption.bold())
                        } else {
                            Button("切换") { Task { await change(b) } }
                        }
                    }
                }
            }
            .navigationTitle("切换描述文件")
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
        loading = true
        defer { loading = false }
        do {
            let env = try await API.shared.postForm("/api/bundle/getBackupBundle", [
                ("kid", device.id), ("token", store.token),
            ])
            if env.ok {
                bundles = env.data.array
            } else {
                notice.say(env.msg.isEmpty ? "加载失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func change(_ b: JSONValue) async {
        do {
            let env = try await API.shared.postForm("/api/bundle/changeBackupBundle", [
                ("kid", device.id),
                ("token", store.token),
                ("bundle_id", b["bundle_id"].stringValue.isEmpty
                    ? b["id"].stringValue : b["bundle_id"].stringValue),
            ])
            notice.say(env.msg.isEmpty ? (env.ok ? "切换成功" : "切换失败") : env.msg)
            if env.ok { await load() }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }
}
