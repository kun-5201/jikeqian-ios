import SwiftUI
import UniformTypeIdentifiers

/// 证书批量导入（站内 /reseller/three 工具原生复刻）
struct BatchImportView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var notice = Notice()
    @AppStorage("importDomain") private var domain = "dev.diannaozy.top"
    @State private var token = ""
    @State private var udidText = ""
    @State private var running = false
    @State private var doneCount = 0
    @State private var totalCount = 0
    @State private var failures: [String] = []
    @State private var showPicker = false
    @State private var history: [String] = []

    var body: some View {
        Form {
            Section("导入设置") {
                TextField("API 域名", text: $domain)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("TOKEN（默认用我的 API Token）", text: $token)
                Text("逐个 UDID 调用导入接口，失败的会列在下方，可断点续传。")
                    .font(.footnote).foregroundColor(.secondary)
            }
            Section("UDID 列表（每行一个）") {
                TextEditor(text: $udidText)
                    .frame(minHeight: 140)
                    .font(.caption.monospaced())
                Button("从 TXT 文件导入") { showPicker = true }
            }
            Section {
                if running || totalCount > 0 {
                    ProgressView(value: Double(doneCount),
                                 total: Double(max(totalCount, 1))) {
                        Text("进度 \(doneCount)/\(totalCount)")
                    }
                }
                Button {
                    Task { await runImport() }
                } label: {
                    if running { Text("导入中…") } else { Text("开始导入").bold() }
                }
                .disabled(running)
                if running {
                    Button("停止", role: .destructive) { running = false }
                }
            }
            if !failures.isEmpty {
                Section("失败列表（\(failures.count)）") {
                    ForEach(failures, id: \.self) { f in
                        Text(f).font(.caption.monospaced())
                    }
                    Button("复制失败列表") {
                        copyToPasteboard(failures.joined(separator: "\n"))
                        notice.say("已复制")
                    }
                }
            }
            if !history.isEmpty {
                Section("导入历史") {
                    ForEach(history, id: \.self) { h in
                        Text(h).font(.footnote)
                    }
                }
            }
        }
        .navigationTitle("证书批量导入")
        .onAppear {
            if token.isEmpty { token = store.token }
            history = UserDefaults.standard.stringArray(forKey: "importHistory") ?? []
            // 断点续传：恢复未完成的列表
            if udidText.isEmpty,
               let saved = UserDefaults.standard.string(forKey: "importPending"),
               !saved.isEmpty {
                udidText = saved
            }
        }
        .fileImporter(isPresented: $showPicker,
                      allowedContentTypes: [.plainText, .data],
                      allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first,
               let file = PickedFile.read(url),
               let text = String(data: file.data, encoding: .utf8) {
                udidText = text
            }
        }
        .noticeAlert(notice)
    }

    func runImport() async {
        let lines = udidText.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { $0.count >= 25 }
        guard !lines.isEmpty else {
            notice.say("没有有效的 UDID（每行一个，长度至少 25）")
            return
        }
        guard !token.isEmpty else {
            notice.say("请填写 TOKEN")
            return
        }
        let cleanDomain = domain
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        running = true
        doneCount = 0
        totalCount = lines.count
        failures = []
        var success = 0
        var remaining: [String] = []
        for (i, udid) in lines.enumerated() {
            if !running {
                remaining = Array(lines[i...])
                break
            }
            do {
                let env = try await API.shared.postJSON("/reseller/three_add", [
                    "TOKEN": token,
                    "udid": udid,
                    "url": "https://\(cleanDomain)/api/Getcertificate",
                ])
                if env.ok {
                    success += 1
                } else {
                    failures.append("\(udid)  \(env.msg)")
                }
            } catch {
                failures.append("\(udid)  \(error.localizedDescription)")
            }
            doneCount = i + 1
        }
        running = false
        // 断点续传保存剩余
        UserDefaults.standard.set(remaining.joined(separator: "\n"),
                                  forKey: "importPending")
        let record = "\(Fmt.time(Int(Date().timeIntervalSince1970))) 成功 \(success)/\(lines.count)"
        history = Array(([record] + history).prefix(10))
        UserDefaults.standard.set(history, forKey: "importHistory")
        notice.say("导入完成：成功 \(success)，失败 \(failures.count)")
    }
}
