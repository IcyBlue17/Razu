#if os(iOS)
import RazuCore
import RazuLibrary
import RazuPlayback
import UIKit

/// The one menu for a song, used by long-press and the row's "⋯" button alike.
///
/// Layout follows the spec: a row of icons (play next, add to queue, like, download),
/// add to playlist, then source / album / artist / info, then share and remove.
@MainActor
struct TrackMenu {
    let row: TrackRow
    let context: AppContext
    let sources: [Source]
    /// The playlist the row is shown in, if any.
    let playlist: Playlist?
    /// Razu playlists the song can be added to.
    let ownPlaylists: [Playlist]
    weak var presenter: UIViewController?
    /// Navigation hooks supplied by the screen.
    var showAlbum: ((Track) -> Void)?
    var showArtist: ((Track) -> Void)?

    func make() -> UIMenu {
        var sections: [UIMenuElement] = [quickActions(), addToPlaylistMenu()]
        sections.append(UIMenu(options: .displayInline, children: [sourceMenu(), albumAction(), artistAction(), infoAction()]))
        sections.append(UIMenu(options: .displayInline, children: [shareAction()] + removeAction()))
        return UIMenu(children: sections)
    }

    private var quality: QualityPreference {
        context.preferences.streamingQuality
    }

    private var candidates: [TrackVariant] {
        row.candidates(sources: sources, policy: playlist?.sourcePolicy, quality: quality)
    }

    private func sourceName(_ id: Source.ID) -> String {
        sources.first { $0.id == id }?.displayName ?? "未知来源"
    }

    // MARK: Icons row

    private func quickActions() -> UIMenu {
        // Each tap makes a fresh queue item: menus outlive a single use, and queue ids must be unique.
        let makeItem = { [row, sources, playlist, quality] in
            row.queueItem(sources: sources, policy: playlist?.sourcePolicy, quality: quality)
        }
        let player = context.player
        let playNext = UIAction(title: "下一首播放", image: UIImage(systemName: "text.line.first.and.arrowtriangle.forward")) { _ in
            player.playNext([makeItem()])
        }
        let enqueue = UIAction(title: "加入队列", image: UIImage(systemName: "text.line.last.and.arrowtriangle.forward")) { _ in
            player.append([makeItem()])
        }
        let like = UIAction(
            title: row.track.isLiked ? "取消喜欢" : "喜欢",
            image: UIImage(systemName: row.track.isLiked ? "heart.fill" : "heart")
        ) { [row, context, sources] _ in
            Task { await Self.setLiked(!row.track.isLiked, row: row, context: context, sources: sources) }
        }

        let isAppleMusic = candidates.first.flatMap { variant in sources.first { $0.id == variant.sourceID } }?.kind == .appleMusic
        let download = UIAction(title: "下载", image: UIImage(systemName: "arrow.down.circle")) { [weak presenter] _ in
            presenter?.showBanner(.init(message: "下载功能即将加入"))
        }
        if isAppleMusic {
            download.attributes = .disabled
            download.subtitle = "Apple Music 歌曲由系统管理下载"
        }

        let menu = UIMenu(options: .displayInline, children: [playNext, enqueue, like, download])
        menu.preferredElementSize = .medium
        return menu
    }

    // MARK: Add to playlist

    private func addToPlaylistMenu() -> UIMenu {
        let store = context.store
        let trackID = row.track.id
        let actions = ownPlaylists.filter { $0.id != playlist?.id }.map { target in
            UIAction(title: target.name, image: UIImage(systemName: "music.note.list")) { _ in
                Task { try? await store.append([trackID], to: target.id) }
            }
        }
        let create = UIAction(title: "新建歌单…", image: UIImage(systemName: "plus")) { [weak presenter] _ in
            presenter?.promptForPlaylistName { name in
                Task {
                    guard let created = try? await store.createPlaylist(named: name) else { return }
                    try? await store.append([trackID], to: created.id)
                }
            }
        }
        return UIMenu(options: .displayInline, children: [
            UIMenu(title: "添加到歌单", image: UIImage(systemName: "text.badge.plus"), children: [create] + actions),
        ])
    }

    // MARK: Source

