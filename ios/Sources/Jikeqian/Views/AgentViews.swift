import SwiftUI
import UniformTypeIdentifiers

// MARK: - 简易代销

struct AgentView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @State private var siteCount = 0
    @State private var sites: [AgentSite] = []
    @State private var config: [String: String] = [:]
    @State private var loading = false
    @State private var showAdd = false
    @State private var addPrefix = ""
    @State private var saving = false
    @State private var pickTarget = ""
    @State private var showPicker = false

    static let reserved = ["cert", "tool", "udid", "sign", "cloud", "cer",
                           "install", "tools", "down", "developer", "dumpapp",
                           "apple", "shop", "admin"]

    var body: some View {
        NavigationStack {
            Form {
                Section("我的代理站点") {
                    LabeledContent("站点数量", value: "\(siteCount) 个")
                    ForEach(sites) { site in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(site.name.isEmpty ? site.prefix : site.name).bold()
                                Text("\(site.prefix).diannaozy.top")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                Task { await deleteSite(site) }
                            } label: {
                                Image(systemName: "trash")
                            }
                        }
                    }
                    Button {
                        showAdd = true
                    } label: {
                        Label("添加站点", systemImage: "plus.circle.fill")
                    }
                }

                if siteCount > 0 {
                    Section("站点配置") {
                        configField("站点标题", "row[sitename]")
                        Picker("主题风格", selection: binding("row[theme]")) {
                            ForEach(1...11, id: \.self) { i in
                                Text("模板\(i)").tag("\(i)")
                            }
                        }
                        configField("字体颜色", "row[font_color]")
                        configField("按钮颜色", "row[btn_color]")
                        configField("背景颜色", "row[background_color]")
                        configField("透明度", "row[toumingdu]")
                        HStack {
                            configField("站点图标 URL", "row[icon_url]")
                            Button("上传") { pickTarget = "row[icon_url]"; showPicker = true }
                        }
                        HStack {
                            configField("背景图片 URL", "row[background_url]")
                            Button("上传") { pickTarget = "row[background_url]"; showPicker = true }
                        }
                        configField("购买链接", "row[buy_url]")
                        configField("常见问题", "row[question_url]")
                        configField("联系客服", "row[contact_url]")
                        VStack(alignment: .leading) {
                            Text("站点公告").font(.footnote).foregroundColor(.secondary)
                            TextEditor(text: binding("row[notice]"))
                                .frame(minHeight: 70)
                        }
                        VStack(alignment: .leading) {
                            Text("底部 HTML").font(.footnote).foregroundColor(.secondary)
                            TextEditor(text: binding("row[bottom_html]"))
                                .frame(minHeight: 70)
                                .font(.caption.monospaced())
                        }
                        Button {
                            Task { await saveConfig() }
                        } label: {
                            if saving { ProgressView() } else { Text("保存设置").bold() }
                        }
                        .disabled(saving)
                    }
                } else {
                    Section {
                        Text("还没有代理站点。添加站点后可配置站点标题、主题、公告等，并开通贴牌管理。")
                            .font(.footnote).foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("简易代销")
            .refreshable { await load() }
            .task { await load() }
            .noticeAlert(notice)
            .alert("添加站点", isPresented: $showAdd) {
                TextField("子域名前缀（4-8位）", text: $addPrefix)
                    .textInputAutocapitalization(.never)
                Button("取消", role: .cancel) {}
                Button("添加") { Task { await addSite() } }
            } message: {
                Text("站点域名为 {前缀}.diannaozy.top")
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
    }

    func binding(_ key: String) -> Binding<String> {
        Binding(get: { config[key] ?? "" },
                set: { config[key] = $0 })
    }

    func configField(_ title: String, _ key: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title, text: binding(key))
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
    }

    func load() async {
        if loading { return }
        loading = true
        defer { loading = false }
        do {
            let html = try await API.shared.getHTML("/config/agent.html")
            if let c = HTML.firstMatch("id=\"site-count\"[^>]*>(\\d+)<", in: html) {
                siteCount = Int(c) ?? 0
            }
            sites = AgentView.parseSites(html)
            if siteCount == 0 { siteCount = sites.count }
            config = AgentView.parseConfig(html)
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    static func parseSites(_ html: String) -> [AgentSite] {
        var result: [AgentSite] = []
        // 站点块里通常有 {prefix}.diannaozy.top 与删除 id
        for m in HTML.allMatches("([a-z0-9-]{4,8})\\.diannaozy\\.top", in: html) {
            let prefix = m[1]
            if prefix == "dev" { continue }
            if result.contains(where: { $0.prefix == prefix }) { continue }
            result.append(AgentSite(id: prefix, prefix: prefix, name: ""))
        }
        return result
    }

    static func parseConfig(_ html: String) -> [String: String] {
        var cfg: [String: String] = [:]
        let keys = ["row[site]", "row[sitename]", "row[theme]", "row[font_color]",
                    "row[btn_color]", "row[background_color]", "row[toumingdu]",
                    "row[icon_url]", "row[background_url]", "row[domain_url]",
                    "row[buy_url]", "row[question_url]", "row[contact_url]"]
        for key in keys {
            let esc = NSRegularExpression.escapedPattern(for: key)
            if let v = HTML.firstMatch("name=\"\(esc)\"[^>]*value=\"([^\"]*)\"", in: html)
                ?? HTML.firstMatch("value=\"([^\"]*)\"[^>]*name=\"\(esc)\"", in: html) {
                cfg[key] = HTML.decodeEntities(v)
            }
        }
        // theme 可能是 select 选中项
        if cfg["row[theme]"] == nil || cfg["row[theme]"]!.isEmpty {
            if let block = HTML.firstMatch("name=\"row\\[theme\\]\"[^>]*>(.*?)</select>", in: html),
               let sel = HTML.firstMatch("value=\"(\\d+)\"[^>]*selected", in: block)
                ?? HTML.firstMatch("selected[^>]*value=\"(\\d+)\"", in: block) {
                cfg["row[theme]"] = sel
            }
        }
        for key in ["row[notice]", "row[bottom_html]"] {
            let esc = NSRegularExpression.escapedPattern(for: key)
            if let v = HTML.firstMatch("name=\"\(esc)\"[^>]*>(.*?)</textarea>", in: html) {
                cfg[key] = HTML.decodeEntities(v)
            }
        }
        return cfg
    }

    func addSite() async {
        let prefix = addPrefix.trimmingCharacters(in: .whitespaces).lowercased()
        guard prefix.count >= 4 && prefix.count <= 8 else {
            notice.say("子域名前缀需 4-8 位"); return
        }
        if AgentView.reserved.contains(prefix) {
            notice.say("该前缀为保留词，不能使用"); return
        }
        do {
            let env = try await API.shared.postForm("/config/agent", [
                ("act", "add"), ("site", prefix),
            ])
            notice.say(env.msg.isEmpty ? (env.ok ? "站点已添加" : "添加失败") : env.msg)
            if env.ok {
                addPrefix = ""
                await load()
            }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func deleteSite(_ site: AgentSite) async {
        do {
            let env = try await API.shared.postForm("/config/agent", [
                ("act", "delete"), ("id", site.id),
            ])
            notice.say(env.msg.isEmpty ? (env.ok ? "站点已删除" : "删除失败") : env.msg)
            if env.ok { await load() }
        } catch {
            store.handleAuthError(error)
            notice.say(error.localizedDescription)
        }
    }

    func uploadImage(_ file: (name: String, data: Data)) async {
        do {
            let env = try await API.shared.upload("/index/upload/logo",
                                                  fileData: file.data, filename: file.name)
            if env.ok {
                let path = env.data["logopath"].stringValue
                if !path.isEmpty {
                    config[pickTarget] = path.hasPrefix("http")
                        ? path : API.shared.base + path
                    notice.say("图片已上传")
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
            let keys = ["row[site]", "row[sitename]", "row[theme]", "row[font_color]",
                        "row[btn_color]", "row[background_color]", "row[toumingdu]",
                        "row[icon_url]", "row[background_url]", "row[domain_url]",
                        "row[buy_url]", "row[question_url]", "row[contact_url]",
                        "row[notice]", "row[bottom_html]"]
            let params = keys.map { ($0, config[$0] ?? "") }
            let env = try await API.shared.postForm("/config/agent.html", params)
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
}

// MARK: - 贴牌管理

struct ToolView: View {
    @EnvironmentObject private var store: Store
    @State private var siteCount: Int? = nil
    @State private var showWeb = false

    var body: some View {
        Group {
            if siteCount == nil {
                ProgressView()
            } else if siteCount == 0 {
                VStack(spacing: 14) {
                    Image(systemName: "paintbrush.fill")
                        .font(.system(size: 40)).foregroundColor(.secondary)
                    Text("贴牌管理需要先有代理站点")
                        .bold()
                    Text("站内规则：没有代理站点时打开贴牌页会跳到简易代销页。请先在「分销」里添加站点，再回来配置贴牌签名工具（仅支持全能签和 ESign）。")
                        .font(.footnote).foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            } else {
                VStack(spacing: 14) {
                    Text("贴牌签名工具配置")
                        .bold()
                    Text("配置应用名称、图标、启动页、背景图、站点短链接、公告、客服和下载页模板（模板 1-5）。")
                        .font(.footnote).foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Button("打开贴牌配置") { showWeb = true }
                        .buttonStyle(.borderedProminent)
                }
                .padding()
            }
        }
        .navigationTitle("贴牌管理")
        .task { await load() }
        .sheet(isPresented: $showWeb) {
            WebSheet(title: "贴牌管理",
                     urlString: API.shared.base + "/sign/tool.html")
        }
    }

    func load() async {
        do {
            let html = try await API.shared.getHTML("/config/agent.html")
            if let c = HTML.firstMatch("id=\"site-count\"[^>]*>(\\d+)<", in: html) {
                siteCount = Int(c) ?? 0
            } else {
                siteCount = AgentView.parseSites(html).count
            }
        } catch {
            store.handleAuthError(error)
            siteCount = 0
        }
    }
}
