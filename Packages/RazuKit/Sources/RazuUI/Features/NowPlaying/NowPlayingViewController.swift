#if os(iOS)
import RazuCore
import RazuLibrary
import RazuPlayback
import UIKit

/// Now Playing (spec §3): the cover over the top half on a cover-coloured background, then
/// swipe up for the segments (歌词 / 队列 / 音频 / 信息). Always dark, like the system player.
///
/// `viewWillLayoutSubviews` reads the observable player, so UIKit's observation tracking
/// refreshes the screen when the song or state changes; a light ticker moves the scrubber.
final class NowPlayingViewController: UIViewController {
    enum Mode { case cover, segments }

    enum Segment: Int, CaseIterable {
        case lyrics, queue, audio, info

        var title: String {
            switch self {
            case .lyrics: "歌词"
            case .queue: "队列"
            case .audio: "音频"
            case .info: "信息"
            }
        }
    }

    private let context: AppContext
    private var player: PlayerController {
        context.player
    }

    private(set) var mode = Mode.cover

    // Cover mode
    private let background = AmbientBackgroundView()
    private let cover = ArtworkView(cornerRadius: 0)
    private let coverFade = CAGradientLayer()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let likeButton = UIButton(type: .system)
    private let lyricLine = UILabel()
    private let nextLyricLine = UILabel()
    private let progress = ProgressControl()
    private lazy var transport = TransportView(player: player)
    private lazy var bottomBar = NowPlayingBottomBar(
        onLyrics: { [weak self] in self?.setMode(.segments, segment: .lyrics) },
        onQueue: { [weak self] in self?.setMode(.segments, segment: .queue) }
    )
    private let coverMode = UIView()

