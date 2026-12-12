import UIKit

/// v1.6.22: everything in v1.6.21 plus the six extras — two-finger
/// trackpad mode (swipe with two fingers anywhere to move the Mac
/// mouse cursor), snippets (type an abbreviation, hit space, it
/// expands to full text — managed in the app's Setup), English
/// suggestions (ID/EN wordlist toggle, also in Setup), emoji skin
/// tones (long-press a person emoji in the picker), and word delete
/// (hold Backspace ~1s, it switches from letters to whole words,
/// Option+Backspace, iOS-style). Keyboard click sounds were part of
/// v1.6.22 but are DISABLED since v1.8.1 (see below).
///
/// v1.9.0: Liquid Glass iOS 27 + daily-driver mode.
/// - The keyboard now follows the phone theme (light/dark): dynamic
///   kbBackground/kbKey/kbSpecial colors, white keys with a soft
///   shadow in light mode, flat dark keys in dark mode.
/// - NEW: input mode — Mac (keys go to the Mac via transport, as
///   before) or iPhone (keys type into this iPhone's own text field
///   via textDocumentProxy). A dedicated "Mac"/"iPhone" key in the
///   accessory row toggles it; the mode persists in the App Group.
///   In iPhone mode the keyboard is a normal daily-driver keyboard:
///   letters, space, backspace, return, arrows, emoji, suggestions,
///   snippets, translate-insert, and copy/paste/undo all work
///   locally. The two-finger trackpad pan stays Mac-only.
/// - In Mac mode keys still send to the Mac and are NOT inserted
///   into the local field. The text-field filter (v1.6.17) applies
///   to every key and emoji in Mac mode only. Two honest iOS limits:
///   no microphone/dictation button (keyboard extensions cannot
///   access the microphone), and suggestions are simple prefix
///   completions from built-in word lists — not the system's
///   predictive engine.
/// v1.8.1: the click-sound root view is GONE. v1.6.22 swapped the
/// root view in loadView() for a UIInputView adopting
/// UIInputViewAudioFeedback so UIDevice.playInputClick() could sound.
/// That swap is the prime suspect for the keyboard failing to load
/// on Ruslim's phone: the keyboard worked on v1.6.20 (no swap) and
/// has not appeared once since (v1.6.22–v1.8.0, all with the swap —
/// picking RemoteKey in the globe picker always falls back to the
/// stock keyboard, even after an iPhone restart; packaging and
/// binary were verified good). A keyboard that appears without
/// click sounds beats one that never appears, so the swap is out
/// and playInputClick() below is now a silent no-op. If the
/// keyboard comes back on v1.8.1, the swap was the culprit; click
/// sounds can be revisited later, carefully, as their own test.
///
/// v1.9.2: a key whose touch area is bigger than its visible frame.
/// iOS's own keys accept touches a few points outside their drawn
/// bounds, so the 4pt gaps between keys (6pt between rows) are not
/// dead zones — a tap that lands just between two keys, or a finger
/// that drifts into a gap on release, still hits the nearer key
/// instead of entering nothing. Without this, fast typing "misses"
/// (the popup shows the right letter but nothing is typed, because
/// the character only fires on touchUpInside). 3pt of padding
/// covers the gaps with at most a 2pt overlap between neighbours.
final class KeyButton: UIButton {
    private static let touchPadding: CGFloat = 3
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -Self.touchPadding, dy: -Self.touchPadding).contains(point)
    }
}

final class KeyboardViewController: UIInputViewController {
    private let transport = KeyboardTransport()

    private enum Page { case letters, numbers, symbols, nav }
    private var page: Page = .letters
    private var pageBeforeNav: Page = .letters

    /// v1.9.0: input mode — Mac (keys go to the Mac via transport)
    /// or iPhone (keys type into this iPhone's own text field via
    /// textDocumentProxy, so the keyboard works as a daily driver).
    /// Toggled by the dedicated key in the accessory row; persisted
    /// in the App Group so it survives keyboard restarts.
    private enum InputMode { case mac, local }
    private var inputMode: InputMode = .mac
    private var modeToggleButton: UIButton?
    /// v1.9.0: local-mode undo stack. Each entry is text this
    /// keyboard inserted (isInsertion: true) or deleted (false) in
    /// the local field. Undo pops the last entry and reverses it.
    /// Mac mode has no stack — Cmd+Z goes to the Mac there.
    private var localUndoStack: [(text: String, isInsertion: Bool)] = []

    // v1.8.0: translate mode — type the source text on this keyboard,
    // translate it with the free Google endpoint, send the result to
    // the Mac. The keyboard cannot read text already on the Mac, so
    // the source lives in the keyboard itself.
    // v1.9.1: the target is ANY language, not just EN/ID — the free
    // endpoint takes any BCP 47 code (sl=auto detects the source).
    // The picker is a menu button; the choice persists in the App Group.
    private var translateMode = false
    private var translateSource = ""
    private var translateTarget = "en" // BCP 47 code, e.g. "en", "id", "es"
    private var translateResult: String?
    private var translateBusy = false
    private let translateBar = UIStackView()
    private let translateSourceLabel = UILabel()
    private var translateTargetButton: UIButton?
    private static let translateLanguages: [(code: String, name: String)] = [
        ("id", "Indonesian"), ("en", "English"), ("ms", "Malay"),
        ("ar", "Arabic"), ("zh-CN", "Chinese"), ("nl", "Dutch"),
        ("fr", "French"), ("de", "German"), ("hi", "Hindi"),
        ("it", "Italian"), ("ja", "Japanese"), ("ko", "Korean"),
        ("pt", "Portuguese"), ("ru", "Russian"), ("es", "Spanish"),
        ("th", "Thai"), ("tr", "Turkish"), ("vi", "Vietnamese"),
        ("tl", "Filipino"), ("bn", "Bengali"), ("ur", "Urdu"),
        ("fa", "Persian"), ("pl", "Polish"), ("uk", "Ukrainian"),
        ("sv", "Swedish"), ("da", "Danish"), ("fi", "Finnish"),
        ("no", "Norwegian"), ("el", "Greek"), ("he", "Hebrew"),
        ("cs", "Czech"), ("hu", "Hungarian"), ("ro", "Romanian"),
        ("ta", "Tamil"), ("te", "Telugu"), ("mr", "Marathi"),
        ("km", "Khmer"), ("lo", "Lao"), ("my", "Burmese"),
        ("ne", "Nepali"),
    ]
    private let translateButton = UIButton(type: .system)
    private let translateResultLabel = UILabel()
    private let translateSendButton = UIButton(type: .system)
    private var translateToggleButton: UIButton?
    private var shifted = false
    private var capsLock = false
    private var emojiMode = false
    private var lastShiftTap = Date.distantPast
    private var currentWord = ""
    private var sentPreview = ""
    private var backspaceTimer: Timer?

    private var heightConstraint: NSLayoutConstraint?

    /// v1.9.3: the KEY height is fixed (iOS standard 42pt) — the
    /// keyboard height follows the content, so keys are always
    /// finger-sized no matter how many rows are showing (number row,
    /// translate, emoji). The app's Setup picker now chooses the key
    /// height (Normal 42 / Tinggi 46 / Extra 50) instead of a total
    /// height. Values stored by v1.9.1 (320/360/400 total heights)
    /// are migrated on read (320→42, 360→46, 400→50) and re-saved.
    /// Emoji adds 40 and translate adds 70 on top, as before.
    private var keyHeight: CGFloat = 42
    private func readKeyHeight(from suite: UserDefaults?) -> CGFloat {
        guard let h = suite?.object(forKey: "remotekey.keyboardHeight") as? NSNumber else { return 42 }
        let v = CGFloat(h.doubleValue)
        if v >= 100 {
            // v1.9.1 total height — migrate to a key height.
            let mapped: CGFloat = v <= 320 ? 42 : (v <= 360 ? 46 : 50)
            suite?.set(Int(mapped), forKey: "remotekey.keyboardHeight")
            return mapped
        }
        return (38...56).contains(v) ? v : 42
    }
    private func applyKeyboardHeight() {
        // v1.9.3: measure the content (keys are a fixed height, the
        // other rows are intrinsic) and set the keyboard to exactly
        // that. Falls back to the old 320 base if the measurement
        // looks wrong (width not laid out yet, or out of range).
        view.layoutIfNeeded()
        let width = view.bounds.width > 0 ? view.bounds.width : UIScreen.main.bounds.width
        let target = CGSize(width: max(width - 12, 0), height: UIView.layoutFittingCompressedSize.height)
        let content = rootStack.systemLayoutSizeFitting(target).height
        let total = content + 12 // root's 6pt top + bottom margins
        heightConstraint?.constant = (200...600).contains(total) ? total : 320
        view.layoutIfNeeded()
    }

    // v1.6.21: number row (persisted in the App Group so the
    // extension remembers it across launches), haptics, accent popup
    // state, and spacebar-pan cursor state.
    private var showNumberRow = false
    private let haptic = UIImpactFeedbackGenerator(style: .light)
    private var accentPopup: UIView?
    private var accentPopupIsEmoji = false
    private var accentLongPressFired = false
    private var spacePanUsed = false
    private var spacePanLastX: CGFloat = 0
    private var spacePanAccum: CGFloat = 0
    private var navToggleButton: UIButton?
    private var numRowToggleButton: UIButton?

    // v1.6.22: suggestion language ("id"/"en", set from the app's
    // Setup, re-read every time the keyboard appears) + snippets
    // (abbreviation -> full text, same source) + two-finger trackpad
    // + backspace word-delete state.
    private var suggestLanguage = "id"
    private var snippets: [String: String] = [:]
    private var trackpadPanLast = CGPoint.zero
    private var backspaceRepeatCount = 0

    /// Long-press variants per key (v1.6.21): accented letters like
    /// the iOS system keyboard, plus domain suffixes on ".".
    private static let accentMap: [String: [String]] = [
        "a": ["à", "á", "â", "ã", "ä", "å"],
        "e": ["è", "é", "ê", "ë"],
        "i": ["ì", "í", "î", "ï"],
        "o": ["ò", "ó", "ô", "õ", "ö"],
        "u": ["ù", "ú", "û", "ü"],
        "n": ["ñ"], "c": ["ç"],
        ".": [".com", ".net", ".id", ".co.id"],
    ]

    // MARK: - Top rows

    private let statusDot = UIView()
    private let statusLabel = UILabel()
    private var suggestionButtons: [UIButton] = []
    private let suggestionBar = UIStackView()
    private let keysStack = UIStackView()
    private let accessoryRow = UIStackView()
    // v1.9.3: the root stack is a property so applyKeyboardHeight
    // can measure the content height (keys are a fixed height).
    private let rootStack = UIStackView()
    private let popupLabel = UILabel()

    // MARK: - Emoji picker

