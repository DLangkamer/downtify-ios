import UIKit
import CarPlay
import Combine

/// Monta e mantém os templates do CarPlay: Início, Playlists, Biblioteca e Curtidas + "Tocando agora".
@MainActor
final class CarPlayController: NSObject {
    private let app: AppState
    private let interface: CPInterfaceController
    private var cancellable: AnyCancellable?
    private var tabBar: CPTabBarTemplate?
    private var lastSignature = ""
    private let maxItems = 100

    init(app: AppState, interface: CPInterfaceController) {
        self.app = app
        self.interface = interface
        super.init()
    }

    func start() {
        let root = buildRoot()
        lastSignature = signature()
        interface.setRootTemplate(root, animated: false, completion: nil)

        let nowPlaying = CPNowPlayingTemplate.shared
        nowPlaying.isUpNextButtonEnabled = true
        nowPlaying.upNextTitle = "A seguir"
        nowPlaying.add(self)

        // Reconstrói as listas quando a biblioteca mudar (com folga para não piscar).
        cancellable = app.objectWillChange
            .debounce(for: .seconds(1.5), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in self?.refreshIfNeeded() }
            }
    }

    func stop() {
        cancellable = nil
        CPNowPlayingTemplate.shared.remove(self)
    }

    // MARK: - Estrutura

    private func signature() -> String {
        "\(app.client != nil)|\(app.sortedTrackIds.count)|\(app.playlists.count)|\(app.likedIds.count)|\(app.recentlyPlayed.count)|\(app.recentlyAddedIds.count)"
    }

    private func refreshIfNeeded() {
        let sig = signature()
        guard sig != lastSignature else { return }
        lastSignature = sig
        let root = buildRoot()
        interface.setRootTemplate(root, animated: false, completion: nil)
    }

    private func buildRoot() -> CPTemplate {
        guard app.client != nil else {
            let item = CPListItem(text: "Abra o app no iPhone", detailText: "Conecte-se ao servidor Downtify para usar o CarPlay.")
            let list = CPListTemplate(title: "Downtify", sections: [CPListSection(items: [item])])
            return list
        }
        let tabs = CPTabBarTemplate(templates: [homeTemplate(), playlistsTemplate(), libraryTemplate(), likedTemplate()])
        tabBar = tabs
        return tabs
    }

    private func homeTemplate() -> CPListTemplate {
        var sections: [CPListSection] = []
        let recent = app.tracks(for: app.recentlyPlayed)
        if !recent.isEmpty {
            sections.append(CPListSection(items: trackItems(Array(recent.prefix(20))), header: "Tocadas recentemente", sectionIndexTitle: nil))
        }
        let added = app.tracks(for: app.recentlyAddedIds)
        if !added.isEmpty {
            sections.append(CPListSection(items: trackItems(Array(added.prefix(20))), header: "Adicionadas recentemente", sectionIndexTitle: nil))
        }
        if sections.isEmpty {
            sections = [CPListSection(items: [CPListItem(text: "Nada por aqui ainda", detailText: "Toque algo no iPhone ou peça downloads.")])]
        }
        let t = CPListTemplate(title: "Início", sections: sections)
        t.tabImage = UIImage(systemName: "house.fill") ?? UIImage()
        return t
    }

    private func playlistsTemplate() -> CPListTemplate {
        let lists = app.playlists.filter { !$0.liked }
        let items: [CPListItem] = lists.prefix(maxItems).map { p in
            let item = CPListItem(text: p.name, detailText: "\(p.count) faixas")
            item.accessoryType = .disclosureIndicator
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    self?.pushTracks(title: p.name, ids: p.trackIds)
                    completion()
                }
            }
            return item
        }
        let section = CPListSection(items: items.isEmpty ? [CPListItem(text: "Nenhuma playlist", detailText: nil)] : items)
        let t = CPListTemplate(title: "Playlists", sections: [section])
        t.tabImage = UIImage(systemName: "music.note.list") ?? UIImage()
        return t
    }

    private func libraryTemplate() -> CPListTemplate {
        let albums = app.albums.prefix(maxItems).map { a -> CPListItem in
            let item = CPListItem(text: a.name, detailText: a.artist)
            item.accessoryType = .disclosureIndicator
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    guard let self else { completion(); return }
                    let ids = a.trackIds.sorted { (self.app.tracks[$0]?.trackNumber ?? 0) < (self.app.tracks[$1]?.trackNumber ?? 0) }
                    self.pushTracks(title: a.name, ids: ids)
                    completion()
                }
            }
            return item
        }
        let artists = app.artists.prefix(maxItems).map { a -> CPListItem in
            let item = CPListItem(text: a.name, detailText: "\(a.trackIds.count) faixas")
            item.accessoryType = .disclosureIndicator
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    self?.pushTracks(title: a.name, ids: a.trackIds)
                    completion()
                }
            }
            return item
        }
        var sections: [CPListSection] = []
        let all = CPListItem(text: "Todas as músicas", detailText: "\(app.sortedTrackIds.count) faixas")
        all.accessoryType = .disclosureIndicator
        all.handler = { [weak self] _, completion in
            Task { @MainActor in
                guard let self else { completion(); return }
                self.pushTracks(title: "Músicas", ids: self.app.sortedTrackIds)
                completion()
            }
        }
        sections.append(CPListSection(items: [all]))
        if !albums.isEmpty { sections.append(CPListSection(items: albums, header: "Álbuns", sectionIndexTitle: nil)) }
        if !artists.isEmpty { sections.append(CPListSection(items: artists, header: "Artistas", sectionIndexTitle: nil)) }
        let t = CPListTemplate(title: "Biblioteca", sections: sections)
        t.tabImage = UIImage(systemName: "books.vertical.fill") ?? UIImage()
        return t
    }

    private func likedTemplate() -> CPListTemplate {
        let tracks = app.tracks(for: app.likedIds)
        var items: [CPListItem] = []
        if !tracks.isEmpty {
            items.append(shuffleItem(tracks))
            items += trackItems(Array(tracks.prefix(maxItems)), queue: tracks)
        } else {
            items = [CPListItem(text: "Nenhuma música curtida", detailText: nil)]
        }
        let t = CPListTemplate(title: "Curtidas", sections: [CPListSection(items: items)])
        t.tabImage = UIImage(systemName: "heart.fill") ?? UIImage()
        return t
    }

    // MARK: - Listas de faixas

    private func pushTracks(title: String, ids: [String]) {
        let tracks = app.tracks(for: ids)
        var items: [CPListItem] = []
        if !tracks.isEmpty { items.append(shuffleItem(tracks)) }
        items += trackItems(Array(tracks.prefix(maxItems)), queue: tracks)
        if items.isEmpty { items = [CPListItem(text: "Sem faixas", detailText: nil)] }
        let template = CPListTemplate(title: title, sections: [CPListSection(items: items)])
        interface.pushTemplate(template, animated: true, completion: nil)
    }

    private func shuffleItem(_ tracks: [Track]) -> CPListItem {
        let item = CPListItem(text: "Tocar aleatório", detailText: "\(tracks.count) faixas")
        item.setImage(UIImage(systemName: "shuffle"))
        item.handler = { [weak self] _, completion in
            Task { @MainActor in
                self?.app.player.playShuffled(tracks)
                self?.showNowPlaying()
                completion()
            }
        }
        return item
    }

    /// `queue`: fila completa usada ao tocar (padrão: as próprias faixas listadas).
    private func trackItems(_ tracks: [Track], queue: [Track]? = nil) -> [CPListItem] {
        let full = queue ?? tracks
        return tracks.map { t in
            let item = CPListItem(text: t.title, detailText: t.artist)
            item.isPlaying = app.player.current?.id == t.id
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    guard let self else { completion(); return }
                    let start = full.firstIndex { $0.id == t.id } ?? 0
                    self.app.player.play(full, startAt: start)
                    self.showNowPlaying()
                    completion()
                }
            }
            // Capa carregada depois, para não atrasar a abertura da lista.
            if t.hasCover {
                Task { @MainActor in
                    if let img = await self.app.loadImage(trackId: t.id, size: 150) { item.setImage(img) }
                }
            }
            return item
        }
    }

    private func showNowPlaying() {
        let now = CPNowPlayingTemplate.shared
        if interface.topTemplate === now { return }
        if interface.templates.contains(where: { $0 === now }) {
            interface.pop(to: now, animated: true, completion: nil)
        } else {
            interface.pushTemplate(now, animated: true, completion: nil)
        }
    }
}

// MARK: - Tela "Tocando agora": botão "A seguir"

extension CarPlayController: CPNowPlayingTemplateObserver {
    nonisolated func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        Task { @MainActor in
            let player = app.player
            let start = player.index + 1
            let upcoming = start < player.queue.count ? Array(start..<player.queue.count) : []
            let items: [CPListItem] = upcoming.prefix(50).map { i in
                let t = player.queue[i]
                let item = CPListItem(text: t.title, detailText: t.artist)
                item.handler = { _, completion in
                    Task { @MainActor in
                        player.jump(to: i)
                        self.interface.popTemplate(animated: true, completion: nil)
                        completion()
                    }
                }
                return item
            }
            let rows = items.isEmpty ? [CPListItem(text: "Nada na fila", detailText: nil)] : items
            let list = CPListTemplate(title: "A seguir", sections: [CPListSection(items: rows)])
            interface.pushTemplate(list, animated: true, completion: nil)
        }
    }

    nonisolated func nowPlayingTemplateAlbumArtistButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {}
}
