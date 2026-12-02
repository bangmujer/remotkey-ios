import SwiftUI

/// Full keyboard: F1-F12 row, QWERTY, arrows, and sticky modifiers.
///
/// Sticky modifier behaviour (tap once = applies to next key only,
/// tap twice = locked until tapped again):
/// - shift / ctrl / alt (Option) / cmd (Command)
/// Modifier state is kept here and attached to every key message as
/// `mods`, so Cmd+C, Alt+Tab, etc. work as real shortcuts, not text.
struct KeyboardView: View {
    var onMessage: (RemoteMessage) -> Void
    @State private var sticky: Set<String> = []
    @State private var locked: Set<String> = []

    private var activeMods: [String] {
        Array(sticky.union(locked)).sorted()
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(0..<MacKey.rows.count, id: \.self) { rowIndex in
                HStack(spacing: 4) {
                    ForEach(MacKey.rows[rowIndex], id: \.label) { key in
                        KeyButton(
                            label: displayLabel(for: key),
                            isActive: isModifierActive(key),
                            action: { press(key) }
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
                ShortcutButton("Tab App") { combo(["cmd"], 48) }   // Cmd+Tab
                ShortcutButton("Spotlight") { combo(["cmd"], 49) } // Cmd+Space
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
            if locked.contains(name) { return key.label.uppercased() + " 🔒" }
            if sticky.contains(name) { return key.label.uppercased() + " •" }
            return key.label
        }
        return key.label
    }

    private func isModifierActive(_ key: (label: String, code: Int)) -> Bool {
        guard MacKey.isModifier(code: key.code) else { return false }
        let name = MacKey.modName(code: key.code)
        return sticky.contains(name) || locked.contains(name)
    }

    private func press(_ key: (label: String, code: Int)) {
        if MacKey.isModifier(code: key.code) {
            toggleModifier(MacKey.modName(code: key.code))
            return
        }
        // Send down + up as one tap, with current modifiers.
        onMessage(.key(code: key.code, down: true, mods: activeMods))
        onMessage(.key(code: key.code, down: false, mods: activeMods))
        // Sticky (non-locked) modifiers clear after one key.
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
}

private struct KeyButton: View {
    let label: String
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(isActive ? Color.blue : Color(.systemGray5))
                .foregroundColor(isActive ? .white : .primary)
                .cornerRadius(8)
        }
        .buttonStyle(.plain)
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
        Button(action: action) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(.systemGray4))
                .cornerRadius(20)
        }
        .buttonStyle(.plain)
    }
}