    private struct EmojiGroup {
        let name: String
        let icon: String
        var subgroups: [(name: String, emojis: [String])]
    }

    private static let emojiGroups: [EmojiGroup] = {
        var result: [EmojiGroup] = []
        for line in EmojiData.raw.split(separator: "\n") {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false)
            guard parts.count == 4 else { continue }
            let name = String(parts[0]), icon = String(parts[1])
            let subgroup = (name: String(parts[2]),
                            emojis: Array(String(parts[3])).map(String.init))
            if let idx = result.firstIndex(where: { $0.name == name }) {
                result[idx].subgroups.append(subgroup)
            } else {
                result.append(EmojiGroup(name: name, icon: icon, subgroups: [subgroup]))
            }
        }
        return result
    }()

    /// Indonesian keywords for emoji search (the dataset's own
    /// subgroup names are English codes like "face-smiling").
    private static let emojiKeywords: [String: [String]] = [
        "senyum": ["😀", "😃", "😄", "😁", "😆", "😊"], "cinta": ["❤️", "😍", "🥰", "😘", "💕"],
        "hati": ["❤️", "💔", "💖", "💗"], "api": ["🔥"], "kucing": ["🐱", "😺", "😸"],
        "anjing": ["🐶", "🐕", "🦮"], "makan": ["🍔", "🍕", "🍟"], "minum": ["☕", "🍺", "🥤"],
        "kopi": ["☕"], "bir": ["🍺"], "mobil": ["🚗", "🚙"], "motor": ["🏍️"],
        "bola": ["⚽", "🏀", "🏈"], "bunga": ["🌹", "🌸", "🌻"], "matahari": ["☀️"],
        "bulan": ["🌙"], "hujan": ["🌧️", "☔"], "tangis": ["😭", "😢"], "marah": ["😡", "🤬"],
        "tidur": ["😴", "💤"], "uang": ["💰", "💵"], "hadiah": ["🎁"], "musik": ["🎵", "🎶", "🎧"],
        "pesta": ["🎉", "🥳", "🎊"], "jempol": ["👍"], "doa": ["🙏"], "oke": ["👌", "👍"],
        "olahraga": ["⚽", "🏀", "🎾"], "pesawat": ["✈️"], "kereta": ["🚆"], "kapal": ["🚢"],
        "buku": ["📖", "📚"], "foto": ["📷", "📸"], "telepon": ["📱", "☎️"],
        "rumah": ["🏠"], "sekolah": ["🏫"], "kesehatan": ["🏥", "💊"], "sakit": ["🤒", "🤕"],
    ]

    private let emojiContainer = UIView()
    private let emojiSearchField = UITextField()
    private var emojiCollectionView: UICollectionView!
    private let emojiCategoryBar = UIScrollView()
    private let emojiCategoryStack = UIStackView()
    private var searchQuery = ""
    private var recentEmojis: [String] {
        get {
            let s = UserDefaults(suiteName: KeyboardTransport.appGroupID)?.string(forKey: "remotekey.recentEmoji") ?? ""
            return Array(s).map(String.init)
        }
        set {
            UserDefaults(suiteName: KeyboardTransport.appGroupID)?.set(newValue.joined(), forKey: "remotekey.recentEmoji")
        }
    }

    /// Sections shown in the grid: recents first, then one section
    /// per subgroup. While searching, a single "Hasil" section.
    private var emojiSections: [(title: String, emojis: [String])] {
        if !searchQuery.isEmpty {
            let q = searchQuery.lowercased()
            var seen = Set<String>()
            var hits: [String] = []
            let add: (String) -> Void = { e in
                if !seen.contains(e) { seen.insert(e); hits.append(e) }
            }
            for (keyword, emojis) in Self.emojiKeywords where keyword.contains(q) || q.contains(keyword) {
                emojis.forEach(add)
            }
            for group in Self.emojiGroups {
                for sub in group.subgroups {
                    if group.name.lowercased().contains(q) || sub.name.lowercased().contains(q) {
                        sub.emojis.forEach(add)
                    }
                }
            }
            return [("Hasil", hits)]
        }
        var sections: [(title: String, emojis: [String])] = []
        let recents = recentEmojis
        if !recents.isEmpty { sections.append(("Terbaru", recents)) }
        for group in Self.emojiGroups {
            for sub in group.subgroups {
                sections.append((sub.name, sub.emojis))
            }
        }
        return sections
    }

    // MARK: - Suggestions (prefix completions, Indonesian)

    private static let wordList: [String] = [
        "aku", "saya", "kamu", "dia", "kita", "kami", "mereka", "yang", "dan", "di", "ke", "dari",
        "untuk", "dengan", "ini", "itu", "ada", "tidak", "bisa", "mau", "sudah", "belum", "lagi",
        "juga", "sangat", "hari", "malam", "pagi", "siang", "sore", "rumah", "kerja", "makan",
        "minum", "jalan", "pergi", "pulang", "datang", "lihat", "dengar", "bicara", "kata", "tahu",
        "pikir", "rasa", "hati", "cinta", "sayang", "teman", "keluarga", "anak", "ibu", "bapak",
        "kakak", "adik", "orang", "semua", "banyak", "sedikit", "besar", "kecil", "baru", "lama",
        "baik", "buruk", "cepat", "lambat", "panas", "dingin", "hujan", "matahari", "bulan",
        "bintang", "langit", "laut", "gunung", "kota", "desa", "sekolah", "buku", "telepon",
        "komputer", "internet", "pesan", "kabar", "berita", "uang", "harga", "beli", "jual",
        "bayar", "gratis", "mahal", "murah", "enak", "sehat", "sakit", "senang", "sedih", "marah",
        "takut", "capek", "tidur", "bangun", "mandi", "pakai", "bawa", "ambil", "beri", "terima",
        "tolong", "maaf", "kasih", "halo", "selamat", "sampai", "jumpa", "nanti", "sekarang",
        "besok", "kemarin", "dulu", "selalu", "kadang", "sering", "jarang", "mungkin", "pasti",
        "harus", "jangan", "boleh", "suka", "benci", "ingin", "butuh", "cari", "temukan", "tunggu",
        "buka", "tutup", "masuk", "keluar", "naik", "turun", "duduk", "berdiri", "lari", "main",
        "nonton", "baca", "tulis", "kirim", "foto", "video", "lagu", "film", "game", "bola",
        "mobil", "motor", "pesawat", "kereta", "kapal", "toko", "pasar", "restoran", "kamar",
        "dapur", "pintu", "jendela", "meja", "kursi", "lampu", "air", "api", "tanah", "pohon",
        "bunga", "buah", "sayur", "daging", "nasi", "roti", "kopi", "teh", "susu", "gula",
        "garam", "pedas", "manis", "asin", "asam", "pahit", "hangat", "sejuk", "basah", "kering",
        "bersih", "kotor", "ramai", "sepi", "indah", "jelek", "lucu", "pintar", "bodoh", "kaya",
        "miskin", "kuat", "lemah", "tinggi", "rendah", "panjang", "pendek", "lebar", "sempit",
        "tebal", "tipis", "berat", "ringan", "keras", "lembut", "tajam", "tumpul", "terang",
        "gelap", "sunyi", "bising", "aman", "bahaya", "penting", "mudah", "sulit", "benar",
        "salah", "asli", "palsu", "bekas",
    ]

    /// v1.6.22: English suggestion wordlist (~200 most common words),
    /// used when the user picks English in the app's Setup
    /// (App Group key remotekey.suggestLanguage = "en").
    private static let wordListEN: [String] = [
        "the", "be", "to", "of", "and", "a", "in", "that", "it", "was", "for", "on", "are",
        "as", "with", "his", "they", "at", "this", "have", "from", "or", "one", "had", "by",
        "word", "but", "not", "what", "all", "were", "we", "when", "your", "can", "said",
        "there", "use", "an", "each", "which", "she", "do", "how", "their", "if", "will",
        "up", "other", "about", "out", "many", "then", "them", "these", "so", "some", "her",
        "would", "make", "like", "him", "into", "time", "has", "look", "two", "more", "write",
        "go", "see", "number", "no", "way", "could", "people", "my", "than", "first", "water",
        "been", "call", "who", "oil", "its", "now", "find", "long", "down", "day", "did",
        "get", "come", "made", "may", "part", "over", "new", "sound", "take", "only", "little",
        "work", "know", "place", "year", "live", "me", "back", "give", "most", "very", "after",
        "thing", "our", "just", "name", "good", "sentence", "man", "think", "say", "great",
        "where", "help", "through", "much", "before", "line", "right", "too", "mean", "old",
        "any", "same", "tell", "boy", "follow", "came", "want", "show", "also", "around",
        "form", "three", "small", "set", "put", "end", "does", "another", "well", "large",
        "must", "big", "even", "such", "because", "turn", "here", "why", "ask", "went", "men",
        "read", "need", "land", "different", "home", "us", "move", "try", "kind", "hand",
        "picture", "again", "change", "off", "play", "spell", "air", "away", "animal", "house",
        "point", "page", "letter", "mother", "answer", "found", "study", "still", "learn",
        "should", "world", "high", "every", "near", "add", "food", "between", "own", "below",
        "country", "plant", "last", "school", "father", "keep", "tree", "never", "start",
        "city", "earth", "eye", "light", "thought", "head", "under", "story", "saw", "left",
        "few", "while", "along", "might", "close", "something", "seem", "next", "hard", "open",
        "example", "begin", "life", "always", "those", "both", "paper", "together", "got",
        "group", "often", "run", "dont", "thank", "thanks", "please", "hello", "morning",
        "today", "tomorrow", "yesterday", "week", "month", "happy", "love", "friend",
    ]

    /// v1.6.22: emoji that accept skin tones (Emoji_Modifier_Base
    /// hands/gestures). Stored WITHOUT variation selectors — the
    /// lookup strips U+FE0F first, so "✌️" and "✌" both match.
    /// Tone variants are built at runtime as base + tone modifier.
    private static let toneableEmoji: Set<String> = [
        "👍", "👎", "👌", "👋", "🤚", "🖐", "✋", "🙏", "💪", "👏", "🙌", "🤲",
        "✊", "👊", "👇", "👈", "👉", "👆", "☝", "🤏", "🤟", "🤙", "✌", "🤞",
        "🫶", "🫰",
    ]

    // MARK: - Lifecycle

    /// v1.9.1: hide the SYSTEM globe key — the big globe + mic row
    /// iOS adds below a custom keyboard. It clashed with the Liquid
    /// Glass look and wasted height. NOTE (v1.9.2): on the user's
    /// iPhone (iOS 27) the system row stayed visible anyway — the
    /// property does not hide it there — so the keyboard's OWN globe
    /// in the accessory row was removed instead (v1.9.2); switching
    /// keyboards works via the system dock globe, which iOS always
    /// shows below every keyboard, including the system one.
    override var needsInputModeSwitchKey: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        // v1.9.3: restore the KEY height from the App Group (the
        // app's Setup saves it; v1.9.1 total heights migrate on read).
        keyHeight = readKeyHeight(from: UserDefaults(suiteName: KeyboardTransport.appGroupID))
        heightConstraint = view.heightAnchor.constraint(equalToConstant: 320)
        heightConstraint?.isActive = true
        showNumberRow = UserDefaults(suiteName: KeyboardTransport.appGroupID)?.bool(forKey: "remotekey.showNumberRow") ?? false
        // v1.9.0: restore the input mode (Mac / iPhone) from the App Group.
        if UserDefaults(suiteName: KeyboardTransport.appGroupID)?.string(forKey: "remotekey.inputMode") == "local" {
            inputMode = .local
        }
        // v1.9.1: restore the translate target language.
        if let saved = UserDefaults(suiteName: KeyboardTransport.appGroupID)?.string(forKey: "remotekey.translateTarget"),
           Self.translateLanguages.contains(where: { $0.code == saved }) {
            translateTarget = saved
        }
        haptic.prepare()
        buildUI()
        // v1.6.22: two-finger trackpad — swipe with two fingers
        // anywhere on the keyboard to move the Mac mouse cursor.
        // Two fingers only, so it never fires on normal key taps
        // (and cancels the key touches underneath).
        let trackpad = UIPanGestureRecognizer(target: self, action: #selector(trackpadPan(_:)))
        trackpad.minimumNumberOfTouches = 2
        trackpad.maximumNumberOfTouches = 2
        view.addGestureRecognizer(trackpad)
        transport.onStateChange = { [weak self] in
            DispatchQueue.main.async { self?.refreshStatus() }
        }
        // v1.6.21: Mac clipboard text (Mac paste key) is typed into the
        // Mac like any other text — same text-field gate applies.
        transport.onClipboardText = { [weak self] text in
            guard let self = self else { return }
            DispatchQueue.main.async {
                if self.transport.sendText(text) {
                    self.sentPreview += text
                    self.currentWord = ""
                    self.refreshSuggestions()
                }
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // v1.6.22: re-read suggestion language + snippets from the
        // App Group every time the keyboard appears — the user edits
        // both in the app's Setup, and the extension is a separate
        // process that cannot see the app's own UserDefaults.
        let suite = UserDefaults(suiteName: KeyboardTransport.appGroupID)
        suggestLanguage = suite?.string(forKey: "remotekey.suggestLanguage") ?? "id"
        // v1.9.0: same for the input mode (Mac / iPhone).
        if suite?.string(forKey: "remotekey.inputMode") == "local" { inputMode = .local }
        else if suite?.string(forKey: "remotekey.inputMode") == "mac" { inputMode = .mac }
        // v1.9.3: and the key height (changed in the app's Setup).
        keyHeight = readKeyHeight(from: suite)
        applyKeyboardHeight()
        if let data = suite?.data(forKey: "remotekey.snippets"),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            snippets = decoded
        }
        transport.connect()
        refreshStatus()
        refreshAccessoryToggles()
    }

    /// v1.9.0: the phone switched light/dark. The dynamic kb colors
    /// re-resolve themselves, but the key shadows are plain layer
    /// values (light mode only) — rebuild the keys so every key gets
    /// the right shadow for the new theme. The keyboard is small, so
    /// this is cheap; the system keyboard reloads the same way.
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) else { return }
        rebuildKeys()
        refreshStatus()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        backspaceTimer?.invalidate()
        backspaceTimer = nil
        // v1.9.4: drop the connection (and its retry cycle) when the
        // keyboard goes away, so the next appearance starts from a
        // clean state instead of inheriting a stale half-open
        // socket or a scan poisoned by an earlier attempt.
        // viewDidAppear reconnects.
        transport.disconnect()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let layout = emojiCollectionView.collectionViewLayout as? UICollectionViewFlowLayout {
            let w = (emojiCollectionView.bounds.width - 12) / 7
            if w > 0 { layout.itemSize = CGSize(width: w, height: 44) }
        }
    }

    // MARK: - UI construction

    private func buildUI() {
        view.backgroundColor = .kbBackground

        // Status bar (v1.9.1): moved to the very bottom, centered —
        // it used to sit above the suggestion bar. The dot + label
        // sit in the middle (flexible spacers on both sides); the
        // sent preview stays at the trailing edge.
        let statusBar = UIStackView()
        statusBar.axis = .horizontal
        statusBar.spacing = 8
        statusBar.alignment = .center
        statusDot.layer.cornerRadius = 4
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),
        ])
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabel
        statusLabel.textAlignment = .center
        statusLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        let statusLeftSpacer = UIView()
        let statusRightSpacer = UIView()
        statusBar.addArrangedSubview(statusLeftSpacer)
        statusBar.addArrangedSubview(statusDot)
        statusBar.addArrangedSubview(statusLabel)
        statusBar.addArrangedSubview(statusRightSpacer)

        // Suggestion bar: current word | completion | completion.
        // v1.8.4: the three buttons share the width via the stack's
        // .fillEqually distribution — there is NO explicit width
        // constraint between the buttons at all. The v1.8.3 approach
        // (b[i].width == b[0].width, activated before any button
        // joined the stack) did NOT fix the crash: the v1.8.3 IPA
        // aborted on first launch with the SAME
        // _setActive:mutuallyExclusiveConstraints: exception
        // (crash log 2026-12-07 16:34 WIT, slice 43d37899), proven
        // by symbolicating the v1.8.3 binary — the width-equal
        // constraint throws even with no stack view involved, so
        // the "stack generated its own constraint" theory was
        // wrong. Whatever UIKit objects to in that constraint, the
        // robust answer is to not create it. Dividers are 1pt views
        // pinned to the right edge of buttons 0 and 1 as plain
        // subviews (NOT arranged subviews), so they take no share
        // of the equal width; their constraints are all
        // superview-relative (div-to-button), the same pattern the
        // emoji picker and root stack already use without issue.
        suggestionBar.axis = .horizontal
        suggestionBar.distribution = .fillEqually
        suggestionBar.spacing = 0
        suggestionBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
        suggestionButtons.removeAll()
        for i in 0..<3 {
            let b = UIButton(type: .system)
            b.titleLabel?.font = .systemFont(ofSize: 15)
            b.setTitleColor(.label, for: .normal)
            b.tag = i
            b.addTarget(self, action: #selector(suggestionTapped(_:)), for: .touchUpInside)
            suggestionButtons.append(b)
            suggestionBar.addArrangedSubview(b)
            if i < 2 {
                let div = UIView()
                div.backgroundColor = .kbSpecial
                div.translatesAutoresizingMaskIntoConstraints = false
                b.addSubview(div)
                NSLayoutConstraint.activate([
                    div.widthAnchor.constraint(equalToConstant: 1),
                    div.topAnchor.constraint(equalTo: b.topAnchor, constant: 6),
                    div.bottomAnchor.constraint(equalTo: b.bottomAnchor, constant: -6),
                    div.trailingAnchor.constraint(equalTo: b.trailingAnchor)
                ])
            }
        }

        keysStack.axis = .vertical
        keysStack.spacing = 6
        keysStack.distribution = .fillEqually

        buildEmojiPicker()

        // Translate bar (v1.8.0): hidden unless translate mode is on.
        // Source text is typed on this keyboard into the label below;
        // the result appears underneath with a Kirim ke Mac button.
        translateBar.axis = .vertical
        translateBar.spacing = 4
        translateBar.isHidden = true
        let translateSrcRow = UIStackView()
        translateSrcRow.axis = .horizontal
        translateSrcRow.spacing = 6
        translateSrcRow.alignment = .center
        translateSourceLabel.font = .systemFont(ofSize: 15)
        translateSourceLabel.numberOfLines = 2
        translateSourceLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        // v1.9.1: the target language is a menu button, not an EN/ID
        // segmented control — tap it for the full language list.
        let targetButton = UIButton(type: .system)
        targetButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        targetButton.setTitleColor(.label, for: .normal)
        targetButton.widthAnchor.constraint(equalToConstant: 110).isActive = true
        targetButton.showsMenuAsPrimaryAction = true
        translateTargetButton = targetButton
        refreshTranslateTargetMenu()
        translateButton.setTitle("Terjemah", for: .normal)
        translateButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        translateButton.setTitleColor(.white, for: .normal)
        translateButton.backgroundColor = .kbAccent
        translateButton.layer.cornerRadius = 6
        translateButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        translateButton.addTarget(self, action: #selector(translateTapped), for: .touchUpInside)
        translateSrcRow.addArrangedSubview(translateSourceLabel)
        translateSrcRow.addArrangedSubview(targetButton)
        translateSrcRow.addArrangedSubview(translateButton)
        let translateResRow = UIStackView()
        translateResRow.axis = .horizontal
        translateResRow.spacing = 6
        translateResRow.alignment = .center
        translateResultLabel.font = .systemFont(ofSize: 15)
        translateResultLabel.textColor = .secondaryLabel
        translateResultLabel.numberOfLines = 2
        translateResultLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        translateSendButton.setTitle("Kirim ke Mac", for: .normal)
        translateSendButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        translateSendButton.setTitleColor(.white, for: .normal)
        translateSendButton.backgroundColor = .kbAccent
        translateSendButton.layer.cornerRadius = 6
        translateSendButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        translateSendButton.isHidden = true
        translateSendButton.addTarget(self, action: #selector(translateSendTapped), for: .touchUpInside)
        translateResRow.addArrangedSubview(translateResultLabel)
        translateResRow.addArrangedSubview(translateSendButton)
        translateBar.addArrangedSubview(translateSrcRow)
        translateBar.addArrangedSubview(translateResRow)

        // Bottom accessory row: nav + number-row toggles (v1.6.21),
        // translate + input-mode keys, dismiss right.
        // v1.9.2: the globe key is GONE — it duplicated the system
        // dock globe (always shown below every keyboard, including
        // the system keyboard) and the user asked for it removed.
        // Switching keyboards still works via that system globe.
        accessoryRow.axis = .horizontal
        accessoryRow.distribution = .fill
        let navToggle = UIButton(type: .system)
        navToggle.setTitle("←→", for: .normal)
        navToggle.titleLabel?.font = .systemFont(ofSize: 15)
        navToggle.widthAnchor.constraint(equalToConstant: 44).isActive = true
        navToggle.addTarget(self, action: #selector(navToggleTapped), for: .touchUpInside)
        navToggleButton = navToggle
        let numToggle = UIButton(type: .system)
        numToggle.setTitle("123", for: .normal)
        numToggle.titleLabel?.font = .systemFont(ofSize: 13)
        numToggle.widthAnchor.constraint(equalToConstant: 44).isActive = true
        numToggle.addTarget(self, action: #selector(numRowToggleTapped), for: .touchUpInside)
        numRowToggleButton = numToggle
        let translateToggle = UIButton(type: .system)
        translateToggle.setTitle("A→B", for: .normal)
        translateToggle.titleLabel?.font = .systemFont(ofSize: 13)
        translateToggle.widthAnchor.constraint(equalToConstant: 44).isActive = true
        translateToggle.addTarget(self, action: #selector(translateToggleTapped), for: .touchUpInside)
        translateToggleButton = translateToggle
        // v1.9.0: dedicated input-mode key — tap to switch Mac ↔
        // iPhone (local typing). Shows the CURRENT mode; highlighted
        // while in Mac mode. 56pt so "iPhone" fits.
        let modeToggle = UIButton(type: .system)
        modeToggle.setTitle(inputMode == .mac ? "Mac" : "iPhone", for: .normal)
        modeToggle.titleLabel?.font = .systemFont(ofSize: 13)
        modeToggle.widthAnchor.constraint(equalToConstant: 56).isActive = true
        modeToggle.addTarget(self, action: #selector(modeToggleTapped), for: .touchUpInside)
        modeToggleButton = modeToggle
        let dismiss = UIButton(type: .system)
        dismiss.setTitle("⌄", for: .normal)
        dismiss.titleLabel?.font = .systemFont(ofSize: 20)
        dismiss.widthAnchor.constraint(equalToConstant: 44).isActive = true
        dismiss.addTarget(self, action: #selector(dismissKeyboard), for: .touchUpInside)
        let spacer = UIView()
        accessoryRow.addArrangedSubview(navToggle)
        accessoryRow.addArrangedSubview(numToggle)
        accessoryRow.addArrangedSubview(translateToggle)
        accessoryRow.addArrangedSubview(modeToggle)
        accessoryRow.addArrangedSubview(spacer)
        accessoryRow.addArrangedSubview(dismiss)
        refreshAccessoryToggles()
        refreshTranslateBar()

        // v1.9.1: the status bar is the LAST row now (very bottom,
        // centered) — it used to be the first row, above the
        // suggestion bar.
        // v1.9.3: rootStack is a property (see above) — its content
        // height decides the keyboard height.
        for sub in [suggestionBar, translateBar, keysStack, emojiContainer, accessoryRow, statusBar] {
            rootStack.addArrangedSubview(sub)
        }
        rootStack.axis = .vertical
        rootStack.spacing = 6
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rootStack)
        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            rootStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            rootStack.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            rootStack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
        ])

        // Key popup bubble (shown above the pressed key).
        popupLabel.font = .systemFont(ofSize: 28)
        popupLabel.textAlignment = .center
        popupLabel.backgroundColor = .kbKey
        popupLabel.layer.cornerRadius = 8
        popupLabel.isHidden = true
        popupLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(popupLabel)

        emojiContainer.isHidden = true
        rebuildKeys()
        refreshSuggestions()
    }

    private func buildEmojiPicker() {
        emojiSearchField.placeholder = "Cari Emoji"
        emojiSearchField.borderStyle = .roundedRect
        emojiSearchField.font = .systemFont(ofSize: 14)
        emojiSearchField.clearButtonMode = .whileEditing
        emojiSearchField.addTarget(self, action: #selector(emojiSearchChanged), for: .editingChanged)

        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 2
        layout.headerReferenceSize = CGSize(width: 0, height: 22)
        emojiCollectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        emojiCollectionView.backgroundColor = .clear
        emojiCollectionView.dataSource = self
        emojiCollectionView.delegate = self
        emojiCollectionView.register(EmojiCell.self, forCellWithReuseIdentifier: "emoji")
        emojiCollectionView.register(EmojiHeaderView.self,
                                     forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                                     withReuseIdentifier: "header")
        // v1.6.22: long-press a person/hand emoji for skin tones.
        // (One-finger scroll is untouched — this only fires on hold.)
        let toneLong = UILongPressGestureRecognizer(target: self, action: #selector(emojiToneLongPress(_:)))
        toneLong.minimumPressDuration = 0.5
        emojiCollectionView.addGestureRecognizer(toneLong)

        // Category bar: ABC + recents + one button per group (scrollable).
        emojiCategoryStack.axis = .horizontal
        emojiCategoryStack.spacing = 4
        emojiCategoryStack.alignment = .center
        let abc = UIButton(type: .system)
        abc.setTitle("ABC", for: .normal)
        abc.titleLabel?.font = .systemFont(ofSize: 15)
        abc.addTarget(self, action: #selector(emojiBackToLetters), for: .touchUpInside)
        emojiCategoryStack.addArrangedSubview(abc)
        let recent = UIButton(type: .system)
        recent.setTitle("🕐", for: .normal)
        recent.titleLabel?.font = .systemFont(ofSize: 20)
        recent.tag = -1
        recent.addTarget(self, action: #selector(emojiCategoryTapped(_:)), for: .touchUpInside)
        emojiCategoryStack.addArrangedSubview(recent)
        for (i, group) in Self.emojiGroups.enumerated() {
            let b = UIButton(type: .system)
            b.setTitle(group.icon, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 20)
            b.tag = i
            b.addTarget(self, action: #selector(emojiCategoryTapped(_:)), for: .touchUpInside)
            emojiCategoryStack.addArrangedSubview(b)
        }
        let del = UIButton(type: .system)
        del.setTitle("⌫", for: .normal)
        del.titleLabel?.font = .systemFont(ofSize: 20)
        del.addTarget(self, action: #selector(backspaceTapped), for: .touchUpInside)
        emojiCategoryStack.addArrangedSubview(del)

        emojiCategoryBar.showsHorizontalScrollIndicator = false
        emojiCategoryBar.addSubview(emojiCategoryStack)
        emojiCategoryStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            emojiCategoryStack.leadingAnchor.constraint(equalTo: emojiCategoryBar.leadingAnchor),
            emojiCategoryStack.trailingAnchor.constraint(equalTo: emojiCategoryBar.trailingAnchor),
            emojiCategoryStack.topAnchor.constraint(equalTo: emojiCategoryBar.topAnchor),
            emojiCategoryStack.bottomAnchor.constraint(equalTo: emojiCategoryBar.bottomAnchor),
            emojiCategoryStack.heightAnchor.constraint(equalTo: emojiCategoryBar.heightAnchor),
        ])

        emojiContainer.addSubview(emojiSearchField)
        emojiContainer.addSubview(emojiCollectionView)
        emojiContainer.addSubview(emojiCategoryBar)
        for v in [emojiSearchField, emojiCollectionView, emojiCategoryBar] {
            // emojiCollectionView is an IUO, so inside an array literal
            // it degrades to UIView? — unwrap it (v1.6.19 run #175
            // failed to compile on the non-optional access).
            v?.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            emojiSearchField.leadingAnchor.constraint(equalTo: emojiContainer.leadingAnchor),
            emojiSearchField.trailingAnchor.constraint(equalTo: emojiContainer.trailingAnchor),
            emojiSearchField.topAnchor.constraint(equalTo: emojiContainer.topAnchor),
            emojiSearchField.heightAnchor.constraint(equalToConstant: 34),
            emojiCollectionView.leadingAnchor.constraint(equalTo: emojiContainer.leadingAnchor),
            emojiCollectionView.trailingAnchor.constraint(equalTo: emojiContainer.trailingAnchor),
            emojiCollectionView.topAnchor.constraint(equalTo: emojiSearchField.bottomAnchor, constant: 4),
            emojiCollectionView.bottomAnchor.constraint(equalTo: emojiCategoryBar.topAnchor, constant: -4),
            emojiCategoryBar.leadingAnchor.constraint(equalTo: emojiContainer.leadingAnchor),
            emojiCategoryBar.trailingAnchor.constraint(equalTo: emojiContainer.trailingAnchor),
            emojiCategoryBar.bottomAnchor.constraint(equalTo: emojiContainer.bottomAnchor),
            emojiCategoryBar.heightAnchor.constraint(equalToConstant: 40),
        ])
    }

    // MARK: - Key rows (iOS layout)

    private var letterRows: [[String]] {
        let upper = shifted || capsLock
        let a = upper ? ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"] : ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
        let b = upper ? ["A", "S", "D", "F", "G", "H", "J", "K", "L"] : ["a", "s", "d", "f", "g", "h", "j", "k", "l"]
        let c = upper ? ["Z", "X", "C", "V", "B", "N", "M"] : ["z", "x", "c", "v", "b", "n", "m"]
        return [a, b, c]
    }

    private let numberRows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["-", "/", ":", ";", "(", ")", "$", "&", "\""],
        [".", ",", "?", "!", "'"],
    ]

    private let symbolRows: [[String]] = [
        ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
        ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"],
        ["=", "+", "-", "×", "÷", "±", "√", "π"],
    ]

    private func rebuildKeys() {
        keysStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        switch page {
        case .letters:
            // v1.6.21: optional digit row on top (toggle in the
            // accessory row, persisted in the App Group).
            if showNumberRow {
                keysStack.addArrangedSubview(makeRow(titles: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]))
            }
            keysStack.addArrangedSubview(makeRow(titles: letterRows[0]))
            keysStack.addArrangedSubview(makeRow(titles: letterRows[1], indent: 14))
            keysStack.addArrangedSubview(makeShiftRow(titles: letterRows[2]))
            keysStack.addArrangedSubview(makeBottomRow(toggleTitle: "123"))
        case .numbers:
            keysStack.addArrangedSubview(makeRow(titles: numberRows[0]))
            keysStack.addArrangedSubview(makeRow(titles: numberRows[1], indent: 14))
            keysStack.addArrangedSubview(makePageRow(titles: numberRows[2], pageKey: "#+="))
            keysStack.addArrangedSubview(makeBottomRow(toggleTitle: "ABC"))
        case .symbols:
            keysStack.addArrangedSubview(makeRow(titles: symbolRows[0]))
            keysStack.addArrangedSubview(makeRow(titles: symbolRows[1], indent: 14))
            keysStack.addArrangedSubview(makePageRow(titles: symbolRows[2], pageKey: "123"))
            keysStack.addArrangedSubview(makeBottomRow(toggleTitle: "ABC"))
        case .nav:
            // v1.6.21: navigation page — Esc/Tab, Mac clipboard paste,
            // Cmd shortcuts, then inverted-T arrows.
            keysStack.addArrangedSubview(makeRow(titles: ["Esc", "Tab", "Mac", "↩", "⧉", "⎘"]))
            keysStack.addArrangedSubview(makeCenteredKey("↑"))
            keysStack.addArrangedSubview(makeRow(titles: ["←", "↓", "→"]))
            keysStack.addArrangedSubview(makeBottomRow(toggleTitle: "ABC"))
        }
        refreshAccessoryToggles()
        // v1.9.3: the row count just changed (number row, page) —
        // re-measure so the keyboard height fits the new content.
        applyKeyboardHeight()
    }

    /// One key centered in its row (used for the ↑ arrow).
    private func makeCenteredKey(_ title: String) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4
        row.distribution = .fillEqually
        row.addArrangedSubview(UIView())
        row.addArrangedSubview(makeKey(title))
        row.addArrangedSubview(UIView())
        return row
    }

    private func makeRow(titles: [String], indent: CGFloat = 0) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4
        row.distribution = .fillEqually
        if indent > 0 {
            row.isLayoutMarginsRelativeArrangement = true
            row.layoutMargins = UIEdgeInsets(top: 0, left: indent, bottom: 0, right: indent)
        }
        for title in titles {
            row.addArrangedSubview(makeKey(title))
        }
        return row
    }

    /// Shift row: fixed-width shift + letters + fixed-width backspace.
    private func makeShiftRow(titles: [String]) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4
        row.distribution = .fill
        let shift = makeKey("⇧")
        styleShiftKey(shift)
        shift.widthAnchor.constraint(equalToConstant: 48).isActive = true
        row.addArrangedSubview(shift)
        for title in titles {
            row.addArrangedSubview(makeKey(title))
        }
        let back = makeKey("⌫")
        back.widthAnchor.constraint(equalToConstant: 48).isActive = true
        row.addArrangedSubview(back)
        return row
    }

    /// Symbol rows: fixed-width page key + symbols + fixed-width backspace.
    private func makePageRow(titles: [String], pageKey: String) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4
        row.distribution = .fill
        let pk = makeKey(pageKey)
        pk.titleLabel?.font = .systemFont(ofSize: 15)
        pk.widthAnchor.constraint(equalToConstant: 56).isActive = true
        row.addArrangedSubview(pk)
        for title in titles {
            row.addArrangedSubview(makeKey(title))
        }
        let back = makeKey("⌫")
        back.widthAnchor.constraint(equalToConstant: 48).isActive = true
        row.addArrangedSubview(back)
        return row
    }

    /// Bottom row: page toggle, emoji key, wide space, return.
    private func makeBottomRow(toggleTitle: String) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4
        row.distribution = .fill
        let toggle = makeKey(toggleTitle)
        toggle.titleLabel?.font = .systemFont(ofSize: 15)
        toggle.widthAnchor.constraint(equalToConstant: 56).isActive = true
        let emoji = makeKey("😀")
        // v2: glyph SF Symbol, bukan emoji — dispatch tetap lewat title "😀" di makeKey.
        emoji.setTitle("", for: .normal)
        emoji.setImage(UIImage(systemName: "face.smiling"), for: .normal)
        emoji.tintColor = .label
        emoji.widthAnchor.constraint(equalToConstant: 56).isActive = true
        // Space gets its own button: visible label "space", sends " ".
        // v1.6.21: swiping left/right on it moves the Mac text cursor
        // (Gboard-style) — ~28pt of travel per arrow key.
        let space = UIButton(type: .system)
        space.setTitle("space", for: .normal)
        space.titleLabel?.font = .systemFont(ofSize: 13)
        space.setTitleColor(.secondaryLabel, for: .normal)
        space.backgroundColor = .kbKey
        space.layer.cornerRadius = 8
        styleKeyShadow(space)
        space.addTarget(self, action: #selector(spaceTapped), for: .touchUpInside)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(spacePan(_:)))
        space.addGestureRecognizer(pan)
        let ret = makeKey("⏎")
        ret.widthAnchor.constraint(equalToConstant: 56).isActive = true
        row.addArrangedSubview(toggle)
        row.addArrangedSubview(emoji)
        row.addArrangedSubview(space)
        row.addArrangedSubview(ret)
        return row
    }

    private func makeKey(_ title: String) -> UIButton {
        // v1.9.2: KeyButton — its touch area extends 3pt past the
        // visible frame, so taps in the gaps between keys still hit
        // the nearer key instead of missing (see KeyButton above).
        // v1.9.3: every key is a fixed height — the iOS standard
        // 42pt (or the picker's 46/50) — so keys are finger-sized
        // like the system keyboard; the keyboard's total height
        // follows the content (applyKeyboardHeight measures it).
        let key = KeyButton(type: .system)
        key.heightAnchor.constraint(equalToConstant: keyHeight).isActive = true
        key.setTitle(title, for: .normal)
        key.titleLabel?.font = .systemFont(ofSize: 20)
        key.setTitleColor(.label, for: .normal)
        key.backgroundColor = .kbKey
        // v1.9.0: Liquid Glass iOS 27 — rounder keys (8pt) + a soft
        // drop shadow in light mode only. Dark keys sit flat, like
        // the system keyboard.
        key.layer.cornerRadius = 8
        styleKeyShadow(key)
        key.addTarget(self, action: #selector(keyTouchDown(_:)), for: .touchDown)
        key.addTarget(self, action: #selector(keyTouchUp(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        if title == "⇧" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(shiftTapped), for: .touchUpInside)
        } else if title == "⌫" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(backspaceTapped), for: .touchUpInside)
            let long = UILongPressGestureRecognizer(target: self, action: #selector(backspaceLongPress(_:)))
            long.minimumPressDuration = 0.4
            key.addGestureRecognizer(long)
        } else if title == "123" || title == "ABC" || title == "#+=" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(pageTapped(_:)), for: .touchUpInside)
        } else if title == "⏎" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(returnTapped), for: .touchUpInside)
        } else if title == "😀" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(emojiTapped), for: .touchUpInside)
        } else if title == "Esc" {
            styleSpecialKey(key)
            key.titleLabel?.font = .systemFont(ofSize: 15)
            key.addTarget(self, action: #selector(escTapped), for: .touchUpInside)
        } else if title == "Tab" {
            styleSpecialKey(key)
            key.titleLabel?.font = .systemFont(ofSize: 15)
            key.addTarget(self, action: #selector(tabTapped), for: .touchUpInside)
        } else if title == "Mac" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(pasteMacClipboard), for: .touchUpInside)
        } else if title == "↩" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(undoTapped), for: .touchUpInside)
        } else if title == "⧉" {
            // Copy; long-press = Select All (Cmd+A). Releasing after
            // the long-press also fires copy — so long-press copies
            // the whole selection in one gesture.
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(copyTapped), for: .touchUpInside)
            let long = UILongPressGestureRecognizer(target: self, action: #selector(selectAllLongPress(_:)))
            long.minimumPressDuration = 0.5
            key.addGestureRecognizer(long)
        } else if title == "⎘" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(pasteShortcutTapped), for: .touchUpInside)
        } else if title == "←" || title == "→" || title == "↑" || title == "↓" {
            styleSpecialKey(key)
            key.addTarget(self, action: #selector(arrowTapped(_:)), for: .touchUpInside)
        } else {
            key.addTarget(self, action: #selector(charTapped(_:)), for: .touchUpInside)
            // v1.6.21: long-press a letter for accented variants
            // (à á â …) or "." for domain suffixes (.com/.net/.id).
            // lowercased lookup so shifted ("A") works too.
            if Self.accentMap[title.lowercased()] != nil {
                let long = UILongPressGestureRecognizer(target: self, action: #selector(accentLongPress(_:)))
                long.minimumPressDuration = 0.5
                key.addGestureRecognizer(long)
            }
        }
        return key
    }

    private func styleSpecialKey(_ key: UIButton) {
        key.backgroundColor = .kbSpecial
    }

    /// v1.9.0: Liquid Glass key shadow — a soft drop shadow under the
    /// key in light mode only (white keys on the light-gray board).
    /// In dark mode the keys sit flat, exactly like the iOS 27 dark
    /// keyboard. Shadows are plain layer values, so a theme change
    /// rebuilds the keys (traitCollectionDidChange) to re-apply them.
    private func styleKeyShadow(_ key: UIButton) {
        if traitCollection.userInterfaceStyle == .light {
            key.layer.shadowColor = UIColor.black.cgColor
            key.layer.shadowOpacity = 0.18
            key.layer.shadowRadius = 1.5
            key.layer.shadowOffset = CGSize(width: 0, height: 1)
            key.layer.masksToBounds = false
        } else {
            key.layer.shadowOpacity = 0
        }
    }

    private func styleShiftKey(_ key: UIButton) {
        if capsLock {
            key.backgroundColor = .kbAccent
            key.setTitleColor(.white, for: .normal)
        } else if shifted {
            key.backgroundColor = .kbSpecialActive
        } else {
            key.backgroundColor = .kbSpecial
        }
    }

    // MARK: - Key popup

    @objc private func keyTouchDown(_ sender: UIButton) {
        guard let title = sender.currentTitle, !title.isEmpty else { return }
        popupLabel.text = title
        popupLabel.sizeToFit()
        let frameInView = sender.convert(sender.bounds, to: view)
        var frame = frameInView
        frame.size.width = max(frame.width + 16, 44)
        frame.size.height = 52
        frame.origin.x = frameInView.midX - frame.width / 2
        frame.origin.y = frameInView.minY - 58
        popupLabel.frame = frame
        popupLabel.isHidden = false
    }

    @objc private func keyTouchUp(_ sender: UIButton) {
        popupLabel.isHidden = true
    }

    // MARK: - Actions

    @objc private func charTapped(_ sender: UIButton) {
        // v1.6.21: a long-press just showed the accent popup — the
        // release tap must not also insert the base letter.
        if accentLongPressFired {
            accentLongPressFired = false
            return
        }
        hideAccentPopup()
        guard let ch = sender.currentTitle, !ch.isEmpty else { return }
        // v1.6.21: auto-capitalize the first letter after ". ".
        // v1.9.0: in iPhone mode the "before" text AND the current
        // word come from the local field (documentContextBeforeInput),
        // not from sentPreview / the keyboard's own tracking.
        let beforeText = inputMode == .local
            ? (textDocumentProxy.documentContextBeforeInput ?? "")
            : sentPreview
        let atWordStart = inputMode == .local ? currentLocalWord().isEmpty : currentWord.isEmpty
        let send = (atWordStart && beforeText.hasSuffix(". ")) ? ch.uppercased() : ch
        tapHaptic()
        if translateMode {
            // v1.8.0: type into the local translate source instead.
            let t = (translateSource.isEmpty || translateSource.hasSuffix(". ")) ? send.uppercased() : send
            translateSource += t
            if shifted && !capsLock { shifted = false; rebuildKeys() }
            refreshTranslateBar()
            return
        }
        if deliverText(send) {
            sentPreview += send
            currentWord += send
            if shifted && !capsLock {
                shifted = false
                rebuildKeys()
            }
        }
        refreshSuggestions()
    }

    @objc private func spaceTapped() {
        // v1.6.21: a spacebar swipe just moved the cursor — the
        // release tap must not also insert a space.
        if spacePanUsed {
            spacePanUsed = false
            return
        }
        hideAccentPopup()
        tapHaptic()
        if translateMode {
            translateSource += " "
            refreshTranslateBar()
            return
        }
        // v1.6.22: snippet expansion — if the word just typed is a
        // snippet key, erase it and type the full text instead, then
        // the space lands after the expansion as usual.
        // v1.9.0: in iPhone mode the word comes from the local field.
        let snippetWord = inputMode == .local ? currentLocalWord() : currentWord
        if !snippetWord.isEmpty, let expansion = snippets[snippetWord] {
            for _ in snippetWord { _ = deliverKey(code: 51) }
            if deliverText(expansion) {
                sentPreview = String(sentPreview.dropLast(snippetWord.count)) + expansion
                currentWord = ""
            }
        }
        if deliverText(" ") {
            sentPreview += " "
            currentWord = ""
        }
        refreshSuggestions()
    }

    @objc private func backspaceTapped() {
        hideAccentPopup()
        tapHaptic()
        if translateMode {
            translateSource = String(translateSource.dropLast())
            translateResult = nil
            translateSendButton.isHidden = true
            translateResultLabel.text = ""
            refreshTranslateBar()
            return
        }
        if deliverKey(code: 51) {
            sentPreview = String(sentPreview.dropLast())
            currentWord = String(currentWord.dropLast())
            refreshSuggestions()
        }
    }

    @objc private func backspaceLongPress(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            backspaceRepeatCount = 0
            backspaceTimer?.invalidate()
            backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                self.backspaceRepeatCount += 1
                if self.backspaceRepeatCount > 8 {
                    // v1.6.22: held ~1s — switch to whole-word
                    // deletion (Option+Backspace) at a slower rate,
                    // exactly like the iOS system keyboard.
                    self.backspaceTimer?.invalidate()
                    self.backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
                        self?.deleteWord()
                    }
                    self.deleteWord()
                } else {
                    self.backspaceTapped()
                }
            }
        case .ended, .cancelled:
            backspaceTimer?.invalidate()
            backspaceTimer = nil
        default:
            break
        }
    }

    /// v1.6.22: delete one whole word (Option+Backspace on macOS).
    private func deleteWord() {
        tapHaptic()
        if translateMode {
            if let lastSpace = translateSource.lastIndex(of: " ") {
                translateSource = String(translateSource[..<lastSpace])
            } else {
                translateSource = ""
            }
            translateResult = nil
            translateSendButton.isHidden = true
            translateResultLabel.text = ""
            refreshTranslateBar()
            return
        }
        if deliverKey(code: 51, mods: ["alt"]) {
            // Preview bookkeeping: drop the last word.
            if let lastSpace = sentPreview.lastIndex(of: " ") {
                sentPreview = String(sentPreview[..<lastSpace])
            } else {
                sentPreview = ""
            }
            currentWord = ""
            refreshSuggestions()
        }
    }

    @objc private func returnTapped() {
        hideAccentPopup()
        tapHaptic()
        if translateMode {
            translateTapped()
            return
        }
        if deliverKey(code: 36) {
            sentPreview = ""
            currentWord = ""
            refreshSuggestions()
        }
    }

    @objc private func shiftTapped() {
        hideAccentPopup()
        tapHaptic()
        let now = Date()
        if now.timeIntervalSince(lastShiftTap) < 0.35 {
            // Double-tap = caps lock (iOS behavior).
            capsLock.toggle()
            shifted = capsLock
        } else {
            capsLock = false
            shifted.toggle()
        }
        lastShiftTap = now
        rebuildKeys()
    }

    @objc private func pageTapped(_ sender: UIButton) {
        hideAccentPopup()
        tapHaptic()
        switch sender.currentTitle {
        case "123": page = .numbers
        case "#+=": page = .symbols
        default: page = .letters
        }
        rebuildKeys()
    }

    // MARK: - v1.6.21: nav page, spacebar cursor, accents, haptics

    private func tapHaptic() {
        haptic.impactOccurred()
        haptic.prepare()
        // v1.8.1: the playInputClick call stays but is a silent
        // no-op now — it only sounds when the root view adopts
        // UIInputViewAudioFeedback, and that custom root view was
        // removed in v1.8.1 (it is suspected of breaking keyboard
        // loading on-device). Haptics above still fire.
        UIDevice.current.playInputClick()
    }

    private func refreshAccessoryToggles() {
        navToggleButton?.backgroundColor = (page == .nav) ? .kbSpecialActive : .clear
        numRowToggleButton?.backgroundColor = showNumberRow ? .kbSpecialActive : .clear
        translateToggleButton?.backgroundColor = translateMode ? .kbSpecialActive : .clear
        // v1.9.0: the mode key shows the current target and is
        // highlighted while in Mac mode (local mode = plain).
        modeToggleButton?.setTitle(inputMode == .mac ? "Mac" : "iPhone", for: .normal)
        modeToggleButton?.backgroundColor = (inputMode == .mac) ? .kbSpecialActive : .clear
    }

    // MARK: - v1.9.0: input routing (Mac vs iPhone local)

    /// Route a text insertion to the active target. Mac mode sends
    /// to the Mac via the transport (with its text-field gate);
    /// iPhone mode types into this iPhone's own text field via
    /// textDocumentProxy — no Mac connection needed, no gate.
    /// Returns true if the text was delivered.
    @discardableResult
    private func deliverText(_ text: String) -> Bool {
        if inputMode == .local {
            textDocumentProxy.insertText(text)
            pushLocalUndo(text: text, isInsertion: true)
            return true
        }
        return transport.sendText(text)
    }

    /// Route a Mac keycode to the active target. In iPhone mode the
    /// keycode is translated to a textDocumentProxy operation:
    /// 51 Delete -> deleteBackward (alt = whole word), 36 Return ->
    /// "\n", 48 Tab -> "\t", 123/124/125/126 arrows -> move the
    /// cursor by one character (up/down have no line API, so they
    /// move by one character too). Esc (53) and Cmd shortcuts have
    /// no local equivalent — their own actions handle those.
    @discardableResult
    private func deliverKey(code: Int, mods: [String] = []) -> Bool {
        if inputMode == .local {
            switch code {
            case 51: // Delete
                if mods.contains("alt") {
                    deleteWordLocally()
                } else {
                    // Remember what was deleted, for local undo.
                    let before = textDocumentProxy.documentContextBeforeInput ?? ""
                    if let last = before.last {
                        pushLocalUndo(text: String(last), isInsertion: false)
                    }
                    textDocumentProxy.deleteBackward()
                }
                return true
            case 36: // Return
                textDocumentProxy.insertText("\n")
                pushLocalUndo(text: "\n", isInsertion: true)
                return true
            case 48: // Tab
                textDocumentProxy.insertText("\t")
                pushLocalUndo(text: "\t", isInsertion: true)
                return true
            case 123: // Left
                textDocumentProxy.adjustTextPosition(byCharacterOffset: -1)
                return true
            case 124: // Right
                textDocumentProxy.adjustTextPosition(byCharacterOffset: 1)
                return true
            case 125, 126: // Down / Up — no line API; one char.
                textDocumentProxy.adjustTextPosition(byCharacterOffset: code == 126 ? -1 : 1)
                return true
            default:
                return false
            }
        }
        return transport.sendKey(code: code, mods: mods)
    }

    /// The word before the cursor in the LOCAL text field. Used for
    /// suggestions/snippet lookup in iPhone mode — the keyboard
    /// cannot assume its own currentWord is right there, because the
    /// user may have moved the cursor or typed with another keyboard.
    private func currentLocalWord() -> String {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        var word = ""
        for ch in before.reversed() {
            if ch == " " || ch == "\n" || ch == "\t" { break }
            word.insert(ch, at: word.startIndex)
        }
        return word
    }

    /// Delete one whole word before the cursor in the local field
    /// (Option+Backspace equivalent): trailing spaces first, then
    /// the word. Remembered for local undo.
    private func deleteWordLocally() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        var count = 0
        var idx = before.endIndex
        while idx > before.startIndex, before[before.index(before: idx)] == " " {
            idx = before.index(before: idx); count += 1
        }
        while idx > before.startIndex, before[before.index(before: idx)] != " " {
            idx = before.index(before: idx); count += 1
        }
        guard count > 0 else { return }
        let deleted = String(before.suffix(count))
        pushLocalUndo(text: deleted, isInsertion: false)
        for _ in 0..<count { textDocumentProxy.deleteBackward() }
    }

    /// Push an edit onto the local undo stack. Single-character
    /// insertions coalesce into the previous insertion, so Undo
    /// removes the last typed word/segment instead of one letter.
    private func pushLocalUndo(text: String, isInsertion: Bool) {
        if isInsertion, let last = localUndoStack.last, last.isInsertion,
           text.count == 1, text != " ", text != "\n", text != "\t" {
            localUndoStack[localUndoStack.count - 1].text += text
        } else {
            localUndoStack.append((text: text, isInsertion: isInsertion))
        }
        if localUndoStack.count > 50 { localUndoStack.removeFirst() }
    }

    /// Local undo: pop the last edit this keyboard made in the local
    /// field and reverse it. Best effort only — if the user moved
    /// the cursor since, it undoes at the current cursor instead.
    private func undoLocally() {
        guard let last = localUndoStack.popLast() else { return }
        if last.isInsertion {
            for _ in last.text { textDocumentProxy.deleteBackward() }
        } else {
            textDocumentProxy.insertText(last.text)
        }
    }

    /// Local copy: the selection, or the current word when nothing
    /// is selected. Local paste: the iPhone clipboard. Local
    /// select-all has no textDocumentProxy API, so long-press Copy
    /// copies the whole field instead.
    private func copyLocally() {
        let text = textDocumentProxy.selectedText ?? currentLocalWord()
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
    }

    private func pasteLocally() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
        textDocumentProxy.insertText(text)
        pushLocalUndo(text: text, isInsertion: true)
    }

    private func copyAllLocally() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let after = textDocumentProxy.documentContextAfterInput ?? ""
        let all = before + after
        guard !all.isEmpty else { return }
        UIPasteboard.general.string = all
    }

    /// The dedicated mode key (v1.9.0): tap to switch Mac ↔ iPhone.
    /// Persists in the App Group; the undo stack only makes sense in
    /// local mode, so switching to Mac clears it.
    @objc private func modeToggleTapped() {
        tapHaptic()
        setInputMode(inputMode == .mac ? .local : .mac)
    }

    private func setInputMode(_ mode: InputMode) {
        inputMode = mode
        UserDefaults(suiteName: KeyboardTransport.appGroupID)?.set(
            mode == .local ? "local" : "mac", forKey: "remotekey.inputMode")
        if mode == .mac { localUndoStack.removeAll() }
        refreshAccessoryToggles()
        refreshStatus()
        refreshTranslateBar()
        refreshSuggestions()
    }

    @objc private func navToggleTapped() {
        tapHaptic()
        if page == .nav {
            page = pageBeforeNav
        } else {
            pageBeforeNav = page
            page = .nav
        }
        rebuildKeys()
    }

    @objc private func numRowToggleTapped() {
        tapHaptic()
        showNumberRow.toggle()
        UserDefaults(suiteName: KeyboardTransport.appGroupID)?.set(showNumberRow, forKey: "remotekey.showNumberRow")
        rebuildKeys()
    }

    // MARK: - v1.8.0: translate mode (free Google endpoint)

    @objc private func translateToggleTapped() {
        tapHaptic()
        setTranslateMode(!translateMode)
    }

    /// Translate mode on/off. While on, letter/space/backspace/return
    /// keys type into the local source text instead of the Mac, the
    /// suggestion bar hides, and the emoji picker stays off — the two
    /// modes are mutually exclusive.
    private func setTranslateMode(_ on: Bool) {
        translateMode = on
        if on { setEmojiMode(false) }
        translateBar.isHidden = !on
        suggestionBar.isHidden = on
        // v1.9.1: the bar adds ~70pt on top of the (adjustable) base
        // height, so the keys keep their full size.
        applyKeyboardHeight()
        if !on {
            translateResult = nil
            translateSendButton.isHidden = true
            translateResultLabel.text = ""
        }
        refreshTranslateBar()
        refreshAccessoryToggles()
    }

    private func refreshTranslateBar() {
        translateSourceLabel.text = translateSource.isEmpty ? "Ketik teks yang mau diterjemah…" : translateSource
        translateSourceLabel.textColor = translateSource.isEmpty ? .secondaryLabel : .label
        // v1.9.0: the send button inserts locally in iPhone mode.
        translateSendButton.setTitle(inputMode == .local ? "Sisipkan" : "Kirim ke Mac", for: .normal)
        let ready = !translateSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !translateBusy
        translateButton.isEnabled = ready
        translateButton.alpha = ready ? 1 : 0.5
    }

    /// v1.9.1: rebuild the target-language menu (checkmark on the
    /// current language) and show its name on the button.
    private func refreshTranslateTargetMenu() {
        let actions = Self.translateLanguages.map { lang in
            UIAction(title: lang.name, state: lang.code == translateTarget ? .on : .off) { [weak self] _ in
                self?.setTranslateTarget(code: lang.code)
            }
        }
        translateTargetButton?.menu = UIMenu(title: "Bahasa target", children: actions)
        let name = Self.translateLanguages.first(where: { $0.code == translateTarget })?.name ?? translateTarget
        translateTargetButton?.setTitle(name, for: .normal)
    }

    /// v1.9.1: pick a new target language from the menu. Persists in
    /// the App Group so the choice survives keyboard restarts.
    private func setTranslateTarget(code: String) {
        translateTarget = code
        UserDefaults(suiteName: KeyboardTransport.appGroupID)?.set(code, forKey: "remotekey.translateTarget")
        // A previous result was for another language — clear it.
        translateResult = nil
        translateSendButton.isHidden = true
        translateResultLabel.text = ""
        refreshTranslateTargetMenu()
        refreshTranslateBar()
    }

    @objc private func translateTapped() {
        let text = translateSource.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !translateBusy else { return }
        hideAccentPopup()
        tapHaptic()
        translateBusy = true
        translateResultLabel.text = "Menerjemahkan…"
        translateResultLabel.textColor = .secondaryLabel
        translateSendButton.isHidden = true
        refreshTranslateBar()
        // v1.9.2: on HTTP 429 the engine retries automatically
        // (up to 3x with backoff) — show that instead of failing.
        GoogleFreeTranslator.translate(text, to: translateTarget, onRetry: { [weak self] attempt, maxAttempts in
            self?.translateResultLabel.text = "Google membatasi — mencoba lagi (\(attempt)/\(maxAttempts - 1))…"
            self?.translateResultLabel.textColor = .secondaryLabel
        }) { [weak self] result in
            guard let self = self else { return }
            self.translateBusy = false
            switch result {
            case .success(let out):
                self.translateResult = out.text
                self.translateResultLabel.text = out.text
                self.translateResultLabel.textColor = .label
                self.translateSendButton.isHidden = false
            case .failure(let error):
                self.translateResult = nil
                self.translateResultLabel.text = error.userMessage
                self.translateResultLabel.textColor = .secondaryLabel
                self.translateSendButton.isHidden = true
            }
            self.refreshTranslateBar()
        }
    }

    @objc private func translateSendTapped() {
        guard let result = translateResult, !result.isEmpty else { return }
        tapHaptic()
        // v1.9.0: in iPhone mode the result is inserted into the
        // local field ("Sisipkan"); in Mac mode it goes to the Mac.
        if deliverText(result) {
            sentPreview += result
            currentWord = ""
            // Ready for the next sentence; translate mode stays on.
            translateSource = ""
            translateResult = nil
            translateSendButton.isHidden = true
            translateResultLabel.text = ""
            refreshTranslateBar()
        }
    }

    // MARK: Nav-page keys (macOS keycodes: Esc 53, Tab 48,
    // Left 123, Right 124, Down 125, Up 126, A 0, Z 6, C 8, V 9)

    @objc private func escTapped() {
        tapHaptic()
        // v1.9.0: Esc has no local equivalent — in iPhone mode it
        // dismisses the keyboard instead.
        if inputMode == .local { dismissKeyboard(); return }
        _ = deliverKey(code: 53)
    }

    @objc private func tabTapped() {
        tapHaptic()
        _ = deliverKey(code: 48)
    }

    @objc private func arrowTapped(_ sender: UIButton) {
        tapHaptic()
        let code: Int
        switch sender.currentTitle {
        case "←": code = 123
        case "→": code = 124
        case "↑": code = 126
        default: code = 125
        }
        _ = deliverKey(code: code)
    }

    @objc private func undoTapped() {
        tapHaptic()
        // v1.9.0: in iPhone mode Cmd+Z reverses the last edit this
        // keyboard made locally; in Mac mode it goes to the Mac.
        if inputMode == .local { undoLocally(); return }
        _ = deliverKey(code: 6, mods: ["cmd"])
    }

    @objc private func copyTapped() {
        tapHaptic()
        // v1.9.0: in iPhone mode this copies the local selection
        // (or current word) to the iPhone clipboard.
        if inputMode == .local { copyLocally(); return }
        _ = deliverKey(code: 8, mods: ["cmd"])
    }

    @objc private func selectAllLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        tapHaptic()
        // v1.9.0: no select-all API for the local field — long-press
        // Copy copies the whole local field instead.
        if inputMode == .local { copyAllLocally(); return }
        _ = deliverKey(code: 0, mods: ["cmd"])
    }

    @objc private func pasteShortcutTapped() {
        tapHaptic()
        // v1.9.0: in iPhone mode this pastes the iPhone clipboard.
        if inputMode == .local { pasteLocally(); return }
        _ = deliverKey(code: 9, mods: ["cmd"])
    }

    @objc private func pasteMacClipboard() {
        // Mac key: fetch the Mac clipboard and type it. The text
        // arrives via transport.onClipboardText (set in viewDidLoad)
        // and is sent with the same text-field gate as typing.
        tapHaptic()
        // v1.9.0: in iPhone mode the "Mac" key pastes the iPhone
        // clipboard instead — the Mac clipboard is unreachable
        // without a Mac connection anyway.
        if inputMode == .local { pasteLocally(); return }
        guard transport.canTypeIntoMac else { return }
        transport.requestClipboard()
    }

    // MARK: Spacebar cursor (Gboard-style)

    @objc private func spacePan(_ gesture: UIPanGestureRecognizer) {
        // v1.8.0: in translate mode the spacebar types locally — a
        // swipe must not move the Mac cursor.
        if translateMode { return }
        let x = gesture.location(in: gesture.view).x
        switch gesture.state {
        case .began:
            spacePanLastX = x
            spacePanAccum = 0
        case .changed:
            spacePanAccum += x - spacePanLastX
            spacePanLastX = x
            while spacePanAccum >= 28 {
                spacePanAccum -= 28
                spacePanUsed = true
                // v1.9.0: in iPhone mode this moves the LOCAL cursor.
                _ = deliverKey(code: 124)
            }
            while spacePanAccum <= -28 {
                spacePanAccum += 28
                spacePanUsed = true
                _ = deliverKey(code: 123)
            }
        default:
            spacePanAccum = 0
        }
    }

    // MARK: v1.6.22 — two-finger trackpad mode

    /// Two-finger swipe anywhere on the keyboard moves the Mac mouse
    /// cursor (relative deltas, ×1.5 — the trackpad in the app uses
    /// the sensitivity slider; the keyboard keeps a fixed factor).
    /// Unlike typing, mouse movement is NOT gated by the text-field
    /// filter — the cursor works anywhere on the Mac.
    /// v1.9.0: Mac-only — in iPhone mode there is no Mac mouse to move.
    @objc private func trackpadPan(_ gesture: UIPanGestureRecognizer) {
        guard inputMode == .mac else { return }
        switch gesture.state {
        case .began:
            trackpadPanLast = gesture.location(in: view)
        case .changed:
            let p = gesture.location(in: view)
            let dx = Int((p.x - trackpadPanLast.x) * 1.5)
            let dy = Int((p.y - trackpadPanLast.y) * 1.5)
            trackpadPanLast = p
            transport.sendMouseMove(dx: dx, dy: dy)
        default:
            break
        }
    }

    // MARK: Long-press accents

    @objc private func accentLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began,
              let key = gesture.view as? UIButton,
              let title = key.currentTitle,
              let variants = Self.accentMap[title.lowercased()] else { return }
        accentLongPressFired = true
        popupLabel.isHidden = true
        tapHaptic()
        showAccentPopup(above: key, variants: variants)
    }

    /// Shared popup strip (v1.6.21 accents, v1.6.22 emoji skin tones):
    /// a row of variant buttons floating above `view`. `isEmoji`
    /// marks tone variants so tapping one sends an emoji (with
    /// recents) instead of plain text.
    private func showAccentPopup(above anchor: UIView, variants: [String], isEmoji: Bool = false) {
        hideAccentPopup()
        accentPopupIsEmoji = isEmoji
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 2
        stack.distribution = .fillEqually
        stack.backgroundColor = .kbBackground
        stack.layer.cornerRadius = 8
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)
        for variant in variants {
            let b = UIButton(type: .system)
            b.setTitle(variant, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 20)
            b.setTitleColor(.label, for: .normal)
            b.backgroundColor = .kbKey
            b.layer.cornerRadius = 6
            b.addTarget(self, action: #selector(accentVariantTapped(_:)), for: .touchUpInside)
            stack.addArrangedSubview(b)
        }
        let frameInView = anchor.convert(anchor.bounds, to: view)
        let width = min(CGFloat(variants.count) * 44 + 8, view.bounds.width - 12)
        // Clamped to y >= 4: emoji-grid cells near the top would
        // otherwise push the popup off-screen (v1.6.22 tones).
        var frame = CGRect(x: frameInView.midX - width / 2, y: max(4, frameInView.minY - 58),
                           width: width, height: 52)
        frame.origin.x = max(6, min(frame.origin.x, view.bounds.width - width - 6))
        stack.frame = frame
        view.addSubview(stack)
        accentPopup = stack
    }

    @objc private func accentVariantTapped(_ sender: UIButton) {
        guard let variant = sender.currentTitle, !variant.isEmpty else { return }
        if accentPopupIsEmoji {
            // v1.6.22: a skin-tone variant — sendEmoji hides the
            // popup, plays the haptic/click, and records recents.
            sendEmoji(variant)
        } else {
            hideAccentPopup()
            tapHaptic()
            if translateMode {
                translateSource += variant
                refreshTranslateBar()
                return
            }
            if deliverText(variant) {
                sentPreview += variant
                currentWord += variant
                refreshSuggestions()
            }
        }
    }

    private func hideAccentPopup() {
        accentPopup?.removeFromSuperview()
        accentPopup = nil
    }

    // MARK: - Suggestions

    private func refreshSuggestions() {
        // v1.9.0: in iPhone mode the word comes from the local field
        // (the user may have moved the cursor or typed elsewhere).
        let word = (inputMode == .local ? currentLocalWord() : currentWord).lowercased()
        // v1.6.22: completions come from the active wordlist —
        // Indonesian by default, English when picked in Setup.
        let list = (suggestLanguage == "en") ? Self.wordListEN : Self.wordList
        var completions: [String] = []
        if !word.isEmpty {
            for w in list where w.hasPrefix(word) && w != word {
                completions.append(w)
                if completions.count == 2 { break }
            }
        }
        // Slot 0 = current word (tap = accept + space); slots 1-2 = completions.
        suggestionButtons[0].setTitle(word.isEmpty ? "" : word, for: .normal)
        suggestionButtons[1].setTitle(completions.count > 0 ? completions[0] : "", for: .normal)
        suggestionButtons[2].setTitle(completions.count > 1 ? completions[1] : "", for: .normal)
    }

    @objc private func suggestionTapped(_ sender: UIButton) {
        guard let title = sender.currentTitle, !title.isEmpty else { return }
        hideAccentPopup()
        tapHaptic()
        // v1.9.0: in iPhone mode the current word lives in the local
        // field — delete it there first, then insert the completion.
        let word = inputMode == .local ? currentLocalWord() : currentWord
        if sender.tag == 0 {
            // Accept the word as-is + space.
            if deliverText(" ") {
                sentPreview += " "
                currentWord = ""
            }
        } else {
            // Send the remaining letters of the completion + space.
            // In Mac mode the Mac already holds the typed word, so
            // only the suffix is sent. In iPhone mode the word was
            // just deleted from the local field, so the FULL
            // completion is inserted instead.
            let suffix = String(title.dropFirst(word.count))
            if inputMode == .local {
                for _ in word { _ = deliverKey(code: 51) }
                if deliverText(title) { sentPreview += title }
            } else if !suffix.isEmpty {
                _ = deliverText(suffix); sentPreview += suffix
            }
            if deliverText(" ") { sentPreview += " " }
            currentWord = ""
        }
        refreshSuggestions()
    }

    // MARK: - Emoji mode

    @objc private func emojiTapped() {
        // v1.8.0: emoji picker and translate mode are exclusive.
        if translateMode { setTranslateMode(false) }
        setEmojiMode(true)
    }

    @objc private func emojiBackToLetters() {
        setEmojiMode(false)
    }

    private func setEmojiMode(_ on: Bool) {
        emojiMode = on
        emojiContainer.isHidden = !on
        suggestionBar.isHidden = on
        keysStack.isHidden = on
        // v1.9.1: the picker adds ~40pt on top of the (adjustable) base height.
        applyKeyboardHeight()
        if on {
            emojiSearchField.text = ""
            searchQuery = ""
            emojiCollectionView.reloadData()
        }
        view.layoutIfNeeded()
    }

    @objc private func emojiSearchChanged() {
        searchQuery = emojiSearchField.text ?? ""
        emojiCollectionView.reloadData()
    }

    @objc private func emojiCategoryTapped(_ sender: UIButton) {
        // tag -1 = recents (section 0); tag N = first section of group N.
        var section = 0
        if sender.tag >= 0 {
            var idx = recentEmojis.isEmpty ? 0 : 1
            for (i, group) in Self.emojiGroups.enumerated() {
                if i == sender.tag { section = idx; break }
                idx += group.subgroups.count
            }
        }
        guard section < emojiSections.count else { return }
        emojiCollectionView.scrollToItem(at: IndexPath(item: 0, section: section),
                                         at: .top, animated: true)
    }

    private func sendEmoji(_ emoji: String) {
        hideAccentPopup()
        tapHaptic()
        if deliverText(emoji) {
            sentPreview += emoji
            currentWord = ""
            var recents = recentEmojis
            recents.removeAll { $0 == emoji }
            recents.insert(emoji, at: 0)
            recentEmojis = Array(recents.prefix(24))
            refreshSuggestions()
        }
    }

    // MARK: v1.6.22 — emoji skin tones

    /// Long-press a toneable emoji in the picker: show the five skin
    /// tones in the same popup strip as accents. Tapping a tone
    /// sends it (and records it in recents) like any other emoji.
    @objc private func emojiToneLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let point = gesture.location(in: emojiCollectionView)
        guard let indexPath = emojiCollectionView.indexPathForItem(at: point),
              let cell = emojiCollectionView.cellForItem(at: indexPath) else { return }
        let emoji = emojiSections[indexPath.section].emojis[indexPath.item]
        // Strip the variation selector (U+FE0F) first: the dataset
        // stores some bases with it ("✌️") and some without ("👍"),
        // but the tone sequence is always base + tone, no VS16.
        let base = String(emoji.unicodeScalars.filter { $0.value != 0xFE0F })
        guard Self.toneableEmoji.contains(base) else { return }
        tapHaptic()
        let tones = ["🏻", "🏼", "🏽", "🏾", "🏿"]
        showAccentPopup(above: cell, variants: tones.map { base + $0 }, isEmoji: true)
    }

    // MARK: - Status + preview


    private func refreshStatus() {
        // v1.9.0: iPhone mode types locally — no Mac connection or
        // Full Access needed, so the Mac status chain does not apply.
        if inputMode == .local {
            statusDot.backgroundColor = .kbSuccess
            statusLabel.text = "iPhone — ketik lokal"
            return
        }
        if !hasFullAccess {
            statusDot.backgroundColor = .kbDanger
            statusLabel.text = "Nyalakan Allow Full Access di Settings"
        } else if transport.isScanning {
            // v1.9.4: honest in-progress state — the USB scan is
            // running (and retries every few seconds), it has not
            // given up yet.
            statusDot.backgroundColor = .kbSearching
            statusLabel.text = "Mencari Mac via USB…"
        } else if !transport.hasPairedHost {
            statusDot.backgroundColor = .kbDanger
            // v1.6.20: with no saved server the keyboard scans the USB
            // tether subnet itself (172.20.10.2/.3/.4) — if the cable
            // is in, it connects anyway; this text only shows when
            // even that scan found nothing.
            statusLabel.text = "Buka RemoteKey dulu / colok kabel USB"
        } else if !transport.isConnected {
            statusDot.backgroundColor = .kbSearching
            statusLabel.text = "Menghubungkan ke Mac…"
        } else if transport.macTextFocus == false {
            statusDot.backgroundColor = .kbSearching
            statusLabel.text = transport.macFrontApp.isEmpty
                ? "Mac bukan di kolom teks"
                : "\(transport.macFrontApp) — bukan kolom teks"
        } else if transport.macTextFocus == true {
            statusDot.backgroundColor = .kbSuccess
            statusLabel.text = transport.macFrontApp.isEmpty
                ? "Mac di kolom teks"
                : "\(transport.macFrontApp) — kolom teks"
        } else {
            statusDot.backgroundColor = .systemGray
            statusLabel.text = "Memeriksa kolom teks Mac…"
        }
    }
}

