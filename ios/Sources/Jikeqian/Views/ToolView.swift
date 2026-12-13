import SwiftUI
import UniformTypeIdentifiers

struct ToolSite: Identifiable {
    var id: String
    var shortSite: String
    var appBundleId: String
    var appName: String
    var sitename: String
    var fields: [String: String]   // row[...] 当前值
    var exchange: Bool
    var whitelist: Bool
    var importPermissions: Bool
}

/// 贴牌管理：站点配置编辑保存 + 贴牌页原生安装/查询
struct ToolView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @State private var sites: [ToolSite] = []
    @State private var selectedId: String = ""
    @State private var config: [String: String] = [:]
    @State private var exchange = false
    @State private var whitelist = false
    @State private var importPermissions = false
    @State private var loading = false
    @State private var saving = false
    @AppStorage("toolShortSite") private var manualShort = "king9526"
    @State private var showWeb = false
    @State private var pickTarget = ""
    @State private var showPicker = false

    // 原生安装/查询
    @State private var udid = ""
    @State private var code = ""
    @State private var appid = "1"
    @State private var installing = false
    @State private var installURL = ""
    @State private var zipURL = ""
    @State private var statusRows: [JSONValue] = []
    @State private var shareItems: [Any]? = nil

    var selectedSite: ToolSite? { sites.first { $0.id == selectedId } }
    var effectiveShort: String {
        let s = selectedSite?.shortSite ?? ""
        return s.isEmpty ? manualShort : s
    }
    var siteURL: String { "https://\(effectiveShort).diannaozy.top" }

    var body: some View {
        Form {
            Section("我的贴牌站点") {
                if loading { ProgressView() }
                if sites.isEmpty && !loading {
                    Text("还没有代理站点时，站内打开贴牌页会跳到简易代销页。请先在「分销」里添加站点，再回来配置贴牌。")
                        .font(.footnote).foregroundColor(.secondary)
                }
                ForEach(sites) { site in
                    Button {
                        select(site)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(site.appName.isEmpty
                                     ? (site.sitename.isEmpty ? site.shortSite : site.sitename)
                                     : site.appName)
                                    .foregroundColor(.primary).bold()
                                Text("\(site.shortSite).diannaozy.top")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            if selectedId == site.id {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentColor)
                            }
                        }
                    }
                }
                HStack {
                    Text("站点短链接")
                    Spacer()
                    TextField("短链接", text: $manualShort)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(width: 140)
                }
                Text(siteURL).font(.footnote).textSelection(.enabled)
                HStack(spacing: 16) {
                    Button("复制站点链接") {
                        copyToPasteboard(siteURL)
                        notice.say("已复制")
                    }
                    Button("在 App 内打开站点") { showWeb = true }
                }
            }

            if selectedSite != nil {
                Section("贴牌配置") {
                    configField("分销前缀（只读）", "row[short_site]", readOnly: true)
                    configField("APP 名称", "row[app_name]")
                    configField("内置软件源 URL", "row[default_app_source_urls]")
                    HStack {
                        configField("APP 图标 URL", "row[app_icon_url]")
                        Button("上传") { pickTarget = "row[app_icon_url]"; showPicker = true }
                    }
                    if let icon = config["row[app_icon_url]"], !icon.isEmpty,
                       let url = URL(string: icon.hasPrefix("http") ? icon : API.shared.base + icon) {
                        AsyncImage(url: url) { img in
                            img.resizable().scaledToFit()
                        } placeholder: { ProgressView() }
                        .frame(height: 60)
                    }
                    HStack {
                        configField("启动图 URL", "row[app_launch_icon_url]")
                        Button("上传") { pickTarget = "row[app_launch_icon_url]"; showPicker = true }
                    }
                    configField("QQ 群链接", "row[group]")
                    configField("联系我们链接", "row[contact_url]")
                    configField("购买链接", "row[buy_url]")
                    configField("教程地址", "row[tutorial_url]")
                    configField("公告", "row[notice]")
                    Toggle("兑换权限", isOn: $exchange)
                    Toggle("黑白名单", isOn: $whitelist)
                    Toggle("导入权限", isOn: $importPermissions)
                    Button {
                        Task { await saveConfig() }
                    } label: {
                        if saving { ProgressView() } else { Text("保存配置").bold() }
                    }
                    .disabled(saving)
                }
            }

            Section("贴牌页安装（原生）") {
                Text("填 UDID + 卡密（老用户卡密可留空），选工具后安装。站点：\(effectiveShort)")
                    .font(.footnote).foregroundColor(.secondary)
                TextField("UDID", text: $udid)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.footnote.monospaced())
                TextField("卡密（老用户留空即可）", text: $code)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Picker("选择应用", selection: $appid) {
                    Text("全能签").tag("1")
                    Text("轻松签").tag("2")
                    Text("不装（仅下载证书）").tag("0")
                }
                Button {
                    Task { await install() }
                } label: {
                    if installing { ProgressView() }
                    else { Text(appid == "0" ? "仅下载证书" : "安装").bold() }
                }
                .disabled(installing || udid.isEmpty)
                if !installURL.isEmpty {
                    Button("打开安装链接") {
                        if let url = URL(string: installURL) {
                            UIApplication.shared.open(url)
                        }
                    }
                    Button("复制安装链接") {
                        copyToPasteboard(installURL)
                        notice.say("已复制，请用 Safari 打开")
                    }
                }
                if !zipURL.isEmpty {
                    Button("下载证书包") { Task { await downloadZip() } }
                }
                Button("获取 UDID") {
                    let u = "https://cdn.iosxz.top/get_udid.php?domain=\(effectiveShort).diannaozy.top/index.php"
                    if let url = URL(string: u) {
                        UIApplication.shared.open(url)
                    }
                }
            }

            Section("查询状态") {
                Button("查询状态") { Task { await queryStatus() } }
                ForEach(Array(statusRows.enumerated()), id: \.offset) { _, vo in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("UDID：\(vo["udid"].stringValue)")
                            .font(.caption.monospaced())
                        Text("状态：\(vo["state"].stringValue)")
                        Text("证书名称：\(vo["pname"].stringValue)")
                        Text("添加时间：\(Fmt.timeString(vo["addtime"].stringValue))")
                        Text("证书类型：\(vo["type"].stringValue)")
                        if !vo["yy"].stringValue.isEmpty {
                            Text("预约状态：\(vo["yy"].stringValue)")
                        }
                    }
                    .font(.footnote)
                }
            }

            Section("安装说明") {
                Text("请确保设备的 UDID 正确填写。输入购买的卡密后，点击安装按钮，按提示完成安装。\n\niOS 系统版本说明：17.4 及以上需在「设置-面容 ID 与密码」关闭失窃设备保护；系统需要开启开发者模式（设置-隐私与安全-开发者模式）。")
                    .font(.footnote).foregroundColor(.secondary)
            }
        }
        .navigationTitle("贴牌管理")
        .refreshable { await load() }
        .task { await load() }
        .noticeAlert(notice)
        .sheet(isPresented: $showWeb) {
            WebSheet(title: "贴牌站点", urlString: siteURL)
        }
        .sheet(item: Binding(get: { shareItems.map { DeviceView.ShareItem(items: $0) } },
                             set: { shareItems = $0?.items })) { item in
            ShareSheet(items: item.items)
        }
        .fileImporter(isPresented: $showPicker,
                      allowedContentTypes: [.image, .data],
                      allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first,
               let file = PickedFile.read(url) {
                Task { await uploadImage(file) }
            }
        }
    }

    func binding(_ key: String) -> Binding<String> {
        Binding(get: { config[key] ?? "" }, set: { config[key] = $0 })
    }

    func configField(_ title: String, _ key: String, readOnly: Bool = false) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title, text: binding(key))
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(readOnly)
                .foregroundColor(readOnly ? .secondary : .primary)
        }
    }

    func select(_ site: ToolSite) {
        selectedId = site.id
        config = site.fields
        exchange = site.exchange
        whitelist = site.whitelist
        importPermissions = site.importPermissions
        if !site.shortSite.isEmpty { manualShort = site.shortSite }
    }

    func load() async {
        if loading { return }
        loading = true
        defer { loading = false }
        do {
            let html = try await API.shared.getHTML("/sign/tool.html")
            sites = ToolView.parseSites(html)
            if let first = sites.first, selectedId.isEmpty {
                select(first)
            } else if let cur = sites.first(where: { $0.id == selectedId }) {
                select(cur)
            }
        } catch {
            store.handleAuthError(error)
            // 无站点/跳转等情况保留手动短链接与原生安装
            sites = []
        }
    }

    static func parseSites(_ html: String) -> [ToolSite] {
        guard let jsonText = HTML.firstMatch("var sitesData\\s*=\\s*(\\[.*?\\]);", in: html),
              let data = jsonText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }
        let arr = JSONValue(obj).array
        return arr.map { v in
            let fields: [String: String] = [
                "row[app_bundle_id]": v["app_bundle_id"].stringValue,
                "row[short_site]": v["short_site"].stringValue,
                "row[app_name]": v["app_name"].stringValue,
                "row[default_app_source_urls]": v["default_app_source_urls"].stringValue,
                "row[app_icon_url]": v["app_icon_url"].stringValue,
                "row[app_launch_icon_url]": v["app_launch_icon_url"].stringValue,
                "row[group]": v["group"].stringValue,
                "row[contact_url]": v["contact_url"].stringValue,
                "row[buy_url]": v["buy_url"].stringValue,
                "row[tutorial_url]": v["tutorial_url"].stringValue,
                "row[notice]": v["notice"].stringValue,
            ]
            return ToolSite(
                id: v["id"].stringValue,
                shortSite: v["short_site"].stringValue,
                appBundleId: v["app_bundle_id"].stringValue,
                appName: v["app_name"].stringValue,
                sitename: v["sitename"].stringValue,
                fields: fields,
                exchange: v["exchange"].intValue == 1,
                whitelist: v["whitelist"].intValue == 1,
                importPermissions: v["import_permissions"].intValue == 1)
        }
    }

    func uploadImage(_ file: (name: String, data: Data)) async {
        do {
            let env = try await API.shared.upload("/index/upload/logo",
                                                  fileData: file.data, filename: file.name)
            if env.ok {
                let path = env.data["logopath"].stringValue
                if !path.isEmpty {
                    config[pickTarget] = path
                    notice.say("上传成功")
                }
            } else {
                notice.say(env.msg.isEmpty ? "上传失败" : env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func saveConfig() async {
        saving = true
        defer { saving = false }
        do {
            let keys = ["row[app_bundle_id]", "row[short_site]", "row[app_name]",
                        "row[default_app_source_urls]", "row[app_icon_url]",
                        "row[app_launch_icon_url]", "row[group]", "row[contact_url]",
                        "row[buy_url]", "row[tutorial_url]", "row[notice]"]
            var params = keys.map { ($0, config[$0] ?? "") }
            params.append(("row[exchange]", exchange ? "true" : "false"))
            params.append(("row[whitelist]", whitelist ? "true" : "false"))
            params.append(("row[import_permissions]", importPermissions ? "true" : "false"))
            let env = try await API.shared.postForm("/sign/tool.html", params)
            if env.ok || env.msg.isEmpty {
                notice.say(env.msg.isEmpty ? "保存成功" : env.msg)
                await load()
            } else {
                notice.say(env.msg)
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func install() async {
        installing = true
        defer { installing = false }
        do {
            let env = try await API.shared.postForm("/api/ipasign", [
                ("udid", udid.trimmingCharacters(in: .whitespaces)),
                ("code", code.trimmingCharacters(in: .whitespaces)),
                ("site", effectiveShort),
                ("appid", appid),
            ])
            if env.ok {
                installURL = env.data["url"].stringValue
                zipURL = env.data["zip"].stringValue
                if appid == "0" {
                    notice.say("处理成功，正在下载证书")
                    await downloadZip()
                } else if let url = URL(string: installURL), !installURL.isEmpty {
                    _ = await UIApplication.shared.open(url)
                } else {
                    notice.say("操作完成，请继续操作")
                }
            } else {
                notice.say(env.msg.isEmpty ? "安装失败" : env.msg)
            }
        } catch {
            notice.say(error.localizedDescription)
        }
    }

    func downloadZip() async {
        guard !zipURL.isEmpty else { return }
        do {
            let full = zipURL.hasPrefix("http") ? zipURL : API.shared.base + zipURL
            let data = try await API.shared.download(full)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("certificate.zip")
            try? data.write(to: url)
            shareItems = [url]
        } catch {
            notice.say(error.localizedDescription)
        }
    }

    func queryStatus() async {
        let value = udid.isEmpty ? code : udid
        if value.isEmpty {
            notice.say("请填写 UDID 或卡密！")
            return
        }
        do {
            let env = try await API.shared.postForm("/api/ipasign/checkStatus", [
                ("value", value.trimmingCharacters(in: .whitespaces)),
                ("site", effectiveShort),
            ])
            if env.ok {
                statusRows = env.data.array
                if statusRows.isEmpty {
                    notice.say("没有查询到记录")
                }
            } else {
                notice.say(env.msg.isEmpty ? "查询失败" : env.msg)
            }
        } catch {
            notice.say(error.localizedDescription)
        }
    }
}
