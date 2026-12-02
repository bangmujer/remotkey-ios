import SwiftUI
import UIKit

/// Tab Simbol (v1.5.3): semua tanda baca & simbol yang tidak muat
/// di keyboard fisik — kurung, kutip, mata uang, matematika, sampai
/// emoji. Diketik langsung sebagai teks Unicode lewat jalur yang
/// sama dengan Tempel (transport.sendText), jadi tidak tergantung
/// layout keyboard Mac. Catatan: emoji butuh server terbaru
/// (type_text dihitung dalam unit UTF-16 — lihat server/).
struct SymbolsView: View {
    var isConnected: Bool
    var onText: (String) -> Void

    private let groups: [(title: String, symbols: [String])] = [
        ("Tanda Baca", ["(", ")", "[", "]", "{", "}", "<", ">", "/", "\\", "|", "-", "_", "=", "+", ":", ";", ",", ".", "?", "!", "'", "\"", "`", "~", "@", "#", "$", "%", "^", "&", "*"]),
        ("Mata Uang", ["€", "£", "¥", "₽", "₩", "¢"]),
        ("Kutipan", ["“", "”", "‘", "’", "«", "»", "„"]),
        ("Lainnya", ["•", "–", "—", "…", "¡", "¿", "≠", "≈", "‰", "§"]),
        ("Emoji", ["😀", "😂", "😍", "🤣", "❤️", "👍", "🔥", "🎉", "👏", "🙏", "😢", "😮", "😡", "🤔", "👀", "✨", "💯", "🙌", "😭", "🥰"]),
    ]

    private let columns = [
        GridItem(.adaptive(minimum: 46), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(groups, id: \.title) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.secondary)
                        .textCase(.uppercase)
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(group.symbols, id: \.self) { symbol in
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                onText(symbol)
                            } label: {
                                Text(symbol)
                                    .font(.system(size: group.title == "Emoji" ? 24 : 20))
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .stroke(Color.white.opacity(0.4), lineWidth: 1)
                                    )
                            }
                            .disabled(!isConnected)
                        }
                    }
                }
            }
            Text("Ketuk simbol untuk mengetikkannya di Mac. Tips: Shift + angka di tab Keyboard juga memberi ! @ # $ % ^ & * ( ) kalau layout Mac-nya US.")
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.top, 4)
        }
    }
}
