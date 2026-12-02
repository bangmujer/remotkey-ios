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
                            .shadow(color: .blue.opacity(0.35), radius: 12, x: 0, y: 5)
                        Text("RemoteKey")
                            .font(.system(size: 26, weight: .bold))
                        Text(versionText)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 8)

                    // MARK: Tentang aplikasi
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tentang")
                            .font(.headline)
                        Text("RemoteKey mengubah iPhone menjadi mouse dan keyboard nirkabel untuk Mac — lewat WiFi atau kabel USB. Dilengkapi trackpad dengan kursor, keyboard lengkap dengan haptic dan popup tombol ala keyboard iOS, Touch Bar dengan lagu yang sedang diputar dan lirik, serta menu Shortcut cepat untuk semua pintasan macOS.")
                            .font(.body)
                            .foregroundColor(.secondary)
                    }

                    // MARK: Fitur singkat
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Fitur")
                            .font(.headline)
                        ForEach([
                            "Trackpad + keyboard full F1–F12",
                            "Touch Bar: Now Playing, media, lirik & subtitle",
                            "Shortcut cepat: edit, sistem, navigasi",
                            "Auto-discovery server & plug-and-play USB",
                        ], id: \.self) { item in
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.blue)
                                Text(item)
                                    .font(.subheadline)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // MARK: GitHub + repo
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Kode Sumber")
                            .font(.headline)
                        Link(destination: URL(string: "https://github.com/bangmujer/remotkey-ios")!) {
                            HStack(spacing: 10) {
                                Image(systemName: "link")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.white)
                                    .frame(width: 36, height: 36)
                                    .background(Color.black)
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
                    Button("Tutup") { dismiss() }
                }
            }
        }
    }
}
