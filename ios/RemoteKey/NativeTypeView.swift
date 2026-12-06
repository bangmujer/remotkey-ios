import SwiftUI
import UIKit

/// Ketik — menu sendiri (v1.6.2): ketik pakai keyboard NATIVE iPhone,
/// tiap huruf langsung dikirim ke Mac (live typing).
///
/// Beda dengan Tempel (kirim clipboard sekali jadi) dan keyboard
/// virtual di app (tombol per tombol): di sini user mengetik seperti
/// biasa di keyboard iOS — autocorrect + kapital otomatis DIMATIKAN
/// supaya teks yang tampil di layar HP sama persis dengan yang
/// dikirim ke Mac (kalau autocorrect aktif, iOS bisa mengubah huruf
/// yang sudah terkirim diam-diam).
///
/// Cara kerja: setiap perubahan teks dihitung diff-nya terhadap
/// baseline terakhir — huruf baru dikirim lewat sendText, hapusan
/// (backspace) dikirim sebagai tombol Delete (keycode 51), edit di
/// tengah dihitung sebagai hapus + ketik ulang. Tombol Bersihkan
/// hanya mengosongkan kolom di HP (tidak menghapus teks di Mac).
struct NativeTypeView: View {
    let isConnected: Bool
    let onText: (String) -> Void
    let onMessage: (RemoteMessage) -> Void
    /// v1.6.13: tab Layar menanam view ini TANPA auto-focus — keyboard
    /// baru muncul saat user mengetuk screenshot (focusToken naik).
    /// Tab Ketik memakai default (autoFocus true, token 0 = tidak
    /// pernah dipicu dari luar).
    var autoFocus: Bool = true
    var focusToken: Binding<Int> = .constant(0)
    /// v1.6.17: filter kolom teks — status fokus Mac dari server
    /// (nil = belum/tidak bisa ditentukan, dianggap boleh).
    var macTextFocus: Bool? = nil
    var macFrontApp: String = ""

    /// v1.6.17: bolehkah ketikan dikirim ke Mac? Hanya false yang
    /// memblokir — unknown tetap boleh (fail-open).
    private var canType: Bool { macTextFocus != false }

    /// Label pill status fokus Mac.
    private var focusLabel: String {
        switch macTextFocus {
        case .some(true):
            return macFrontApp.isEmpty ? "Mac di kolom teks" : "\(macFrontApp) — kolom teks"
        case .some(false):
            return macFrontApp.isEmpty
                ? "Mac bukan di kolom teks — ketikan tidak dikirim"
                : "\(macFrontApp) — bukan kolom teks, ketikan tidak dikirim"
        case .none:
            return "Memeriksa kolom teks Mac…"
        }
    }

    @State private var text = ""
    @State private var baseline = ""
    @State private var suppressDiff = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 12) {
            // MARK: Area ketik — tap di mana saja untuk buka keyboard.
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "keyboard")
                        .foregroundColor(LiquidGlass.accent)
                    Text("Ketik di sini")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    Spacer()
                    Text(focused ? "Keyboard aktif" : "Ketuk untuk mengetik")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                // v1.6.17: pill status kolom teks Mac.
                HStack(spacing: 6) {
                    Circle()
                        .fill(macTextFocus == true ? LiquidGlass.success : macTextFocus == false ? LiquidGlass.searching : Color.gray)
                        .frame(width: 8, height: 8)
                    Text(focusLabel)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                TextField("Ketik, teks langsung masuk ke Mac…", text: $text)
                    .textFieldStyle(.plain)
                    .font(.body)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($focused)
                    .submitLabel(.return)
                    .onSubmit { sendReturn() }
                    // v1.6.13: tombol Selesai di atas keyboard (tutup
                    // keyboard) + fokus dari luar (tab Layar: ketuk
                    // screenshot -> keyboard muncul).
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button("Selesai") { focused = false }
                        }
                    }
                    .onChange(of: focusToken.wrappedValue) { _ in
                        if focusToken.wrappedValue > 0 {
                            focused = true
                        }
                    }
                    .onChange(of: text) { newText in
                        applyDiff(newText: newText)
                    }
                Text("Setiap huruf dikirim langsung ke Mac — ketik seperti biasa, backspace juga ikut terhapus di Mac.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(14)
            .glassCard(radius: 16)
            .onTapGesture { focused = true }
            .disabled(!isConnected)

            // MARK: Aksi cepat
            HStack(spacing: 12) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    sendReturn()
                } label: {
                    Label("Enter", systemImage: "return")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    suppressDiff = true
                    text = ""
                } label: {
                    Label("Bersihkan", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .disabled(!isConnected)

            if !isConnected {
                Text("Sambungkan dulu ke Mac di Setup.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .onAppear {
            if isConnected && autoFocus {
                focused = true
            }
        }
    }

    // MARK: - Diff: kirim hanya perubahan (huruf baru / hapusan)

    private func applyDiff(newText: String) {
        if suppressDiff {
            suppressDiff = false
            baseline = newText
            return
        }
        guard isConnected else {
            baseline = newText
            return
        }
        guard canType else {
            // v1.6.18 (revisi v1.6.17): Mac bukan di kolom teks —
            // ketikan DIBUANG, bukan ditahan. v1.6.17 menahan lalu
            // flush belakangan, tapi itu membingungkan: teks yang
            // diketik menit lalu tiba-tiba muncul. Sekarang: begitu
            // Mac masuk kolom teks, ketikan BARU langsung muncul.
            baseline = newText
            return
        }
        let oldChars = Array(baseline)
        let newChars = Array(newText)
        var prefix = 0
        while prefix < oldChars.count && prefix < newChars.count && oldChars[prefix] == newChars[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < (oldChars.count - prefix) && suffix < (newChars.count - prefix)
            && oldChars[oldChars.count - 1 - suffix] == newChars[newChars.count - 1 - suffix] {
            suffix += 1
        }
        let deleteCount = oldChars.count - prefix - suffix
        for _ in 0..<deleteCount {
            onMessage(.key(code: 51, down: true, mods: []))
            onMessage(.key(code: 51, down: false, mods: []))
        }
        if prefix + suffix < newChars.count {
            let inserted = String(newChars[prefix..<(newChars.count - suffix)])
            if !inserted.isEmpty {
                onText(inserted)
            }
        }
        baseline = newText
    }

    private func sendReturn() {
        // v1.6.17: Enter yang nyasar ke Finder bisa membuka file —
        // tahan juga kalau Mac bukan di kolom teks.
        guard canType else { return }
        onMessage(.key(code: 36, down: true, mods: []))
        onMessage(.key(code: 36, down: false, mods: []))
    }
}
