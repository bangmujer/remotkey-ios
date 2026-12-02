import SwiftUI
import UIKit

/// Full keyboard: F1-F12 row, QWERTY, arrows, and sticky modifiers.
///
/// v1.1:
/// - iOS-style key popup: the pressed key pops up enlarged above the
///   key while it is held (like the system keyboard), with a light
///   haptic on press-down. Fires on press-down, hides on release.
/// - Labels never wrap: single line, minimumScaleFactor, and the
///   shift key is the "⇧" symbol (was the word "shift", which wrapped).
/// - Modifier state is explicit: blue + "🔒" when locked, blue + "•"
///   when sticky for one key only.
///
/// Sticky modifier behaviour (tap once = applies to next key only,
/// tap twice = locked until tapped again):
/// - shift / ctrl / alt (Option) / cmd (Command)
/// Modifier state is kept here and attached to every key message as
/// `mods`, so Cmd+C, Alt+Tab, etc. work as real shortcuts, not text.
///
/// v1.3.3 — Hold-to-apply: hold a modifier down with one finger and
/// tap other keys with another finger — the modifier applies to every
/// key pressed while held, like a physical keyboard (hold ⌘, tap C
/// then V = copy then paste, no need to tap ⌘ again). A quick tap
/// with no other key pressed still means sticky (tap twice = lock).
struct KeyboardView: View {
    var onMessage: (RemoteMessage) -> Void
    @State private var sticky: Set<String> = []
    @State private var locked: Set<String> = []

    /// Modifier yang sedang DITAHAN (jari masih nempel di tombolnya):
    /// berlaku untuk semua tombol yang ditekan selama ditahan.
    @State private var held: Set<String> = []

    /// Modifier yang sudah dipakai buat menekan satu tombol selama
    /// ditahan — saat dilepas, modifier ini JANGAN jadi sticky
    /// (itu tadi hold, bukan tap).
    @State private var usedWhileHeld: Set<String> = []
    /// Caps Lock lokal (untuk tampilan huruf besar/kecil). Tombol caps
    /// tetap mengirim keycode 57 ke Mac, jadi Caps Lock Mac-nya ikut
    /// berubah; state ini hanya cermin tampilannya di keyboard iPhone.
    @State private var capsOn = false

    private var activeMods: [String] {
        Array(sticky.union(locked).union(held)).sorted()
    }

    /// Shift aktif (sekali / terkunci / ditahan) atau Caps Lock nyala.
    private var shiftActive: Bool {
        sticky.contains("shift") || locked.contains("shift") || held.contains("shift")
    }
    private var showUppercase: Bool { shiftActive || capsOn }

    /// Label tombol saat Shift ditekan (sama seperti keyboard Mac/iOS):
    /// 1->!, 2->@, `->~, [->{, dst. Keycode yang dikirim TETAP sama —
    /// yang berubah hanya tampilannya; Mac yang menghasilkan simbolnya.
    private static let shiftedLabels: [String: String] = [
        "`": "~", "1": "!", "2": "@", "3": "#", "4": "$", "5": "%",
        "6": "^", "7": "&", "8": "*", "9": "(", "0": ")",
        "-": "_", "=": "+", "[": "{", "]": "}", "\\": "|",
        ";": ":", "'": "\"", ",": "<", ".": ">", "/": "?",
    ]

    var body: some View {
        VStack(spacing: 6) {
            ForEach(0..<MacKey.rows.count, id: \.self) { rowIndex in
                HStack(spacing: 4) {
                    ForEach(MacKey.rows[rowIndex], id: \.label) { key in
                        KeyButton(
                            label: displayLabel(for: key),
                            isActive: isModifierActive(key) || (key.label == "caps" && capsOn),
                            action: { press(key) },
                            onRelease: MacKey.isModifier(code: key.code)
                                ? { modifierUp(MacKey.modName(code: key.code)) }
                                : nil
                        )
                    }
                }
            }
            // Shortcut bar: the combos people actually reach for.
            HStack(spacing: 8) {
                ShortcutButton("Copy") { combo(["cmd"], 8) }       // Cmd+C
                ShortcutButton("Paste") { combo(["cmd"], 9) }      // Cmd+V
                ShortcutButton("Cut") { combo(["cmd"], 7) }        // Cmd+X
                ShortcutButton("Undo") { combo(["cmd"], 6) }       // Cmd+Z
                ShortcutButton("Cmd Tab") { combo(["cmd"], 48) }   // Cmd+Tab
                ShortcutButton("Spotlight") { combo(["cmd"], 49) } // Cmd+Space
                // Force Quit: Cmd+Opt+Esc membuka jendela Force Quit di
                // Mac — pilih app yang hang, tekan Enter untuk kill.
                ShortcutButton("Force Quit") { combo(["cmd", "alt"], 53) }
            }
            .padding(.top, 4)
        }
    }

    private func displayLabel(for key: (label: String, code: Int)) -> String {
        if key.label == "space" { return "Space" }
        if key.label == "return" { return "⏎" }
        if key.label == "del" { return "⌫" }
        if key.label == "caps" { return "⇪" }
        if MacKey.isModifier(code: key.code) {
            let name = MacKey.modName(code: key.code)
            // Shift is a symbol so it can never wrap; the other
            // modifiers keep their short names. Pakai `name`, bukan
            // `key.label` — tombol kanan pakai label "cmd2"/"alt2"
            // supaya unik, tapi tampilannya tetap "cmd"/"alt".
            let base = name == "shift" ? "⇧" : name
            if locked.contains(name) { return base + "🔒" }
            if sticky.contains(name) { return base + "•" }
            return base
        }
        // Fn aktif: panah + Delete menampilkan fungsi keduanya ala
        // keyboard Mac (Fn+← = Home, Fn+⌫ = hapus ke depan).
        if activeMods.contains("fn") {
            switch key.label {
            case "left": return "Home"
            case "right": return "End"
            case "up": return "PgUp"
            case "down": return "PgDn"
            case "del": return "⌦"
            default: break
            }
        }
        // Huruf besar/kecil ala keyboard iOS: tap Shift (atau Caps
        // Lock) = semua huruf tampil besar; lepas Shift = kecil lagi.
        if key.label.count == 1, let ch = key.label.first, ch.isLetter {
            return showUppercase ? key.label.uppercased() : key.label
        }
        // Simbol ikut berubah saat Shift aktif (1->!, [->{, dst).
        if shiftActive, let shifted = Self.shiftedLabels[key.label] {
            return shifted
        }
        return key.label
    }