    // Segments mode
    private let segmentsMode = UIView()
    private let compactHeader = UIStackView()
    private let compactArtwork = ArtworkView(cornerRadius: Theme.Radius.miniArtwork)
    private let compactTitle = UILabel()
    private let compactArtist = UILabel()
    private lazy var compactPlay = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in self?.player.togglePlayPause() })
    private let segmentedControl = UISegmentedControl(items: Segment.allCases.map(\.title))
    private let pageContainer = UIView()
    private let lyrics = LyricsViewController()
    private lazy var queue = QueueViewController(player: player)
    private let audio = AudioPanelViewController()
    private var info: UIViewController?

    private var shownTrack: QueueItem.ID?
    private var accent = UIColor.white
    private var isLiked = false
    private var ticker: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?

    init(context: AppContext) {
        self.context = context
        super.init(nibName: nil, bundle: nil)
        overrideUserInterfaceStyle = .dark
        modalPresentationCapturesStatusBarAppearance = true
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        .lightContent
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.addSubview(background)
        background.pinEdges(to: view)
        buildCoverMode()
        buildSegmentsMode()
        lyrics.onSeek = { [weak self] time in self?.player.seek(to: time) }
        lyrics.isLarge = context.preferences.lyricsLarge
        progress.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            player.seek(to: progress.scrubbedTime)
        }, for: .valueChanged)

        let swipeUp = UISwipeGestureRecognizer(target: self, action: #selector(swipedUp))
        swipeUp.direction = .up
        coverMode.addGestureRecognizer(swipeUp)
        // Only the compact header pulls back to the cover, so lyric scrolling and queue
        // reordering never fight the page gesture.
        let swipeDown = UISwipeGestureRecognizer(target: self, action: #selector(swipedDown))
        swipeDown.direction = .down
        compactHeader.addGestureRecognizer(swipeDown)
        applyMode(animated: false)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        coverFade.frame = cover.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        ticker?.cancel()
    }

    // MARK: Building

    private func buildCoverMode() {
        cover.backgroundColor = .clear
        coverFade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        coverFade.locations = [0, 0.7, 1]
        cover.layer.mask = coverFade

        titleLabel.font = .preferred(.title2, weight: .bold)
        titleLabel.textColor = .white
        artistLabel.font = .preferredFont(forTextStyle: .title3)
        artistLabel.textColor = UIColor.white.withAlphaComponent(0.65)
        for label in [titleLabel, artistLabel] {
            label.adjustsFontForContentSizeCategory = true
            label.maximumContentSizeCategory = .accessibilityLarge
        }
        var like = UIButton.Configuration.plain()
        like.preferredSymbolConfigurationForImage = .init(pointSize: 22, weight: .medium)
        like.baseForegroundColor = .white
        likeButton.configuration = like
        likeButton.addAction(UIAction { [weak self] _ in self?.toggleLike() }, for: .primaryActionTriggered)
        likeButton.setContentHuggingPriority(.required, for: .horizontal)

        lyricLine.font = .preferred(.headline, weight: .semibold)
        lyricLine.textColor = .white
        nextLyricLine.font = .preferredFont(forTextStyle: .subheadline)
        nextLyricLine.textColor = UIColor.white.withAlphaComponent(0.45)
        let lyricPreview = UIStackView(arrangedSubviews: [lyricLine, nextLyricLine])
        lyricPreview.axis = .vertical
        lyricPreview.spacing = 2
        lyricPreview.isUserInteractionEnabled = true
        lyricPreview.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(swipedUp)))

        let titles = UIStackView(arrangedSubviews: [titleLabel, artistLabel])
        titles.axis = .vertical
        let titleRow = UIStackView(arrangedSubviews: [titles, likeButton])
        titleRow.alignment = .center

        let controls = UIStackView(arrangedSubviews: [titleRow, lyricPreview, progress, transport, bottomBar])
        controls.axis = .vertical
        controls.spacing = Theme.Spacing.large
        controls.setCustomSpacing(Theme.Spacing.medium, after: titleRow)

        // A grabber, matching the pull-down dismissal; tapping it closes too.
        let close = UIButton(type: .custom, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let grabber = UIView()
        grabber.backgroundColor = UIColor.white.withAlphaComponent(0.55)
        grabber.layer.cornerRadius = 2.5
        grabber.isUserInteractionEnabled = false
        grabber.translatesAutoresizingMaskIntoConstraints = false
        close.addSubview(grabber)
        NSLayoutConstraint.activate([
            grabber.widthAnchor.constraint(equalToConstant: 36),
            grabber.heightAnchor.constraint(equalToConstant: 5),
            grabber.centerXAnchor.constraint(equalTo: close.centerXAnchor),
            grabber.centerYAnchor.constraint(equalTo: close.centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: 80),
            close.heightAnchor.constraint(equalToConstant: 28),
        ])
        close.accessibilityLabel = "关闭"

        view.addSubview(coverMode)
        coverMode.pinEdges(to: view)
        for subview in [cover, controls, close] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            coverMode.addSubview(subview)
        }
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            cover.topAnchor.constraint(equalTo: coverMode.topAnchor),
            cover.leadingAnchor.constraint(equalTo: coverMode.leadingAnchor),
            cover.trailingAnchor.constraint(equalTo: coverMode.trailingAnchor),
            // The cover reaches down until its fade meets the title: no empty band between.
            cover.heightAnchor.constraint(greaterThanOrEqualTo: cover.widthAnchor),
            cover.bottomAnchor.constraint(equalTo: controls.topAnchor, constant: 72),
            close.topAnchor.constraint(equalTo: guide.topAnchor, constant: 2),
            close.centerXAnchor.constraint(equalTo: coverMode.centerXAnchor),
            controls.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 28),
            controls.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -28),
            controls.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -8),
        ])
    }

    private func buildSegmentsMode() {
        compactTitle.font = .preferred(.headline, weight: .semibold)
        compactTitle.textColor = .white
        compactArtist.font = .preferredFont(forTextStyle: .subheadline)
        compactArtist.textColor = UIColor.white.withAlphaComponent(0.65)
        var play = UIButton.Configuration.plain()
        play.preferredSymbolConfigurationForImage = .init(pointSize: 24, weight: .regular)
        play.baseForegroundColor = .white
        compactPlay.configuration = play
        compactPlay.setContentHuggingPriority(.required, for: .horizontal)

        let titles = UIStackView(arrangedSubviews: [compactTitle, compactArtist])
        titles.axis = .vertical
        let header = compactHeader
        for view in [compactArtwork, titles, compactPlay] {
            header.addArrangedSubview(view)
        }
        header.spacing = Theme.Spacing.medium
        header.alignment = .center
        header.isUserInteractionEnabled = true
        header.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(swipedDown)))

        segmentedControl.selectedSegmentIndex = 0
        segmentedControl.addAction(UIAction { [weak self] _ in
            guard let self, let segment = Segment(rawValue: segmentedControl.selectedSegmentIndex) else { return }
            show(segment)
        }, for: .valueChanged)

        view.addSubview(segmentsMode)
        segmentsMode.pinEdges(to: view)
        for subview in [header, segmentedControl, pageContainer] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            segmentsMode.addSubview(subview)
        }
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            compactArtwork.widthAnchor.constraint(equalToConstant: 52),
            compactArtwork.heightAnchor.constraint(equalToConstant: 52),
            header.topAnchor.constraint(equalTo: guide.topAnchor, constant: 12),
            header.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 20),
            header.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -12),
            segmentedControl.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 16),
            segmentedControl.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 20),
            segmentedControl.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -20),
            pageContainer.topAnchor.constraint(equalTo: segmentedControl.bottomAnchor, constant: 8),
            pageContainer.leadingAnchor.constraint(equalTo: segmentsMode.leadingAnchor),
            pageContainer.trailingAnchor.constraint(equalTo: segmentsMode.trailingAnchor),
            pageContainer.bottomAnchor.constraint(equalTo: segmentsMode.bottomAnchor),
        ])
        show(.lyrics)
    }

    // MARK: Modes

    @objc private func swipedUp() {
        setMode(.segments, segment: Segment(rawValue: segmentedControl.selectedSegmentIndex) ?? .lyrics)
    }

    @objc private func swipedDown() {
        setMode(.cover)
    }

    func setMode(_ mode: Mode, segment: Segment? = nil) {
        if let segment {
            segmentedControl.selectedSegmentIndex = segment.rawValue
            show(segment)
        }
        guard mode != self.mode else { return }
        self.mode = mode
        applyMode(animated: true)
    }

    private func applyMode(animated: Bool) {
        let isCover = mode == .cover
        let changes = { [self] in
            coverMode.alpha = isCover ? 1 : 0
            segmentsMode.alpha = isCover ? 0 : 1
            coverMode.transform = isCover ? .identity : CGAffineTransform(translationX: 0, y: -40)
            segmentsMode.transform = isCover ? CGAffineTransform(translationX: 0, y: 40) : .identity
        }
        coverMode.isUserInteractionEnabled = isCover
        segmentsMode.isUserInteractionEnabled = !isCover
        coverMode.accessibilityElementsHidden = !isCover
        segmentsMode.accessibilityElementsHidden = isCover
        if animated {
            Theme.animate(changes)
        } else {
            changes()
        }
    }

    private func show(_ segment: Segment) {
        let page: UIViewController = switch segment {
        case .lyrics: lyrics
        case .queue: queue
        case .audio: audio
        case .info: makeInfo()
        }
        for child in children where child !== page {
            child.willMove(toParent: nil)
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        guard page.parent == nil else { return }
        addChild(page)
        pageContainer.addSubview(page.view)
        page.view.pinEdges(to: pageContainer)
        page.didMove(toParent: self)
        if segment == .queue {
            queue.reload()
        }
    }

    private func makeInfo() -> UIViewController {
        if let info {
            return info
        }
        guard let current = player.queue.current else { return UIViewController() }
        let row = TrackRow(LibraryTrackAdapter.make(current))
        let controller = TrackInfoViewController(row: row, sources: [])
        controller.loadViewIfNeeded()
        controller.tableView.backgroundColor = .clear
        info = controller
        Task { [weak self, context] in
            let sources = await context.sources()
            guard let self, self.info === controller else { return }
            let refreshed = TrackInfoViewController(row: row, sources: sources)
            refreshed.loadViewIfNeeded()
            refreshed.tableView.backgroundColor = .clear
            info = refreshed
            if segmentedControl.selectedSegmentIndex == Segment.info.rawValue {
                show(.info)
            }
        }
        return controller
    }

    // MARK: Updates

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let current = player.queue.current
        let artwork = player.currentVariant?.artworkURL ?? current?.candidates.lazy.compactMap(\.artworkURL).first
        titleLabel.text = current?.track.title ?? "未在播放"
        artistLabel.text = current?.track.artist
        compactTitle.text = titleLabel.text
        compactArtist.text = artistLabel.text
        transport.update()
        let isPlaying = player.state == .playing || player.state == .loading
        compactPlay.configuration?.image = UIImage(systemName: isPlaying ? "pause.fill" : "play.fill")
        compactPlay.accessibilityLabel = isPlaying ? "暂停" : "播放"
        compactArtwork.setArtwork(artwork)
        cover.setArtwork(artwork) { [weak self] image in self?.applyPalette(from: image) }

        let variant = player.currentVariant ?? current?.candidates.first
        if current?.id != shownTrack {
            shownTrack = current?.id
            trackChanged(current, variant: variant)
        }
        queue.reload()
    }

    private func trackChanged(_ item: QueueItem?, variant: TrackVariant?) {
        info = nil
        if segmentedControl.selectedSegmentIndex == Segment.info.rawValue {
            show(.info)
        }
        loadLyrics(for: variant)
        isLiked = item?.track.isLiked ?? false
        updateLikeButton()
        if let id = item?.track.id {
            Task { [weak self, store = context.store] in
                let track = try? await store.track(id)
                self?.isLiked = track?.isLiked ?? false
                self?.updateLikeButton()
            }
        }
        Task { [weak self, context] in
            let sources = await context.sources()
            let source = sources.first { $0.id == variant?.sourceID }
            self?.audio.show(variant.map { variant in
                AudioPanelViewController.Model(
                    sourceName: source?.displayName ?? "来源",
                    format: [variant.format, variant.quality?.label].compactMap(\.self).joined(separator: " · "),
                    isSystemPlayback: source?.kind == .appleMusic
                )
            })
        }
    }

    private func loadLyrics(for variant: TrackVariant?) {
        lyricsTask?.cancel()
        lyrics.show(.loading)
        guard let variant, let provider = context.registry[variant.sourceID] as? any LyricsProviding else {
            lyrics.show(.missing)
            return
        }
        lyricsTask = Task { [weak self] in
            let result = try? await provider.lyrics(for: variant.remoteID)
            guard !Task.isCancelled else { return }
            self?.lyrics.show(result.map { LyricsViewController.Content.lyrics($0) } ?? .missing)
        }
    }

    private func tick() {
        let elapsed = player.elapsed
        progress.update(elapsed: elapsed, duration: player.duration)
        lyrics.update(time: elapsed)
        let preview = lyrics.preview(at: elapsed)
        lyricLine.text = preview.current
        nextLyricLine.text = preview.next
    }

    private func applyPalette(from image: UIImage) {
        let strength = context.preferences.coverTint
        Task { [weak self] in
            let extracted = await CoverPalette.extract(from: image)
            let palette = strength <= 0 ? CoverPalette.fallback : CoverPalette(
                colors: extracted.colors.map { $0.adjusted(brightnessCap: 1, saturationScale: strength) },
                accent: extracted.accent
            )
            self?.background.apply(palette)
            let accent = palette.accent == .tintColor || UIAccessibility.isDarkerSystemColorsEnabled ? .white : palette.accent
            self?.accent = accent
            self?.progress.setTint(accent)
            self?.updateLikeButton()
        }
    }

    // MARK: Like

    private func updateLikeButton() {
        likeButton.configuration?.image = UIImage(systemName: isLiked ? "heart.fill" : "heart")
        likeButton.configuration?.baseForegroundColor = isLiked ? accent : .white
        likeButton.accessibilityLabel = isLiked ? "取消喜欢" : "喜欢"
    }

    private func toggleLike() {
        guard let current = player.queue.current else { return }
        isLiked.toggle()
        updateLikeButton()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let liked = isLiked
        let row = TrackRow(LibraryTrackAdapter.make(current))
        Task { [context] in
            await TrackMenu.setLiked(liked, row: row, context: context, sources: [])
        }
    }
}

/// Turns a queue item back into a library-shaped track for the shared row type.
enum LibraryTrackAdapter {
    static func make(_ item: QueueItem) -> RazuLibrary.LibraryTrack {
        RazuLibrary.LibraryTrack(track: item.track, variants: item.candidates)
    }
}
#endif
