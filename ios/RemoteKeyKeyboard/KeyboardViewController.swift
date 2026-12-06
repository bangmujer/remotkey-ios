import UIKit

/// v1.6.18: RemoteKey keyboard — a custom iOS keyboard that types
/// straight to the Mac from ANY app (Facebook, Threads, Notes, …).
///
/// Enable it in Settings → General → Keyboard → Keyboards → Add New
/// Keyboard → RemoteKey, then turn on "Allow Full Access" (required:
/// without it iOS blocks the keyboard's network access entirely —
/// Apple's rule, not ours). Switch to it with the globe key.
///
/// Keys go to the Mac ONLY — nothing is inserted into the local field
/// (the preview line above the keys shows what was just sent). The
/// same text-field filter as v1.6.17 applies: keys only send while
/// the Mac is in an editable text field; otherwise they are dropped
/// and the pill says so. The system keyboard stays local-only —
/// typing with it in Facebook never reaches the Mac.
final class KeyboardViewController: UIInputViewController {
    private let transport = KeyboardTransport()
    private var shifted = false
    private var symbolsPage = false
    private var sentPreview = ""
    private var backspaceTimer: Timer?

    private let statusDot = UIView()
    private let statusLabel = UILabel()
    private let previewLabel = UILabel()
    private let keysStack = UIStackView()