    private func isModifierActive(_ key: (label: String, code: Int)) -> Bool {
        guard MacKey.isModifier(code: key.code) else { return false }
        let name = MacKey.modName(code: key.code)
        return sticky.contains(name) || locked.contains(name) || held.contains(name)
    }

    private func press(_ key: (label: String, code: Int)) {
        if MacKey.isModifier(code: key.code) {
            modifierDown(MacKey.modName(code: key.code))
            return
        }
        // Caps Lock: kirim keycode 57 ke Mac (seperti biasa) + balik
        // tampilan huruf besar/kecil di keyboard iPhone.
        if key.label == "caps" {
            capsOn.toggle()
        }
        // Modifier yang sedang ditahan sudah dipakai buat tombol ini —
        // dicatat supaya pas dilepas nanti tidak jadi sticky.
        usedWhileHeld.formUnion(held)
        // Fn ala keyboard Mac: Fn+←/→/↑/↓ = Home/End/PgUp/PgDn dan
        // Fn+⌫ = hapus ke depan. Keycode di-remap di sini; flag fn
        // tidak ikut dikirim untuk tombol itu — Mac menerjemahkan
        // Fn+panah jadi Home/End dengan cara yang sama.
        let fnRemap: [Int: Int] = [123: 115, 124: 119, 126: 116, 125: 121, 51: 117]
        let sendCode = activeMods.contains("fn") ? (fnRemap[key.code] ?? key.code) : key.code
        let sendMods = (activeMods.contains("fn") && fnRemap[key.code] != nil)
            ? activeMods.filter { $0 != "fn" } : activeMods
        // Send down + up as one tap, with current modifiers.
        onMessage(.key(code: sendCode, down: true, mods: sendMods))
        onMessage(.key(code: sendCode, down: false, mods: sendMods))
        // Sticky (non-locked) modifiers clear after one key.
        // Held / locked modifiers stay: tahan ⌘, tap C lalu V = copy
        // lalu paste tanpa tap ⌘ ulang.
        sticky.removeAll()
    }

    private func combo(_ mods: [String], _ code: Int) {
        onMessage(.key(code: code, down: true, mods: mods))
        onMessage(.key(code: code, down: false, mods: mods))
    }

    private func toggleModifier(_ name: String) {
        if locked.contains(name) {
            locked.remove(name); sticky.remove(name)
        } else if sticky.contains(name) {
            sticky.remove(name); locked.insert(name)
        } else {
            sticky.insert(name)
        }
    }

    /// Modifier ditekan (jari turun): masuk ke `held`, berlaku selama
    /// ditahan — belum jadi sticky.
    private func modifierDown(_ name: String) {
        held.insert(name)
    }

    /// Modifier dilepas (jari naik): keluar dari `held`. Kalau selama
    /// ditahan tadi dipakai buat menekan tombol lain, itu tadi hold —
    /// jangan jadi sticky. Kalau tidak dipakai sama sekali, itu tap
    /// cepat — perilaku lama: sticky, tap 2x kunci.
    private func modifierUp(_ name: String) {
        held.remove(name)
        if usedWhileHeld.contains(name) {
            usedWhileHeld.remove(name)
        } else {
            toggleModifier(name)
        }
    }
}

/// One key: fires `action` on press-down (not on release), shows an
/// enlarged popup of the label above the key while held, and plays a
/// light haptic — the same feel as the iOS system keyboard.
private struct KeyButton: View {
    let label: String
    let isActive: Bool
    let action: () -> Void
    var onRelease: (() -> Void)? = nil

    @State private var isPressed = false
    @State private var didFire = false

    var body: some View {
        ZStack(alignment: .top) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isActive ? Color.blue : (isPressed ? Color(.systemGray4) : Color(.systemGray5)))
                .foregroundColor(isActive ? .white : .primary)
                .cornerRadius(10)
                .shadow(color: .black.opacity(0.08), radius: 1, x: 0, y: 1)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            guard !didFire else { return }
                            didFire = true
                            isPressed = true
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            action()
                        }
                        .onEnded { _ in
                            isPressed = false
                            didFire = false
                            onRelease?()
                        }
                )
            // iOS-style popup: bigger key floating above the pressed key.
            if isPressed {
                Text(label)
                    .font(.system(size: 24, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 56, height: 56)
                    .background(isActive ? Color.blue : Color(.systemGray6))
                    .foregroundColor(isActive ? .white : .primary)
                    .cornerRadius(12)
                    .shadow(color: .black.opacity(0.25), radius: 6, x: 0, y: 3)
                    .offset(y: -62)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                    .zIndex(1)
            }
        }
        .animation(.easeOut(duration: 0.08), value: isPressed)
    }
}

private struct ShortcutButton: View {
    let label: String
    let action: () -> Void

    init(_ label: String, action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        }) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(.systemGray4))
                .cornerRadius(20)
        }
        .buttonStyle(.plain)
    }
}
