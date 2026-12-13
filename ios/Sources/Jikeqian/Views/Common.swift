import SwiftUI
import WebKit
import UniformTypeIdentifiers

// MARK: - 提示状态

@MainActor
final class Notice: ObservableObject {
    @Published var text: String = ""
    @Published var show: Bool = false
    func say(_ s: String) {
        text = s
        show = true
    }
}

extension View {
    func noticeAlert(_ notice: Notice) -> some View {
        alert("提示", isPresented: Binding(get: { notice.show },
                                          set: { notice.show = $0 })) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(notice.text)
        }
    }
}

// MARK: - 内嵌网页（支付页/贴牌页兜底，带登录 Cookie）

struct WebSheet: View {
    let title: String
    let urlString: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CookieWebView(urlString: urlString)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { dismiss() }
                    }
                }
        }
    }
}

struct CookieWebView: UIViewRepresentable {
    let urlString: String

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let store = config.websiteDataStore.httpCookieStore
        if let cookies = HTTPCookieStorage.shared.cookies {
            for c in cookies where c.domain.contains("diannaozy") {
                store.setCookie(c)
            }
        }
        let web = WKWebView(frame: .zero, configuration: config)
        if let url = URL(string: urlString) {
            // 等 cookie 写入后再加载
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                web.load(URLRequest(url: url))
            }
        }
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

// MARK: - 分享

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - 文件读取

enum PickedFile {
    static func read(_ url: URL) -> (name: String, data: Data)? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (url.lastPathComponent, data)
    }
}

// MARK: - 小组件

struct StatCard: View {
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.title3.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }
}

struct EmptyHint: View {
    let text: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray").font(.largeTitle).foregroundColor(.secondary)
            Text(text).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

func copyToPasteboard(_ s: String) {
    UIPasteboard.general.string = s
}
