import SwiftUI
import UIKit

@main
struct GitHubMobileApp: App {
    @StateObject private var app = AppModel()

    init() {
        let background = UIColor(red: 0.035, green: 0.043, blue: 0.067, alpha: 1)
        let title = UIColor(red: 0.945, green: 0.957, blue: 0.980, alpha: 1)
        let accent = UIColor(red: 0.275, green: 0.878, blue: 0.769, alpha: 1)
        let navigation = UINavigationBarAppearance()
        navigation.configureWithOpaqueBackground()
        navigation.backgroundColor = background
        navigation.titleTextAttributes = [.foregroundColor: title]
        navigation.largeTitleTextAttributes = [.foregroundColor: title]
        UINavigationBar.appearance().standardAppearance = navigation
        UINavigationBar.appearance().scrollEdgeAppearance = navigation
        UINavigationBar.appearance().compactAppearance = navigation
        UINavigationBar.appearance().tintColor = accent

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = UIColor(red: 0.055, green: 0.067, blue: 0.098, alpha: 1)
        tab.stackedLayoutAppearance.normal.iconColor = UIColor(white: 0.62, alpha: 1)
        tab.stackedLayoutAppearance.normal.titleTextAttributes = [.foregroundColor: UIColor(white: 0.62, alpha: 1)]
        tab.stackedLayoutAppearance.selected.iconColor = accent
        tab.stackedLayoutAppearance.selected.titleTextAttributes = [.foregroundColor: accent]
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.mirrors)
                .preferredColorScheme(.dark)
                .tint(LanTheme.accent)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        ZStack(alignment: .top) {
            if app.tokenSaved {
                MainShell()
            } else {
                LoginView()
            }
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
        }
    }
}

struct MainShell: View {
    var body: some View {
        TabView {
            NavigationStack {
                RepoListView(source: .mine)
            }
            .tabItem { Label("仓库", systemImage: "square.stack.3d.up") }

            NavigationStack {
                RepoListView(source: .starred)
            }
            .tabItem { Label("星标", systemImage: "star") }

            NavigationStack {
                SettingsView()
            }
            .tabItem { Label("设置", systemImage: "slider.horizontal.3") }
        }
    }
}
