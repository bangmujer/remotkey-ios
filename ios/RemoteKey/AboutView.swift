import SwiftUI

/// About — dibuka dari tombol (i) di header.
/// Berisi: tentang aplikasi, versi, tautan GitHub, dan credit.
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.4.0"
        let build = info?["CFBundleVersion"] as? String ?? "12"
        return "Version \(version) (Build \(build))"
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 24) {
                    // MARK: App mark + name + version
                    VStack(spacing: 10) {
                        Image(systemName: "keyboard")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 72, height: 72)
                            .background(LiquidGlass.accent)
                            .cornerRadius(18)
                        Text("RemoteKey")
                            .font(.system(size: 26, weight: .bold))
                        Text(versionText)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 8)

                    // MARK: Tentang aplikasi
                    VStack(alignment: .leading, spacing: 8) {
                        Text("About")
                            .font(.headline)
                        Text("RemoteKey turns your iPhone into a wireless mouse and keyboard for Mac — over WiFi or USB. It includes a trackpad with a visible cursor, a full keyboard with haptics and iOS-style key popups, a Touch Bar with Now Playing, lyrics and subtitles, and Quick Shortcuts for every macOS shortcut.")
                            .font(.body)
                            .foregroundColor(.secondary)
                    }

                    // MARK: Fitur singkat
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Features")
                            .font(.headline)
                        ForEach([
                            "Trackpad + full F1–F12 keyboard",
                            "Touch Bar: Now Playing, media, lyrics & subtitles",
                            "Quick Shortcuts: edit, system, navigation",
                            "Symbols & full emoji browser",
                            "Screen view & presentation remote",
                            "Auto server discovery & plug-and-play USB",
                        ], id: \.self) { item in
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(LiquidGlass.accent)
                                Text(item)
                                    .font(.subheadline)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // MARK: GitHub + repo
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Source Code")
                            .font(.headline)
                        Link(destination: URL(string: "https://github.com/bangmujer/remotkey-ios")!) {
                            HStack(spacing: 10) {
                                Image(systemName: "link")
                                    .font(.system(size: 16, weight: .semibold))
                                    // v1.9.0: tile adaptif — hitam+ikon
                                    // putih di mode terang, putih+ikon
                                    // hitam di mode gelap.
                                    .foregroundColor(Color(uiColor: .systemBackground))
                                    .frame(width: 36, height: 36)
                                    .background(Color.primary)
                                    .cornerRadius(9)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("GitHub")
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundColor(.primary)
                                    Text("github.com/bangmujer/remotkey-ios")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right.square")
                                    .foregroundColor(.secondary)
                            }
                            .padding(12)
                            .glassCard(radius: 14)
                        }
                    }

                    // MARK: Credit
                    VStack(spacing: 4) {
                        Text("© 2026 MJR")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Text("All rights reserved.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 8)
                }
                .padding()
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
