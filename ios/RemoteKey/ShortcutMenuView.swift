import SwiftUI
import UIKit

/// Menu Shortcut Cepat — tab baru di ContentView.
/// Semua tombol mengirim keydown/keyup beneran (bukan teks), jadi
/// shortcut bekerja di app apa pun di Mac, termasuk kolom password.
/// Setiap tap: haptic ringan + animasi tekan.
struct ShortcutMenuView: View {
    var onMessage: (RemoteMessage) -> Void
    var isConnected: Bool

    /// v1.6.0: shortcut buatan sendiri + konfirmasi daya.
    @StateObject private var customStore = CustomShortcutStore()
    @State private var showCustomEditor = false
    @State private var editingCustom = false
    @State private var confirmPower: String?
    /// v1.6.11: konfirmasi kill app (paksa tutup = kerjaan yang
    /// belum disimpan bisa hilang).
    @State private var confirmKill = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            customSection()
            actionSection(title: "Mac", icon: "desktopcomputer", items: [
                ActionItem(label: "Kunci", hint: "Lock", systemName: "lock", action: { onMessage(.power(action: "lock")) }),
                ActionItem(label: "Tidur", hint: "Sleep", systemName: "moon.zzz", action: { onMessage(.power(action: "sleep")) }),
                ActionItem(label: "Restart", hint: "Reboot", systemName: "arrow.clockwise", action: { confirmPower = "restart" }),
                ActionItem(label: "Matikan", hint: "Shutdown", systemName: "power", action: { confirmPower = "shutdown" }),
                ActionItem(label: "Kill App", hint: "Paksa Tutup", systemName: "xmark.octagon.fill", action: { confirmKill = true }),
            ])
            section(title: "Konfirmasi", icon: "checkmark.circle", items: [
                ShortcutItem(label: "Enter", hint: "Konfirmasi", systemName: "return", mods: [], code: 36),
                ShortcutItem(label: "Esc", hint: "Batal", systemName: "escape", mods: [], code: 53),
            ])
            actionSection(title: "Aplikasi", icon: "square.grid.2x2", items: [
                ActionItem(label: "Safari", hint: "Browser", systemName: "safari", action: { onMessage(.launch(app: "Safari")) }),
                ActionItem(label: "Finder", hint: "File", systemName: "folder", action: { onMessage(.launch(app: "Finder")) }),
                ActionItem(label: "Terminal", hint: "Shell", systemName: "terminal", action: { onMessage(.launch(app: "Terminal")) }),
                ActionItem(label: "Notes", hint: "Catatan", systemName: "note.text", action: { onMessage(.launch(app: "Notes")) }),
                ActionItem(label: "Music", hint: "Musik", systemName: "music.note", action: { onMessage(.launch(app: "Music")) }),
                ActionItem(label: "Mail", hint: "Email", systemName: "envelope", action: { onMessage(.launch(app: "Mail")) }),
                ActionItem(label: "Kalender", hint: "Calendar", systemName: "calendar", action: { onMessage(.launch(app: "Calendar")) }),
                ActionItem(label: "Foto", hint: "Photos", systemName: "photo", action: { onMessage(.launch(app: "Photos")) }),
                ActionItem(label: "Pesan", hint: "Messages", systemName: "message", action: { onMessage(.launch(app: "Messages")) }),
                ActionItem(label: "Pengaturan", hint: "Settings", systemName: "gearshape", action: { onMessage(.launch(app: "System Settings")) }),
            ])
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
                ShortcutItem(label: "Tempel Polos", hint: "⇧⌥⌘V", systemName: "clipboard", mods: ["cmd", "alt", "shift"], code: 9),
                ShortcutItem(label: "Cari & Ganti", hint: "⌥⌘F", systemName: "magnifyingglass", mods: ["cmd", "alt"], code: 3),
                ShortcutItem(label: "Hapus Kata", hint: "⌥⌫", systemName: "delete.left", mods: ["alt"], code: 51),
                ShortcutItem(label: "Hapus Baris", hint: "⌘⌫", systemName: "delete.left.fill", mods: ["cmd"], code: 51),
                ShortcutItem(label: "Cetak", hint: "⌘P", systemName: "printer", mods: ["cmd"], code: 35),
                ShortcutItem(label: "Simpan Sebagai", hint: "⇧⌘S", systemName: "square.and.arrow.down.on.square", mods: ["cmd", "shift"], code: 1),
                ShortcutItem(label: "Jendela Baru", hint: "⌘N", systemName: "macwindow", mods: ["cmd"], code: 45),
                ShortcutItem(label: "Perbesar", hint: "⌘=", systemName: "plus.magnifyingglass", mods: ["cmd"], code: 24),
                ShortcutItem(label: "Perkecil", hint: "⌘-", systemName: "minus.magnifyingglass", mods: ["cmd"], code: 27),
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
                ShortcutItem(label: "Sembunyikan Semua", hint: "⌥⌘H", systemName: "eye.slash.fill", mods: ["cmd", "alt"], code: 4),
                ShortcutItem(label: "Keluar (Logout)", hint: "⇧⌘Q", systemName: "door.left.hand.open", mods: ["cmd", "shift"], code: 12),
            ])
            section(title: "App & Jendela", icon: "macwindow.on.rectangle", items: [
                ShortcutItem(label: "Ganti Jendela", hint: "⌘`", systemName: "rectangle.2.swap", mods: ["cmd"], code: 50),
                ShortcutItem(label: "Tab Berikut", hint: "⌃⇥", systemName: "arrow.right.square", mods: ["ctrl"], code: 48),
                ShortcutItem(label: "Tab Sebelumnya", hint: "⌃⇧⇥", systemName: "arrow.left.square", mods: ["ctrl", "shift"], code: 48),
                ShortcutItem(label: "Buka Ulang Tab", hint: "⇧⌘T", systemName: "arrow.uturn.backward.square", mods: ["cmd", "shift"], code: 17),
                ShortcutItem(label: "Layar Penuh", hint: "⌃⌘F", systemName: "arrow.up.left.and.arrow.down.right", mods: ["ctrl", "cmd"], code: 3),
                ShortcutItem(label: "Launchpad", hint: "F4", systemName: "square.grid.3x3.fill", mods: [], code: 118),
                ShortcutItem(label: "Jendela App", hint: "⌃↓", systemName: "rectangle.stack", mods: ["ctrl"], code: 125),
                ShortcutItem(label: "Awal Dokumen", hint: "⌘↑", systemName: "arrow.up.to.line.compact", mods: ["cmd"], code: 126),
                ShortcutItem(label: "Akhir Dokumen", hint: "⌘↓", systemName: "arrow.down.to.line.compact", mods: ["cmd"], code: 125),
            ])
            section(title: "Browser & File", icon: "folder", items: [
                ShortcutItem(label: "Refresh", hint: "⌘R", systemName: "arrow.clockwise", mods: ["cmd"], code: 15),
                ShortcutItem(label: "Alamat Bar", hint: "⌘L", systemName: "link", mods: ["cmd"], code: 37),
                ShortcutItem(label: "Riwayat", hint: "⌘Y", systemName: "clock.arrow.circlepath", mods: ["cmd"], code: 16),
                ShortcutItem(label: "Unduhan", hint: "⌥⌘L", systemName: "arrow.down.circle", mods: ["cmd", "alt"], code: 37),
                ShortcutItem(label: "Mode Privat", hint: "⇧⌘N", systemName: "eye.slash", mods: ["cmd", "shift"], code: 45),
                ShortcutItem(label: "Ke Folder…", hint: "⇧⌘G", systemName: "folder.badge.plus", mods: ["cmd", "shift"], code: 5),
                ShortcutItem(label: "Info File", hint: "⌘I", systemName: "info.circle", mods: ["cmd"], code: 34),
                ShortcutItem(label: "File Tersembunyi", hint: "⇧⌘.", systemName: "eye", mods: ["cmd", "shift"], code: 47),
                ShortcutItem(label: "Eject", hint: "⌘E", systemName: "eject", mods: ["cmd"], code: 14),
                ShortcutItem(label: "Kosongkan Sampah", hint: "⇧⌘⌫", systemName: "trash", mods: ["cmd", "shift"], code: 51),
                ShortcutItem(label: "Emoji", hint: "⌃⌘Space", systemName: "face.smiling", mods: ["ctrl", "cmd"], code: 49),
                ShortcutItem(label: "Rekam Layar", hint: "⇧⌘5", systemName: "record.circle", mods: ["cmd", "shift"], code: 23),
                ShortcutItem(label: "Screenshot Clipboard", hint: "⌃⇧⌘4", systemName: "doc.on.clipboard", mods: ["ctrl", "cmd", "shift"], code: 21),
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
        .sheet(isPresented: $showCustomEditor) {
            CustomShortcutEditorView { item in customStore.add(item) }
        }
        .alert(confirmPower == "restart" ? "Restart Mac?" : "Matikan Mac?",
               isPresented: Binding(
                   get: { confirmPower != nil },
                   set: { if !$0 { confirmPower = nil } }
               )) {
            Button(confirmPower == "restart" ? "Restart" : "Matikan", role: .destructive) {
                if let action = confirmPower { onMessage(.power(action: action)) }
                confirmPower = nil
            }
            Button("Batal", role: .cancel) { confirmPower = nil }
        } message: {
            Text(confirmPower == "restart" ? "Mac akan restart sekarang." : "Mac akan mati sekarang.")
        }
        .alert("Kill App?", isPresented: $confirmKill) {
            Button("Paksa Tutup", role: .destructive) {
                onMessage(.killFront)
                confirmKill = false
            }
            Button("Batal", role: .cancel) { confirmKill = false }
        } message: {
            Text("Aplikasi yang sedang aktif di Mac akan langsung dimatikan (paksa). Kerjaan yang belum disimpan bisa hilang.")
        }
    }

    /// v1.6.0: shortcut buatan sendiri — tile kirim kombinasi,
    /// mode Edit (tap tile = hapus), "+" buka editor.
    private func customSection() -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "star")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LiquidGlass.accent)
                Text("Buat Sendiri")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                if !customStore.items.isEmpty {
                    Button(editingCustom ? "Selesai" : "Edit") {
                        editingCustom.toggle()
                    }
                    .font(.caption)
                    .fontWeight(.semibold)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(customStore.items) { item in
                    ShortcutTile(label: item.name, hint: item.hint, systemName: editingCustom ? "trash" : "star.fill") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        if editingCustom {
                            customStore.remove(item)
                            if customStore.items.isEmpty { editingCustom = false }
                        } else {
                            onMessage(.key(code: item.code, down: true, mods: item.mods))
                            onMessage(.key(code: item.code, down: false, mods: item.mods))
                        }
                    }
                }
                ShortcutTile(label: "Buat Baru", hint: "Rekam", systemName: "plus") {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showCustomEditor = true
                }
            }
        }
    }

    /// v1.6.0: tile aksi bebas (daya, buka aplikasi) — bukan keycode.
    private func actionSection(title: String, icon: String, items: [ActionItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LiquidGlass.accent)
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(items, id: \.label) { item in
                    ShortcutTile(label: item.label, hint: item.hint, systemName: item.systemName) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        item.action()
                    }
                }
            }
        }
    }

    private func section(title: String, icon: String, items: [ShortcutItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LiquidGlass.accent)
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(items, id: \.label) { item in
                    ShortcutTile(label: item.label, hint: item.hint, systemName: item.systemName) {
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

/// v1.6.0: tile aksi bebas (daya, buka aplikasi) — bukan keycode.
private struct ActionItem {
    let label: String
    let hint: String
    let systemName: String
    let action: () -> Void
}

/// v1.6.5: press highlight driven by the button's own pressed state.
/// The old tile used .simultaneousGesture(DragGesture(minimumDistance: 0))
/// just for the highlight — that drag gesture claimed every touch that
/// started on a tile, so the ScrollView could not scroll from a tile
/// (scrolling only worked from empty areas). A ButtonStyle's
/// configuration.isPressed gives the same highlight with no competing
/// gesture, so drag-from-tile scrolls the page again.
private struct PressHighlightStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(configuration.isPressed ? Color.black.opacity(0.08) : Color.clear)
            )
    }
}

private struct ShortcutTile: View {
    let label: String
    let hint: String
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(LiquidGlass.accent)
                Text(label)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(hint)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .glassCard(radius: 14)
        }
        .buttonStyle(PressHighlightStyle())
    }
}
