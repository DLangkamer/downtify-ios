import SwiftUI

struct RootView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        Group {
            if app.client == nil {
                ConnectView()
            } else {
                MainTabs()
            }
        }
        .overlay(alignment: .top) { BannerView() }
        .animation(.easeInOut, value: app.client == nil)
    }
}

struct MainTabs: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        TabView(selection: $app.selectedTab) {
            HomeView()
                .tabItem { Label("Início", systemImage: "house") }
                .tag(0)
            LibraryView()
                .tabItem { Label("Biblioteca", systemImage: "music.note.house") }
                .tag(1)
            SearchView()
                .tabItem { Label("Buscar", systemImage: "magnifyingglass") }
                .badge(app.activeJobCount)
                .tag(2)
            DiscoverView()
                .tabItem { Label("Descobrir", systemImage: "sparkles") }
                .tag(3)
            SettingsView()
                .tabItem { Label("Ajustes", systemImage: "gearshape") }
                .tag(4)
        }
    }
}

struct BannerView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        if let text = app.banner {
            HStack(spacing: 10) {
                Text(text).font(.footnote).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Button { app.banner = nil } label: { Image(systemName: "xmark").font(.footnote.bold()) }
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .transition(.move(edge: .top).combined(with: .opacity))
            .task(id: text) {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if app.banner == text { withAnimation { app.banner = nil } }
            }
        }
    }
}
