import RazuUI
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var environment: AppEnvironment?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: scene)
        // Screenshot/UI-test switches, passed as launch arguments ("-RazuDemo YES").
        let defaults = UserDefaults.standard
        switch defaults.string(forKey: "RazuAppearance") {
        case "dark": window.overrideUserInterfaceStyle = .dark
        case "light": window.overrideUserInterfaceStyle = .light
        default: break
        }
        do {
            let isDemo = defaults.bool(forKey: "RazuDemo")
            let environment = try isDemo ? AppEnvironment.demo() : AppEnvironment.live()
            self.environment = environment
            let root = RootViewController(context: environment.context)
            window.rootViewController = root
            Task {
                if isDemo {
                    await environment.seedDemo(empty: defaults.bool(forKey: "RazuDemoEmpty"))
                }
                await environment.start()
                if let screen = defaults.string(forKey: "RazuScreen") {
                    root.open(screen: screen)
                }
            }
        } catch {
            window.rootViewController = StartupFailureViewController(error: error)
        }
        window.makeKeyAndVisible()
        self.window = window
    }
}

/// Shown only if the library database can't be opened.
private final class StartupFailureViewController: UIViewController {
    private let error: any Error

    init(error: any Error) {
        self.error = error
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        var content = UIListContentConfiguration.cell()
        content.text = "资料库无法打开"
        content.secondaryText = String(describing: error)
        let label = UIListContentView(configuration: content)
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
        ])
    }
}
