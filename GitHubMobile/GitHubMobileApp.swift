import SwiftUI
import UIKit

@main
struct GitHubMobileApp: App {
    @StateObject private var app = AppModel()

    init() {
        let accent = UIColor(red: 0.275, green: 0.878, blue: 0.769, alpha: 1)
        if #available(iOS 26.0, *) {
            // 让系统底栏 / 导航栏用液态玻璃；只保留青色强调，不强制旧毛玻璃外观。
            UINavigationBar.appearance().tintColor = accent
            UITabBar.appearance().tintColor = accent
        } else {
            let background = UIColor(red: 0.035, green: 0.043, blue: 0.067, alpha: 1)
            let title = UIColor(red: 0.945, green: 0.957, blue: 0.980, alpha: 1)
            let navigation = UINavigationBarAppearance()
            navigation.configureWithTransparentBackground()
            navigation.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
            navigation.backgroundColor = background.withAlphaComponent(0.35)
            navigation.titleTextAttributes = [.foregroundColor: title]
            navigation.largeTitleTextAttributes = [.foregroundColor: title]
            UINavigationBar.appearance().standardAppearance = navigation
            UINavigationBar.appearance().scrollEdgeAppearance = navigation
            UINavigationBar.appearance().compactAppearance = navigation
            UINavigationBar.appearance().tintColor = accent

            let tab = UITabBarAppearance()
            tab.configureWithTransparentBackground()
            tab.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
            tab.backgroundColor = UIColor(red: 0.055, green: 0.067, blue: 0.098, alpha: 0.28)
            tab.stackedLayoutAppearance.normal.iconColor = UIColor(white: 0.62, alpha: 1)
            tab.stackedLayoutAppearance.normal.titleTextAttributes = [.foregroundColor: UIColor(white: 0.62, alpha: 1)]
            tab.stackedLayoutAppearance.selected.iconColor = accent
            tab.stackedLayoutAppearance.selected.titleTextAttributes = [.foregroundColor: accent]
            UITabBar.appearance().standardAppearance = tab
            UITabBar.appearance().scrollEdgeAppearance = tab
            UITabBar.appearance().tintColor = accent
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.mirrors)
                .environmentObject(app.routes)
                .preferredColorScheme(.dark)
                .tint(LanTheme.accent)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack(alignment: .top) {
            MainShell()
            if let banner = app.banner {
                Text(banner)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(LanTheme.accentInk)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(app.bannerGood ? LanTheme.accent : LanTheme.danger, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 24)
                    .padding(.top, 6)
            }
        }
        .animation(.easeOut(duration: 0.2), value: app.banner)
        .task {
            await app.refreshUser()
            await app.routes.autoConnectIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await app.routes.autoConnectIfNeeded() }
        }
    }
}

struct MainShell: View {
    var body: some View {
        TabView {
            NavigationStack {
                RepoListView()
            }
            .tabItem { Label("我的仓库", systemImage: "square.stack.3d.up") }

            NavigationStack {
                ExploreView()
            }
            .tabItem { Label("搜索", systemImage: "magnifyingglass") }

            NavigationStack {
                NotificationsView()
            }
            .tabItem { Label("通知", systemImage: "bell") }

            NavigationStack {
                SettingsView()
            }
            .tabItem { Label("设置", systemImage: "slider.horizontal.3") }
        }
    }
}
