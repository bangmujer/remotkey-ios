import SwiftUI
import UIKit

/// Liquid Glass — sistem desain ala iOS 26 / macOS 26.
///
/// Catatan toolchain: API `.glassEffect` asli butuh iOS 26 SDK
/// (Xcode 26). Workflow build jalan di macos-15 / Xcode 16, jadi
/// tampilan kaca direproduksi dengan Material + garis putih tipis +
/// highlight atas + bayangan lembut — tampil sama di iOS 16 s.d. 26
/// tanpa API yang belum tersedia di SDK build.
enum LiquidGlass {
    /// Aksen gradien biru → indigo → ungu (nuansa Apple Intelligence).
    static let accent = LinearGradient(
        colors: [.blue, .indigo, .purple],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Kartu kaca: material tipis + sudut besar + garis putih tipis
    /// + bayangan lembut. Dipakai untuk kartu status, panel lirik,
    /// tombol media, dan tile shortcut.
    struct Card: ViewModifier {
        var radius: CGFloat = 24

        func body(content: Content) -> some View {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [.white.opacity(0.55), .white.opacity(0.12)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(0.10), radius: 12, x: 0, y: 4)
        }
    }

    /// Tombol keyboard kaca: material + garis putih + bayangan kecil.
    /// Saat aktif (modifier nyala) isinya gradien aksen.
    struct Key: ViewModifier {
        var radius: CGFloat = 12
        var isActive: Bool = false
        var isPressed: Bool = false

        func body(content: Content) -> some View {
            content
                .background(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(
                            isActive
                                ? AnyShapeStyle(LiquidGlass.accent)
                                : AnyShapeStyle(.ultraThinMaterial)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(isPressed ? Color.black.opacity(0.10) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(.white.opacity(0.35), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.10), radius: 2, x: 0, y: 1)
        }
    }
}

extension View {
    func glassCard(radius: CGFloat = 24) -> some View {
        modifier(LiquidGlass.Card(radius: radius))
    }

    func glassKey(radius: CGFloat = 12, isActive: Bool = false, isPressed: Bool = false) -> some View {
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
