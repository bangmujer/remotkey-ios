import SwiftUI
import UIKit

/// Touch Bar ala MacBook Pro — strip hitam di atas keyboard.
/// Menampilkan yang sedang diputar di Mac (judul + artis, dari server:
/// Music app, Spotify, YouTube / YouTube Music di browser, mpv,
/// QuickTime), kontrol media (sebelum / putar-jeda / berikut),
/// kecerahan layar, dan panel lirik/subtitle. Lirik hanya dari Music
/// app; subtitle film hanya dari mpv (butuh --input-ipc-server).
/// Tombol "Lirik" membuka panel yang sama untuk keduanya.
struct TouchBarView: View {
    var nowPlaying: NowPlaying?
    var isConnected: Bool
    var onMessage: (RemoteMessage) -> Void

    @State private var showLyrics = false

    private var isPlaying: Bool { nowPlaying?.state == "playing" }
    private var trackTitle: String { nowPlaying?.title.isEmpty == false ? nowPlaying!.title : "Tidak ada lagu" }
    private var trackArtist: String { nowPlaying?.artist.isEmpty == false ? nowPlaying!.artist : "Putar lagu di Mac" }

    var body: some View {
        VStack(spacing: 8) {
            // MARK: Touch Bar strip
            HStack(spacing: 10) {
                Image(systemName: "music.note")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
                VStack(alignment: .leading, spacing: 1) {
                    Text(trackTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(trackArtist)
                        .font(.system(size: 10, weight: .regular))
                        .foregroundColor(.white.opacity(0.6))
                        .lineLimit(1)
                }
                Spacer()
                TouchBarButton(systemName: "backward.fill") { mediaKey(code: 98) }   // F7 prev
                TouchBarButton(systemName: isPlaying ? "pause.fill" : "play.fill") { mediaKey(code: 100) } // F8 play/pause
                TouchBarButton(systemName: "forward.fill") { mediaKey(code: 101) }    // F9 next
                Divider()
                    .frame(height: 20)
                    .background(Color.white.opacity(0.3))
                TouchBarButton(systemName: "sun.min.fill") { mediaKey(code: 122) }    // F1 brightness down
                TouchBarButton(systemName: "sun.max.fill") { mediaKey(code: 120) }    // F2 brightness up
                TouchBarButton(systemName: "text.quote", isActive: showLyrics) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.easeOut(duration: 0.15)) { showLyrics.toggle() }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            // Kaca gelap ala Touch Bar macOS 26: material di atas
            // hitam pekat, garis putih tipis.
            .background(.ultraThinMaterial)
            .background(Color.black.opacity(0.55))
            .cornerRadius(18)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(.white.opacity(0.25), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.15), radius: 10, x: 0, y: 4)
            .disabled(!isConnected)

            // MARK: Lyrics / subtitle panel
            if showLyrics {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: hasSubtitle ? "captions.bubble" : "text.quote")
                            .foregroundColor(.blue)
                        Text("\(hasSubtitle ? "Subtitle" : "Lirik") — \(trackTitle)")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                        Spacer()
                        if let source = nowPlaying?.source, !source.isEmpty {
                            Text(source)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    if hasSubtitle {
                        // Film subtitle: one live line, updates as the
                        // film plays (server pushes every 4s).
                        Text(subtitleText)
                            .font(.title3)
                            .fontWeight(.semibold)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 12)
                    } else {
                        ScrollView {
                            Text(lyricsText)
                                .font(.body)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 4)
                        }
                        .frame(maxHeight: 220)
                    }
                }
                .padding()
                .glassCard(radius: 18)
            }
        }
    }

    private var hasSubtitle: Bool {
        guard let sub = nowPlaying?.subtitle else { return false }
        return !sub.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var subtitleText: String { nowPlaying?.subtitle ?? "" }

    private var lyricsText: String {
        guard let lyrics = nowPlaying?.lyrics, !lyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            switch nowPlaying?.source {
            case "Spotify":
                return "Spotify tidak menyediakan lirik lewat Mac.\nPutar lagu yang sama di app Music untuk melihat liriknya di sini."
            case "YouTube", "YouTube Music":
                return "YouTube tidak menyediakan lirik lewat browser.\nPutar lagu yang sama di app Music untuk melihat liriknya di sini."
            case "mpv", "QuickTime":
                return "Ini video, bukan lagu — tidak ada lirik.\nKalau filmnya punya subtitle, baris subtitle-nya tampil di panel ini."
            default:
                return "Lirik tidak tersedia untuk lagu ini.\n(Lirik dibaca dari app Music di Mac — pastikan lagu punya lirik tersimpan.)"
            }
        }
        return lyrics
    }

    private func mediaKey(code: Int) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onMessage(.key(code: code, down: true, mods: []))
        onMessage(.key(code: code, down: false, mods: []))
    }
}

private struct TouchBarButton: View {
    let systemName: String
    var isActive: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(isActive ? .blue : .white)
                .frame(width: 30, height: 30)
                .background(isActive ? Color.blue.opacity(0.25) : Color.white.opacity(0.12))
                .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }
}
