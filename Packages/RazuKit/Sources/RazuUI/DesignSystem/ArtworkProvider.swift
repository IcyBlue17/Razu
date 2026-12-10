#if os(iOS)
import Nuke
import UIKit

/// Loads cover art. Real URLs go through Nuke's cache; `razu-demo:` URLs are drawn locally
/// so screenshots and previews work without a network or an account.
@MainActor
enum ArtworkProvider {
    static func cachedImage(for url: URL?) -> UIImage? {
        guard let url else { return nil }
        if url.scheme == DemoArtwork.scheme {
            return DemoArtwork.image(for: url)
        }
        return ImagePipeline.shared.cache.cachedImage(for: ImageRequest(url: url))?.image
    }

    static func image(for url: URL?) async -> UIImage? {
        guard let url else { return nil }
        if url.scheme == DemoArtwork.scheme {
            return DemoArtwork.image(for: url)
        }
        return try? await ImagePipeline.shared.image(for: url)
    }
}

/// A rounded cover image with a quiet placeholder, used everywhere art appears.
final class ArtworkView: UIImageView {
    private var loadTask: Task<Void, Never>?
    private(set) var url: URL?

    init(cornerRadius: CGFloat) {
        super.init(frame: .zero)
        contentMode = .scaleAspectFill
        backgroundColor = .tertiarySystemFill
        tintColor = .tertiaryLabel
        roundCorners(cornerRadius)
        accessibilityIgnoresInvertColors = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Shows the cover at `url`; `onLoad` receives the image (for palette extraction).
    func setArtwork(_ url: URL?, onLoad: ((UIImage) -> Void)? = nil) {
        guard url != self.url || image == nil else { return }
        self.url = url
        loadTask?.cancel()

        if let cached = ArtworkProvider.cachedImage(for: url) {
            image = cached
            onLoad?(cached)
            return
        }
        image = nil
        guard let url else { return }
        loadTask = Task { [weak self] in
            guard let image = await ArtworkProvider.image(for: url), !Task.isCancelled,
                  let self, self.url == url
            else { return }
            UIView.transition(with: self, duration: 0.2, options: .transitionCrossDissolve) {
                self.image = image
            }
            onLoad?(image)
        }
    }
}

/// Generated covers for demo data: soft two-colour gradients keyed by the URL.
enum DemoArtwork {
    static let scheme = "razu-demo"

    static func url(_ name: String) -> URL {
        URL(string: "\(scheme)://cover/\(name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)")!
    }

    @MainActor private static var cache: [URL: UIImage] = [:]

    @MainActor
    static func image(for url: URL) -> UIImage {
        if let cached = cache[url] {
            return cached
        }
        // FNV-1a, not Hasher: covers must look the same on every launch.
        let seed = url.absoluteString.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        let hue = CGFloat(seed % 360) / 360
        let top = UIColor(hue: hue, saturation: 0.55, brightness: 0.9, alpha: 1)
        let bottom = UIColor(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.75, brightness: 0.45, alpha: 1)
        let size = CGSize(width: 600, height: 600)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let colors = [top.cgColor, bottom.cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            let symbol = UIImage(systemName: "music.note", withConfiguration: UIImage.SymbolConfiguration(pointSize: 160, weight: .light))?
                .withTintColor(.white.withAlphaComponent(0.35), renderingMode: .alwaysOriginal)
            symbol?.draw(in: CGRect(x: 200, y: 190, width: 200, height: 220))
        }
        cache[url] = image
        return image
    }
}
#endif
