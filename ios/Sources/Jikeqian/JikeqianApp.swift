import SwiftUI

@main
struct JikeqianApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .task { await store.checkSession() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Group {
            if store.loggedIn == nil {
                VStack(spacing: 16) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 48))
                        .foregroundColor(.accentColor)
                    Text("极客签").font(.largeTitle.bold())
                    ProgressView()
                }
            } else if store.loggedIn == true {
                MainTabView()
            } else {
                AuthView()
            }
        }
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("首页", systemImage: "house.fill") }
            DeviceView()
                .tabItem { Label("设备", systemImage: "iphone") }
            SignView()
                .tabItem { Label("应用", systemImage: "square.grid.2x2.fill") }
            AgentView()
                .tabItem { Label("分销", systemImage: "person.2.fill") }
            TicketView()
                .tabItem { Label("工单", systemImage: "envelope.fill") }
            ProfileView()
                .tabItem { Label("我的", systemImage: "person.crop.circle.fill") }
        }
    }
}
