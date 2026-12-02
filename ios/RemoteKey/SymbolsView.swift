import SwiftUI
import UIKit

/// Tab Simbol: tanda baca & simbol yang tidak muat di keyboard fisik,
/// plus browser emoji lengkap (v1.5.4). Simbol diketik langsung sebagai
/// teks Unicode lewat jalur yang sama dengan Tempel (transport.sendText),
/// jadi tidak tergantung layout keyboard Mac. Emoji butuh server terbaru
/// (type_text dihitung dalam unit UTF-16 — lihat server/).
struct SymbolsView: View {
    var isConnected: Bool
    var onText: (String) -> Void

    private let groups: [(title: String, symbols: [String])] = [
        ("Tanda Baca", ["(", ")", "[", "]", "{", "}", "<", ">", "/", "\\", "|", "-", "_", "=", "+", ":", ";", ",", ".", "?", "!", "'", "\"", "`", "~", "@", "#", "$", "%", "^", "&", "*"]),
        ("Mata Uang", ["€", "£", "¥", "₽", "₩", "¢"]),
        ("Kutipan", ["“", "”", "‘", "’", "«", "»", "„"]),
        ("Lainnya", ["•", "–", "—", "…", "¡", "¿", "≠", "≈", "‰", "§"]),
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
                                    .font(.system(size: 20))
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
            EmojiBrowserView(isConnected: isConnected, onText: onText)
            Text("Ketuk simbol untuk mengetikkannya di Mac. Tips: Shift + angka di tab Keyboard juga memberi ! @ # $ % ^ & * ( ) kalau layout Mac-nya US.")
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.top, 4)
        }
    }
}

// MARK: - Browser emoji lengkap

private struct EmojiGroupData: Identifiable {
    var id: String { name }
    let name: String
    let icon: String
    var subgroups: [(name: String, emojis: [String])]
}

private struct EmojiBrowserView: View {
    var isConnected: Bool
    var onText: (String) -> Void

    @State private var selectedGroup = 0
    @AppStorage("recentEmoji") private var recentEmojiString = ""

    private static let groups: [EmojiGroupData] = {
        var result: [EmojiGroupData] = []
        for line in EmojiData.raw.split(separator: "\n") {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false)
            guard parts.count == 4 else { continue }
            let name = String(parts[0]), icon = String(parts[1])
            let subgroup = (name: String(parts[2]),
                            emojis: Array(String(parts[3])).map(String.init))
            if let idx = result.firstIndex(where: { $0.name == name }) {
                result[idx].subgroups.append(subgroup)
            } else {
                result.append(EmojiGroupData(name: name, icon: icon, subgroups: [subgroup]))
            }
        }
        return result
    }()

    private var recents: [String] {
        Array(recentEmojiString).map(String.init)
    }

    private let columns = [
        GridItem(.adaptive(minimum: 44), spacing: 6)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Emoji · \(EmojiData.totalCount) lengkap")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.secondary)
                .textCase(.uppercase)

            // Barusan dipakai
            if !recents.isEmpty {
                Text("Baru Dipakai")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(recents, id: \.self) { emoji in
                        emojiButton(emoji)
                    }
                }
            }

            // Slider kategori — geser ke kiri/kanan untuk ganti kategori.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(Self.groups.enumerated()), id: \.element.id) { index, group in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            selectedGroup = index
                        } label: {
                            HStack(spacing: 6) {
                                Text(group.icon).font(.system(size: 18))
                                Text(group.name).font(.system(size: 14, weight: .medium))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                selectedGroup == index
                                    ? AnyShapeStyle(LiquidGlass.accent)
                                    : AnyShapeStyle(Color.primary.opacity(0.08)),
                                in: Capsule()
                            )
                            .foregroundColor(selectedGroup == index ? .white : .primary)
                        }
                    }
                }
            }

            // Grid kategori terpilih, dibagi per subgrup.
            let group = Self.groups[selectedGroup]
            ForEach(group.subgroups, id: \.name) { subgroup in
                Text(subgroup.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(.top, 4)
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(subgroup.emojis, id: \.self) { emoji in
                        emojiButton(emoji)
                    }
                }
            }
        }
    }

    private func emojiButton(_ emoji: String) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            addRecent(emoji)
            onText(emoji)
        } label: {
            Text(emoji)
                .font(.system(size: 28))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
        }
        .disabled(!isConnected)
    }

    private func addRecent(_ emoji: String) {
        var list = recents
        list.removeAll { $0 == emoji }
        list.insert(emoji, at: 0)
        recentEmojiString = Array(list.prefix(24)).joined()
    }
}
