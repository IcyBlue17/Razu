#if os(iOS)
import CoreImage.CIFilterBuiltins
import RazuNetEase
import UIKit

/// Shows the NetEase login QR code and polls until the user confirms on their phone.
final class NetEaseLoginViewController: UIViewController {
    private let login: NetEaseQRLogin
    private let onSignedIn: (String?) -> Void
    private let imageView = UIImageView()
    private let statusLabel = UILabel()
    private var polling: Task<Void, Never>?

    init(login: NetEaseQRLogin, onSignedIn: @escaping (String?) -> Void) {
        self.login = login
        self.onSignedIn = onSignedIn
        super.init(nibName: nil, bundle: nil)
        title = "扫码登录"
        navigationItem.largeTitleDisplayMode = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        imageView.contentMode = .scaleAspectFit
        imageView.layer.magnificationFilter = .nearest
        imageView.backgroundColor = .white
        imageView.roundCorners(Theme.Radius.card)
        imageView.accessibilityLabel = "登录二维码"
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.font = .preferredFont(forTextStyle: .body)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.textColor = .secondaryLabel
        statusLabel.text = "正在获取二维码…"

        let stack = UIStackView(arrangedSubviews: [imageView, statusLabel])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 240),
            imageView.heightAnchor.constraint(equalToConstant: 240),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        polling = Task { await run() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        polling?.cancel()
    }

    private func run() async {
        do {
            let (key, content) = try await login.start()
            imageView.image = Self.qrImage(for: content)
            statusLabel.text = "用网易云音乐 App 扫码"

            while !Task.isCancelled {
                try await Task.sleep(for: .seconds(2))
                switch try await login.check(key: key) {
                case .waitingForScan:
                    continue
                case .waitingForConfirmation:
                    statusLabel.text = "请在手机上确认"
                case .expired:
                    statusLabel.text = "二维码过期了，正在换一张…"
                    return await run()
                case let .signedIn(nickname):
                    statusLabel.text = "已登录 \(nickname ?? "")"
                    UIAccessibility.post(notification: .announcement, argument: statusLabel.text)
                    onSignedIn(nickname)
                    navigationController?.popViewController(animated: true)
                    return
                }
            }
        } catch is CancellationError {
        } catch {
            statusLabel.text = ErrorMessage.describe(error)
        }
    }

    private static func qrImage(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage,
              let cgImage = CIContext().createCGImage(output, from: output.extent)
        else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
#endif