    override func viewDidLoad() {
        super.viewDidLoad()
        // Fixed height: top bar + 5 key rows.
        view.heightAnchor.constraint(equalToConstant: 280).isActive = true
        buildUI()
        transport.onStateChange = { [weak self] in
            DispatchQueue.main.async { self?.refreshStatus() }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        transport.connect()
        refreshStatus()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        backspaceTimer?.invalidate()
        backspaceTimer = nil
    }

    // MARK: - UI

    private func buildUI() {
        view.backgroundColor = .systemGray6
        // Top bar: status pill + preview + dismiss.
        let topBar = UIStackView()
        topBar.axis = .horizontal
        topBar.spacing = 8
        topBar.alignment = .center
        statusDot.layer.cornerRadius = 4
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),
        ])
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabel
        previewLabel.font = .systemFont(ofSize: 12)
        previewLabel.textColor = .label
        previewLabel.textAlignment = .right
        previewLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        statusLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        let dismiss = UIButton(type: .system)
        dismiss.setTitle("⌄", for: .normal)
        dismiss.titleLabel?.font = .systemFont(ofSize: 20)
        dismiss.addTarget(self, action: #selector(dismissKeyboard), for: .touchUpInside)
        topBar.addArrangedSubview(statusDot)
        topBar.addArrangedSubview(statusLabel)
        topBar.addArrangedSubview(previewLabel)
        topBar.addArrangedSubview(dismiss)

        keysStack.axis = .vertical
        keysStack.spacing = 6
        keysStack.distribution = .fillEqually

        let root = UIStackView(arrangedSubviews: [topBar, keysStack])
        root.axis = .vertical
        root.spacing = 6
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            root.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
        ])
        rebuildKeys()
    }

    private var letterRows: [[String]] {
        if shifted {
            return [["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
                    ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"],
                    ["A", "S", "D", "F", "G", "H", "J", "K", "L"],
                    ["⇧", "Z", "X", "C", "V", "B", "N", "M", "⌫"]]
        }
        return [["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
                ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
                ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
                ["⇧", "z", "x", "c", "v", "b", "n", "m", "⌫"]]
    }

    private let symbolRows: [[String]] = [
        [".", ",", "?", "!", "'", "\"", "-", ":", ";", "("],
        [")", "@", "#", "/", "_", "+", "=", "$", "&", "*"],
        ["%", "^", "~", "`", "|", "<", ">", "{", "}", "⌫"],
    ]

    private func rebuildKeys() {
        keysStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let rows = symbolsPage ? symbolRows : letterRows
        for row in rows {
            keysStack.addArrangedSubview(makeRow(titles: row))
        }
        keysStack.addArrangedSubview(makeBottomRow())
    }

    private func makeRow(titles: [String]) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4
        row.distribution = .fillEqually
        for title in titles {
            row.addArrangedSubview(makeKey(title))
        }
        return row
    }

    /// Bottom row: globe (switch keyboard), page toggle, wide space,
    /// return. Space stretches; the others keep fixed widths.
    private func makeBottomRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4
        row.distribution = .fill
        let globe = UIButton(type: .system)
        globe.setImage(UIImage(systemName: "globe"), for: .normal)
        styleSpecialKey(globe)
        globe.widthAnchor.constraint(equalToConstant: 44).isActive = true
        globe.addTarget(self, action: #selector(globeTapped), for: .touchUpInside)
        let toggle = makeKey(symbolsPage ? "ABC" : "123")
        toggle.titleLabel?.font = .systemFont(ofSize: 15)
        toggle.widthAnchor.constraint(equalToConstant: 60).isActive = true
        // Space gets its own button (not makeKey): its visible label
        // is "space" but it must send " " to the Mac.
        let space = UIButton(type: .system)
        space.setTitle("space", for: .normal)
        space.titleLabel?.font = .systemFont(ofSize: 13)
        space.setTitleColor(.secondaryLabel, for: .normal)
        space.backgroundColor = .white
        space.layer.cornerRadius = 5
        space.layer.shadowColor = UIColor.black.cgColor
        space.layer.shadowOpacity = 0.15
        space.layer.shadowRadius = 0.5
        space.layer.shadowOffset = CGSize(width: 0, height: 1)
        space.addTarget(self, action: #selector(spaceTapped), for: .touchUpInside)
        let ret = makeKey("⏎")
        ret.widthAnchor.constraint(equalToConstant: 60).isActive = true
        row.addArrangedSubview(globe)
        row.addArrangedSubview(toggle)
        row.addArrangedSubview(space)
        row.addArrangedSubview(ret)
        return row
    }

    private func makeKey(_ title: String) -> UIButton {
        let key = UIButton(type: .system)
        key.setTitle(title, for: .normal)
        key.titleLabel?.font = .systemFont(ofSize: 20)
        key.setTitleColor(.label, for: .normal)
        key.backgroundColor = .white
        key.layer.cornerRadius = 5
        key.layer.shadowColor = UIColor.black.cgColor
        key.layer.shadowOpacity = 0.15
        key.layer.shadowRadius = 0.5
        key.layer.shadowOffset = CGSize(width: 0, height: 1)
        if title == "⇧" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(shiftTapped), for: .touchUpInside)
        } else if title == "⌫" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(backspaceTapped), for: .touchUpInside)
            let long = UILongPressGestureRecognizer(target: self, action: #selector(backspaceLongPress(_:)))
            long.minimumPressDuration = 0.4
            key.addGestureRecognizer(long)
        } else if title == "123" || title == "ABC" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(pageTapped), for: .touchUpInside)
        } else if title == "⏎" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(returnTapped), for: .touchUpInside)
        } else {
            key.addTarget(self, action: #selector(charTapped(_:)), for: .touchUpInside)
        }
        return key
    }

    private func styleSpecialKey(_ key: UIButton) {
        key.backgroundColor = .systemGray4
    }

    // MARK: - Actions

    @objc private func charTapped(_ sender: UIButton) {
        guard let ch = sender.currentTitle, !ch.isEmpty else { return }
        if transport.sendText(ch) {
            sentPreview += ch
            if shifted {
                shifted = false
                rebuildKeys()
            }
        }
        refreshPreview()
    }

    @objc private func spaceTapped() {
        if transport.sendText(" ") {
            sentPreview += " "
            refreshPreview()
        }
    }

    @objc private func backspaceTapped() {
        if transport.sendKey(code: 51) {
            sentPreview = String(sentPreview.dropLast())
            refreshPreview()
        }
    }

    @objc private func backspaceLongPress(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            backspaceTimer?.invalidate()
            backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                self?.backspaceTapped()
            }
        case .ended, .cancelled:
            backspaceTimer?.invalidate()
            backspaceTimer = nil
        default:
            break
        }
    }

    @objc private func returnTapped() {
        if transport.sendKey(code: 36) {
            sentPreview = ""
            refreshPreview()
        }
    }

    @objc private func shiftTapped() {
        shifted.toggle()
        rebuildKeys()
    }

    @objc private func pageTapped() {
        symbolsPage.toggle()
        rebuildKeys()
    }

    @objc private func globeTapped() {
        advanceToNextInputMode()
    }

    // MARK: - Status + preview

    private func refreshPreview() {
        previewLabel.text = String(sentPreview.suffix(30))
    }

    private func refreshStatus() {
        if !hasFullAccess {
            statusDot.backgroundColor = .systemRed
            statusLabel.text = "Nyalakan Allow Full Access di Settings"
        } else if !transport.hasPairedHost {
            statusDot.backgroundColor = .systemRed
            statusLabel.text = "Buka RemoteKey dulu (belum ada server tersimpan)"
        } else if !transport.isConnected {
            statusDot.backgroundColor = .systemOrange
            statusLabel.text = "Menghubungkan ke Mac…"
        } else if transport.macTextFocus == false {
            statusDot.backgroundColor = .systemOrange
            statusLabel.text = transport.macFrontApp.isEmpty
                ? "Mac bukan di kolom teks"
                : "\(transport.macFrontApp) — bukan kolom teks"
        } else if transport.macTextFocus == true {
            statusDot.backgroundColor = .systemGreen
            statusLabel.text = transport.macFrontApp.isEmpty
                ? "Mac di kolom teks"
                : "\(transport.macFrontApp) — kolom teks"
        } else {
            statusDot.backgroundColor = .systemGray
            statusLabel.text = "Memeriksa kolom teks Mac…"
        }
    }
}