/// v1.9.0 — Liquid Glass iOS 27 palette, follows the phone theme.
///
/// Light: the system keyboard look — light-gray background, white
/// keys with a soft shadow, gray function keys. Dark: the v1.7.0
/// flat dark palette, unchanged. The four theme colors are dynamic
/// (UIColor { traitCollection in ... }), so UIKit re-resolves them
/// automatically when the phone switches light/dark — only the key
/// shadows need manual work (see traitCollectionDidChange).
/// Accent + status hues are the iOS system hues and read fine on
/// both themes, so they stay fixed.
private extension UIColor {
    static let kbBackground = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255, alpha: 1)
            : UIColor(red: 0xD1 / 255, green: 0xD1 / 255, blue: 0xD6 / 255, alpha: 1)
    }
    static let kbKey = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0x2C / 255, green: 0x2C / 255, blue: 0x2E / 255, alpha: 1)
            : .white
    }
    static let kbSpecial = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0x3A / 255, green: 0x3A / 255, blue: 0x3C / 255, alpha: 1)
            : UIColor(red: 0xAB / 255, green: 0xAD / 255, blue: 0xB3 / 255, alpha: 1)
    }
    static let kbSpecialActive = UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0x48 / 255, green: 0x48 / 255, blue: 0x4A / 255, alpha: 1)
            : UIColor(red: 0x8E / 255, green: 0x8E / 255, blue: 0x93 / 255, alpha: 1)
    }
    static let kbAccent = UIColor(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255, alpha: 1)
    static let kbSuccess = UIColor(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255, alpha: 1)
    static let kbSearching = UIColor(red: 0xFF / 255, green: 0xD6 / 255, blue: 0x0A / 255, alpha: 1)
    static let kbDanger = UIColor(red: 0xFF / 255, green: 0x45 / 255, blue: 0x3A / 255, alpha: 1)
}

// MARK: - Emoji grid


private final class EmojiCell: UICollectionViewCell {
    let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 28)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

private final class EmojiHeaderView: UICollectionReusableView {
    let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .secondaryLabel
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

extension KeyboardViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    func numberOfSections(in collectionView: UICollectionView) -> Int {
        emojiSections.count
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        emojiSections[section].emojis.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "emoji", for: indexPath) as! EmojiCell
        cell.label.text = emojiSections[indexPath.section].emojis[indexPath.item]
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "header", for: indexPath) as! EmojiHeaderView
        header.label.text = emojiSections[indexPath.section].title
        return header
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, referenceSizeForHeaderInSection section: Int) -> CGSize {
        CGSize(width: collectionView.bounds.width, height: 22)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        sendEmoji(emojiSections[indexPath.section].emojis[indexPath.item])
    }
}
