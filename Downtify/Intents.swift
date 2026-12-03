import AppIntents

/// Playlist escolhida num comando de voz ("Tocar Trip-hop no Downtify").
struct PlaylistEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Playlist")
    static var defaultQuery = PlaylistEntityQuery()

    var id: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

struct PlaylistEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [PlaylistEntity] {
        identifiers.map { PlaylistEntity(id: $0) }
    }

    func suggestedEntities() async throws -> [PlaylistEntity] {
        await MainActor.run { AppState.shared.playlists.filter { !$0.liked }.map { PlaylistEntity(id: $0.name) } }
    }
}

struct PlayLikedIntent: AppIntent {
    static var title: LocalizedStringResource = "Tocar curtidas"
    static var description = IntentDescription("Toca suas músicas curtidas em ordem aleatória.")
    static var openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        let app = AppState.shared
        app.player.playShuffled(app.tracks(for: app.likedIds))
        return .result()
    }
}

struct ShuffleLibraryIntent: AppIntent {
    static var title: LocalizedStringResource = "Tocar tudo em aleatório"
    static var description = IntentDescription("Toca toda a biblioteca em ordem aleatória.")
    static var openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        let app = AppState.shared
        app.player.playShuffled(app.tracks(for: app.sortedTrackIds))
        return .result()
    }
}

struct PlayPlaylistIntent: AppIntent {
    static var title: LocalizedStringResource = "Tocar playlist"
    static var description = IntentDescription("Toca uma playlist do Downtify.")
    static var openAppWhenRun = true

    @Parameter(title: "Playlist") var playlist: PlaylistEntity

    @MainActor func perform() async throws -> some IntentResult {
        let app = AppState.shared
        let ids = app.playlists.first { $0.name == playlist.id }?.trackIds ?? []
        app.player.play(app.tracks(for: ids))
        return .result()
    }
}

struct PlayRecentIntent: AppIntent {
    static var title: LocalizedStringResource = "Tocar o que ouvi por último"
    static var openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        let app = AppState.shared
        app.player.play(app.tracks(for: app.recentlyPlayed))
        return .result()
    }
}

struct DowntifyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayLikedIntent(),
                    phrases: ["Tocar minhas curtidas no \(.applicationName)", "Tocar curtidas no \(.applicationName)"],
                    shortTitle: "Curtidas", systemImageName: "heart.fill")
        AppShortcut(intent: ShuffleLibraryIntent(),
                    phrases: ["Tocar aleatório no \(.applicationName)", "Tocar tudo no \(.applicationName)"],
                    shortTitle: "Aleatório", systemImageName: "shuffle")
        AppShortcut(intent: PlayPlaylistIntent(),
                    phrases: ["Tocar playlist \(\.$playlist) no \(.applicationName)", "Tocar \(\.$playlist) no \(.applicationName)"],
                    shortTitle: "Playlist", systemImageName: "music.note.list")
        AppShortcut(intent: PlayRecentIntent(),
                    phrases: ["Continuar ouvindo no \(.applicationName)"],
                    shortTitle: "Continuar", systemImageName: "play.fill")
    }
}