    /// "Play from ▸": each source's version, a search for missing ones, and whether the
    /// choice applies to this playlist only.
    private func sourceMenu() -> UIMenu {
        let current = candidates.first
        let playlistOnly = row.entry?.pinnedVariantID != nil
        let store = context.store
        let row = row

        var children: [UIMenuElement] = sources.filter(\.isEnabled).map { source in
            guard let variant = row.variants.first(where: { $0.sourceID == source.id }) else {
                let missing = UIAction(title: source.displayName, subtitle: "没有找到这首歌") { _ in }
                missing.attributes = .disabled
                return missing
            }
            let details = [variant.format, variant.quality?.label, variant.duration?.clockText].compactMap(\.self)
            let action = UIAction(
                title: source.displayName,
                subtitle: details.joined(separator: " · "),
                state: variant.id == current?.id ? .on : .off
            ) { _ in
                Task {
                    if playlistOnly, let entry = row.entry {
                        try? await store.pin(variant.id, for: entry.id)
                    } else {
                        try? await store.setPreferredVariant(variant.id, for: row.track.id)
                        if let entry = row.entry {
                            try? await store.pin(nil, for: entry.id)
                        }
                    }
                }
            }
            if !variant.availability.canPlay {
                action.attributes = .disabled
                action.subtitle = "无法播放"
            }
            return action
        }

        let search = UIAction(title: "在其他来源里搜索…", image: UIImage(systemName: "magnifyingglass")) { [weak presenter, context] _ in
            Task { await Self.findOtherVersions(of: row, context: context, presenter: presenter) }
        }
        children.append(UIMenu(options: .displayInline, children: [search]))

        if let entry = row.entry {
            let toggle = UIAction(title: "只在此歌单使用此版本", state: playlistOnly ? .on : .off) { _ in
                Task {
                    if playlistOnly {
                        try? await store.setPreferredVariant(entry.pinnedVariantID, for: row.track.id)
                        try? await store.pin(nil, for: entry.id)
                    } else if let current {
                        try? await store.pin(current.id, for: entry.id)
                    }
                }
            }
            children.append(UIMenu(options: .displayInline, children: [toggle]))
        }

        let menu = UIMenu(title: "播放来源", image: UIImage(systemName: "square.stack.3d.up"), children: children)
        menu.subtitle = current.map { sourceName($0.sourceID) } ?? "无可用来源"
        return menu
    }

    // MARK: Navigation and info

    private func albumAction() -> UIAction {
        let action = UIAction(title: "查看专辑", image: UIImage(systemName: "square.stack")) { [row, showAlbum] _ in
            showAlbum?(row.track)
        }
        if row.track.album == nil || showAlbum == nil {
            action.attributes = .disabled
        }
        return action
    }

    private func artistAction() -> UIAction {
        let action = UIAction(title: "查看艺人", image: UIImage(systemName: "music.mic")) { [row, showArtist] _ in
            showArtist?(row.track)
        }
        if showArtist == nil {
            action.attributes = .disabled
        }
        return action
    }

    private func infoAction() -> UIAction {
        UIAction(title: "歌曲信息", image: UIImage(systemName: "info.circle")) { [weak presenter, row, sources] _ in
            presenter?.present(
                UINavigationController(rootViewController: TrackInfoViewController(row: row, sources: sources)),
                animated: true
            )
        }
    }

    private func shareAction() -> UIAction {
        UIAction(title: "分享", image: UIImage(systemName: "square.and.arrow.up")) { [weak presenter, row] _ in
            let text = "\(row.track.title) - \(row.track.artist)"
            let controller = UIActivityViewController(activityItems: [text], applicationActivities: nil)
            presenter?.present(controller, animated: true)
        }
    }

    private func removeAction() -> [UIAction] {
        guard let entry = row.entry, playlist?.kind == .razu || playlist?.syncMode == .twoWay else { return [] }
        let store = context.store
        return [UIAction(title: "从歌单中移除", image: UIImage(systemName: "minus.circle"), attributes: .destructive) { _ in
            Task { try? await store.removeEntries([entry.id]) }
        }]
    }

    // MARK: Actions

    static func setLiked(_ liked: Bool, row: TrackRow, context: AppContext, sources: [Source]) async {
        try? await context.store.setLiked(liked, for: row.track.id)
        for variant in row.variants {
            guard let syncer = context.registry[variant.sourceID] as? any LikeSyncing else { continue }
            try? await syncer.setLiked(liked, remoteID: variant.remoteID)
        }
    }

    /// Searches every source that lacks this song and links matches found there.
    private static func findOtherVersions(of row: TrackRow, context: AppContext, presenter: UIViewController?) async {
        let known = Set(row.variants.map(\.sourceID))
        let matcher = TrackMatcher()
        var found = 0
        for case let searcher as any Searching in context.registry.all where !known.contains(searcher.source.id) {
            let hits = await (try? searcher.search("\(row.track.title) \(row.track.artist)", limit: 10)) ?? []
            if let best = hits.max(by: { matcher.confidence($0, against: row.track) < matcher.confidence($1, against: row.track) }),
               matcher.confidence(best, against: row.track) >= 0.75 {
                _ = try? await context.store.ingest(best, from: searcher.source.id)
                found += 1
            }
        }
        presenter?.showBanner(.init(message: found > 0 ? "找到了 \(found) 个新的版本" : "其他来源里没有找到这首歌"))
    }
}

extension UIViewController {
    func promptForPlaylistName(_ completion: @escaping (String) -> Void) {
        let alert = UIAlertController(title: "新建歌单", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "歌单名称" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "创建", style: .default) { [weak alert] _ in
            guard let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return }
            completion(name)
        })
        present(alert, animated: true)
    }
}
#endif
