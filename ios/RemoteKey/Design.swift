import SwiftUI
import UIKit

/// Liquid Glass v2 — revisi "programmer yang paham desain" (v1.7.0).
///
/// Bukan kaca di mana-mana: satu aksen biru solid #0A84FF untuk aksi
/// utama, hijau/kuning/merah HANYA untuk status koneksi, sisanya
/// abu-abu sistem di latar hitam. Kartu datar #1C1C1E (bukan material
/// tembus), tombol datar, radius kartu 12 / tombol 10 / key 6.
/// Semua komponen native SwiftUI — tanpa gradien dekoratif, tanpa
/// glow, tanpa emoji sebagai ikon.
enum LiquidGlass {
    /// Aksen tunggal: biru iOS #0A84FF, hanya untuk aksi utama.
    static let accent = Color(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255)

    /// Status: terhubung.
    static let success = Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
    /// Status: sedang mencari perangkat.
    static let searching = Color(red: 0xFF / 255, green: 0xD6 / 255, blue: 0x0A / 255)
    /// Status: putus / gagal.
    static let danger = Color(red: 0xFF / 255, green: 0x45 / 255, blue: 0x3A / 255)

    /// Latar app (hitam sistem).
    static let background = Color.black
    /// Kartu datar.
    static let card = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
    /// Tombol / key datar.
    static let keyFill = Color(red: 0x2C / 255, green: 0x2C / 255, blue: 0x2E / 255)
    /// Teks sekunder.
    static let secondaryText = Color(red: 0xAE / 255, green: 0xAE / 255, blue: 0xB2 / 255)

    /// Kartu datar: isi #1C1C1E + sudut 12. Tanpa material, tanpa
    /// garis, tanpa bayangan. Dipakai untuk kartu status, panel,
    /// dan tile shortcut.
    struct Card: ViewModifier {
        var radius: CGFloat = 12

        func body(content: Content) -> some View {
            content
                .background(LiquidGlass.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
    }

    /// Tombol keyboard datar: isi #2C2C2E + sudut 6.
    /// Saat aktif (modifier nyala) isinya aksen biru solid.
    struct Key: ViewModifier {
        var radius: CGFloat = 6
        var isActive: Bool = false
        var isPressed: Bool = false

        func body(content: Content) -> some View {
            content
                .background(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(isActive ? LiquidGlass.accent : LiquidGlass.keyFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(isPressed ? Color.black.opacity(0.20) : Color.clear)
                )
        }
    }
}

extension View {
    func glassCard(radius: CGFloat = 12) -> some View {
        modifier(LiquidGlass.Card(radius: radius))
    }

    func glassKey(radius: CGFloat = 6, isActive: Bool = false, isPressed: Bool = false) -> some View {
        modifier(LiquidGlass.Key(radius: radius, isActive: isActive, isPressed: isPressed))
    }
}

/// Penyesuaian layout per perangkat — iPhone & iPad, portrait &
/// landscape, masing-masing pas di ukurannya.
enum Adaptive {
    /// true di iPad (termasuk iPad mini / Pro / Air).
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// Tinggi tombol keyboard: iPad lebih besar, iPhone landscape
    /// (vertical size class compact) lebih pendek supaya semua baris
    /// muat tanpa scroll, iPhone portrait standar.
    static func keyHeight(vertical: UserInterfaceSizeClass?) -> CGFloat {
        if isPad { return 56 }
        return vertical == .compact ? 34 : 46
    }

    /// Lebar maksimum konten: di layar lebar (iPad / iPhone Max
    /// landscape) konten dibatasi dan ditengahkan, tidak melebar penuh.
    static func contentMaxWidth(horizontal: UserInterfaceSizeClass?) -> CGFloat? {
        horizontal == .regular ? 860 : nil
    }

    /// Tinggi area trackpad: iPad lebih lapang, iPhone portrait
    /// lebih tinggi supaya enak digeser (v1.5.0: 400, dari 320),
    /// iPhone landscape tetap pendek supaya muat di layar.
    static func trackpadHeight(vertical: UserInterfaceSizeClass?) -> CGFloat {
        if isPad { return 480 }
        return vertical == .compact ? 280 : 400
    }
}
