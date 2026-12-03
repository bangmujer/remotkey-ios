import SwiftUI

/// Shortcut buatan sendiri (v1.6.0): rekam kombinasi tombol sendiri
/// jadi tile di tab Shortcut. Tersimpan di UserDefaults sebagai JSON,
/// jadi tetap ada setelah app ditutup.
struct CustomShortcut: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var mods: [String]
    var code: Int
    var label: String   // label tombol yang dipilih, misal "S"

    /// Hint ala macOS, misal "⇧⌘S".
    var hint: String {
        var s = ""
        if mods.contains("ctrl") { s += "⌃" }
        if mods.contains("alt") { s += "⌥" }
        if mods.contains("shift") { s += "⇧" }
        if mods.contains("cmd") { s += "⌘" }
        return s + label
    }
}

final class CustomShortcutStore: ObservableObject {
    @Published var items: [CustomShortcut] = [] {
        didSet { save() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: "remotekey.customShortcuts"),
           let decoded = try? JSONDecoder().decode([CustomShortcut].self, from: data) {
            items = decoded
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: "remotekey.customShortcuts")
        }
    }

    func add(_ item: CustomShortcut) { items.append(item) }
    func remove(_ item: CustomShortcut) { items.removeAll { $0.id == item.id } }
}

/// Sheet editor: nama + modifier + satu tombol keyboard.
struct CustomShortcutEditorView: View {
    var onSave: (CustomShortcut) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var mods: Set<String> = ["cmd"]
    @State private var selectedCode: Int? = 1   // S
    @State private var selectedLabel = "S"

    /// (label, keycode) — keycode sama dengan tabel di Models.swift.
    static let keys: [(label: String, code: Int)] = [
        ("A", 0), ("B", 11), ("C", 8), ("D", 2), ("E", 14), ("F", 3),
        ("G", 5), ("H", 4), ("I", 34), ("J", 38), ("K", 40), ("L", 37),
        ("M", 46), ("N", 45), ("O", 31), ("P", 35), ("Q", 12), ("R", 15),
        ("S", 1), ("T", 17), ("U", 32), ("V", 9), ("W", 13), ("X", 7),
        ("Y", 16), ("Z", 6),
        ("0", 29), ("1", 18), ("2", 19), ("3", 20), ("4", 21), ("5", 23),
        ("6", 22), ("7", 26), ("8", 28), ("9", 25),
        ("F1", 122), ("F2", 120), ("F3", 99), ("F4", 118), ("F5", 96),
        ("F6", 97), ("F7", 98), ("F8", 100), ("F9", 101), ("F10", 109),
        ("F11", 103), ("F12", 111),
        ("←", 123), ("→", 124), ("↑", 126), ("↓", 125),
        ("Space", 49), ("Return", 36), ("Delete", 51), ("Tab", 48), ("Esc", 53),
    ]

    private var previewHint: String {
        var s = ""
        if mods.contains("ctrl") { s += "⌃" }
        if mods.contains("alt") { s += "⌥" }
        if mods.contains("shift") { s += "⇧" }
        if mods.contains("cmd") { s += "⌘" }
        return s + selectedLabel
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Nama")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        TextField("Misal: Screenshot", text: $name)
                            .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Modifier")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        HStack(spacing: 10) {
                            modChip(symbol: "⌘", label: "Cmd", key: "cmd")
                            modChip(symbol: "⌥", label: "Opt", key: "alt")
                            modChip(symbol: "⌃", label: "Ctrl", key: "ctrl")
                            modChip(symbol: "⇧", label: "Shift", key: "shift")
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Tombol")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                            ForEach(Self.keys, id: \.code) { key in
                                Button {
                                    selectedCode = key.code
                                    selectedLabel = key.label
                                } label: {
                                    Text(key.label)
                                        .font(.system(size: 13, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(
                                            selectedCode == key.code
                                                ? AnyShapeStyle(LiquidGlass.accent)
                                                : AnyShapeStyle(Color.secondary.opacity(0.12))
                                        )
                                        .foregroundColor(selectedCode == key.code ? .white : .primary)
                                        .cornerRadius(8)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Text("Hasil: \(previewHint)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .padding()
            }
            .navigationTitle("Shortcut Baru")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        let item = CustomShortcut(
                            name: trimmed.isEmpty ? previewHint : trimmed,
                            mods: Array(mods),
                            code: selectedCode ?? 1,
                            label: selectedLabel
                        )
                        onSave(item)
                        dismiss()
                    }
                    .disabled(selectedCode == nil)
                }
            }
        }
    }

    private func modChip(symbol: String, label: String, key: String) -> some View {
        Button {
            if mods.contains(key) { mods.remove(key) } else { mods.insert(key) }
        } label: {
            VStack(spacing: 2) {
                Text(symbol).font(.system(size: 18, weight: .semibold))
                Text(label).font(.system(size: 11, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(mods.contains(key) ? AnyShapeStyle(LiquidGlass.accent) : AnyShapeStyle(Color.secondary.opacity(0.12)))
            .foregroundColor(mods.contains(key) ? .white : .primary)
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }
}
