#if os(iOS)
import RazuNetEase
import UIKit

/// Phone number + SMS code, the fallback when scanning a QR code isn't handy.
final class NetEasePhoneLoginViewController: UITableViewController {
    private let login: NetEasePhoneLogin
    private let onSignedIn: (String?) -> Void
    private let phoneCell = TextFieldCell(style: .default, reuseIdentifier: nil)
    private let codeCell = TextFieldCell(style: .default, reuseIdentifier: nil)
    private var resendAvailableAt = Date.distantPast
    private var isWorking = false

    init(login: NetEasePhoneLogin, onSignedIn: @escaping (String?) -> Void) {
        self.login = login
        self.onSignedIn = onSignedIn
        super.init(style: .insetGrouped)
        title = "手机号登录"
        navigationItem.largeTitleDisplayMode = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        phoneCell.field.placeholder = "手机号"
        phoneCell.field.keyboardType = .phonePad
        phoneCell.field.textContentType = .telephoneNumber
        codeCell.field.placeholder = "短信验证码"
        codeCell.field.keyboardType = .numberPad
        codeCell.field.textContentType = .oneTimeCode
        for field in [phoneCell.field, codeCell.field] {
            field.addAction(UIAction { [weak self] _ in self?.tableView.reloadSections([1], with: .none) }, for: .editingChanged)
        }
    }

    private var phone: String { phoneCell.field.text?.filter(\.isNumber) ?? "" }
    private var code: String { codeCell.field.text?.filter(\.isNumber) ?? "" }

    override func numberOfSections(in tableView: UITableView) -> Int {
        2
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        2
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 1 ? "网易云可能对新设备要求额外验证；如果一直失败，请改用扫码登录。" : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch (indexPath.section, indexPath.row) {
        case (0, 0): return phoneCell
        case (0, _): return codeCell
        case (1, 0):
            let waiting = resendAvailableAt > .now
            return .action(waiting ? "验证码已发送" : "获取验证码", symbol: "message", enabled: phone.count >= 6 && !waiting && !isWorking)
        default:
            return .action("登录", symbol: "person.crop.circle.badge.checkmark", enabled: phone.count >= 6 && code.count >= 4 && !isWorking)
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1, !isWorking else { return }
        if indexPath.row == 0 {
            sendCode()
        } else {
            signIn()
        }
    }

    private func sendCode() {
        guard phone.count >= 6, resendAvailableAt <= .now else { return }
        run { [phone, login] in
            try await login.sendCode(to: phone)
            self.resendAvailableAt = .now.addingTimeInterval(60)
            self.codeCell.field.becomeFirstResponder()
        }
    }

    private func signIn() {
        run { [phone, code, login] in
            let nickname = try await login.login(phone: phone, code: code)
            UIAccessibility.post(notification: .announcement, argument: "已登录")
            self.onSignedIn(nickname)
            self.navigationController?.popViewController(animated: true)
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        isWorking = true
        tableView.reloadSections([1], with: .none)
        Task {
            do {
                try await work()
            } catch {
                presentError(error)
            }
            isWorking = false
            tableView.reloadSections([1], with: .none)
        }
    }
}
#endif
