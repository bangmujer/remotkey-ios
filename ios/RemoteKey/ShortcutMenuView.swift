import SwiftUI
import UIKit

/// Menu Shortcut Cepat — tab baru di ContentView.
/// Semua tombol mengirim keydown/keyup beneran (bukan teks), jadi
/// shortcut bekerja di app apa pun di Mac, termasuk kolom password.
/// Setiap tap: haptic ringan + animasi tekan.
struct ShortcutMenuView: View {
    var onMessage: (RemoteMessage) -> Void
    var isConnected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            section(title: "Edit", icon: "pencil.and.scribble", items: [
                ShortcutItem(label: "Salin", hint: "⌘C", systemName: "doc.on.doc", mods: ["cmd"], code: 8),
                ShortcutItem(label: "Tempel", hint: "⌘V", systemName: "clipboard", mods: ["cmd"], code: 9),
                ShortcutItem(label: "Potong", hint: "⌘X", systemName: "scissors", mods: ["cmd"], code: 7),
                ShortcutItem(label: "Urungkan", hint: "⌘Z", systemName: "arrow.uturn.backward", mods: ["cmd"], code: 6),
                ShortcutItem(label: "Ulangi", hint: "⇧⌘Z", systemName: "arrow.uturn.forward", mods: ["cmd", "shift"], code: 6),
                ShortcutItem(label: "Pilih Semua", hint: "⌘A", systemName: "textformat.abc", mods: ["cmd"], code: 0),
                ShortcutItem(label: "Cari", hint: "⌘F", systemName: "magnifyingglass", mods: ["cmd"], code: 3),
                ShortcutItem(label: "Simpan", hint: "⌘S", systemName: "square.and.arrow.down", mods: ["cmd"], code: 1),
                ShortcutItem(label: "Tutup", hint: "⌘W", systemName: "xmark.square", mods: ["cmd"], code: 13),
                ShortcutItem(label: "Tab Baru", hint: "⌘T", systemName: "plus.square.on.square", mods: ["cmd"], code: 17),
                ShortcutItem(label: "Keluar App", hint: "⌘Q", systemName: "power", mods: ["cmd"], code: 12),
                ShortcutItem(label: "Duplikat", hint: "⌘D", systemName: "plus.square", mods: ["cmd"], code: 2),
            ])
            section(title: "Format Teks", icon: "textformat", items: [
                ShortcutItem(label: "Tebal", hint: "⌘B", systemName: "bold", mods: ["cmd"], code: 11),
                ShortcutItem(label: "Miring", hint: "⌘I", systemName: "italic", mods: ["cmd"], code: 34),
                ShortcutItem(label: "Garis Bawah", hint: "⌘U", systemName: "underline", mods: ["cmd"], code: 32),
            ])
            section(title: "Sistem macOS", icon: "gearshape", items: [
                ShortcutItem(label: "Spotlight", hint: "⌘Space", systemName: "magnifyingglass.circle", mods: ["cmd"], code: 49),
                ShortcutItem(label: "Ganti App", hint: "⌘Tab", systemName: "rectangle.on.rectangle", mods: ["cmd"], code: 48),
                ShortcutItem(label: "Mission Control", hint: "⌃↑", systemName: "square.grid.3x3", mods: ["ctrl"], code: 126),
                ShortcutItem(label: "Tampil Desktop", hint: "F11", systemName: "desktopcomputer", mods: [], code: 103),
                ShortcutItem(label: "Screenshot", hint: "⇧⌘3", systemName: "camera", mods: ["cmd", "shift"], code: 20),
                ShortcutItem(label: "Screenshot Area", hint: "⇧⌘4", systemName: "crop", mods: ["cmd", "shift"], code: 21),
                ShortcutItem(label: "Kunci Layar", hint: "⌃⌘Q", systemName: "lock", mods: ["ctrl", "cmd"], code: 12),
                ShortcutItem(label: "Paksa Keluar", hint: "⌥⌘Esc", systemName: "exclamationmark.triangle", mods: ["cmd", "alt"], code: 53),
                ShortcutItem(label: "Sembunyikan", hint: "⌘H", systemName: "eye.slash", mods: ["cmd"], code: 4),
                ShortcutItem(label: "Minimalkan", hint: "⌘M", systemName: "minus.square", mods: ["cmd"], code: 46),
            ])
            section(title: "Navigasi", icon: "arrow.left.arrow.right", items: [
                ShortcutItem(label: "Awal", hint: "Home", systemName: "arrow.up.to.line", mods: [], code: 115),
                ShortcutItem(label: "Akhir", hint: "End", systemName: "arrow.down.to.line", mods: [], code: 119),
                ShortcutItem(label: "PgUp", hint: "PgUp", systemName: "chevron.up.2", mods: [], code: 116),
                ShortcutItem(label: "PgDn", hint: "PgDn", systemName: "chevron.down.2", mods: [], code: 121),
                ShortcutItem(label: "Awal Baris", hint: "⌘←", systemName: "arrow.left.to.line", mods: ["cmd"], code: 123),
                ShortcutItem(label: "Akhir Baris", hint: "⌘→", systemName: "arrow.right.to.line", mods: ["cmd"], code: 124),
                ShortcutItem(label: "Kata Kiri", hint: "⌥←", systemName: "arrow.left", mods: ["alt"], code: 123),
                ShortcutItem(label: "Kata Kanan", hint: "⌥→", systemName: "arrow.right", mods: ["alt"], code: 124),
            ])
        }
        .disabled(!isConnected)
    }

    private func section(title: String, icon: String, items: [ShortcutItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.blue)
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(items, id: \.label) { item in
                    ShortcutTile(item: item) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onMessage(.key(code: item.code, down: true, mods: item.mods))
                        onMessage(.key(code: item.code, down: false, mods: item.mods))
                    }
                }
            }
        }
    }
}

private struct ShortcutItem {
    let label: String
    let hint: String
    let systemName: String
    let mods: [String]
    let code: Int
}

private struct ShortcutTile: View {
    let item: ShortcutItem
    let action: () -> Void

    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: item.systemName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.blue)
                Text(item.label)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(item.hint)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(isPressed ? Color(.systemGray4) : Color(.systemGray6))
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
    }
}
