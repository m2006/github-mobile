import SwiftUI
import UIKit

@main
struct GitHubMobileApp: App {
    @StateObject private var app = AppModel()

    init() {
        let accent = UIColor(LanTheme.accent)
        UINavigationBar.appearance().tintColor = accent
        UITabBar.appearance().tintColor = accent
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.mirrors)
                .environmentObject(app.routes)
                .preferredColorScheme(app.appearance.colorScheme)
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
                HStack(spacing: 8) {
                    Image(systemName: app.bannerGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(app.bannerGood ? LanTheme.success : LanTheme.danger)
                    Text(banner)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(LanTheme.text)
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(LanTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(LanTheme.stroke, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityAddTraits(.isStaticText)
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
            .tabItem { Label("仓库", systemImage: "folder") }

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
            .tabItem { Label("设置", systemImage: "gearshape") }
        }
    }
}
