import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

/// The settings of Orbynx on this Mac: its look, what the phones may see and
/// download, where downloads go, and what macOS allows.
struct SettingsView: View {
    @Bindable var sharing: SharedFolders
    /// macOS does not let the app look for devices.
    var isNetworkBlocked = false
    var onExploreThemes: () -> Void

    @State private var appeared = false
    @State private var isChoosing = false
    @State private var error: String?
    @State private var banners: BannerAccess = .unknown
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Settings")
                        .font(Theme.display(26))
                        .foregroundStyle(Theme.ink)
                    Text("What Orbynx looks like, shares and may do on this Mac.")
                        .font(Theme.body)
                        .foregroundStyle(Theme.secondaryInk)
                }
                .entrance(appeared, delay: 0)
                sharingSection.entrance(appeared, delay: 0.04)
                filesSection.entrance(appeared, delay: 0.08)
                appearanceSection.entrance(appeared, delay: 0.12)
                permissionsSection.entrance(appeared, delay: 0.16)
                aboutSection.entrance(appeared, delay: 0.2)
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
            .animation(.smooth(duration: 0.3), value: sharing.folders)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear { appeared = true }
        // The user may have changed it in the System Settings.
        .task(id: appearsActive) { banners = await .current() }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder], allowsMultipleSelection: true) { result in
            do {
                for folder in try result.get() { try sharing.add(folder) }
            } catch {
                self.error = error.localizedDescription
            }
        }
        .fileDialogConfirmationLabel("Share")
        .alert("The folder couldn't be shared", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    // MARK: - Sections

    private var sharingSection: some View {
        SettingsSection(
            title: "Shared with your phones",
            footer: "Only phones that are linked with this Mac can see this. They can look at shared folders and download files, but never change anything. Hidden files are never shown."
        ) {
            SettingsRow(symbol: "gauge.with.dots.needle.50percent", title: "Status of this Mac", detail: "Battery, storage, memory and processor") {
                Toggle("Share the status of this Mac", isOn: $sharing.sharesStatus)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .tint(Theme.primary)
            }
            ForEach(sharing.folders) { folder in
                SettingsRow(symbol: "folder.fill", title: folder.name, detail: DownloadLocation.displayPath(of: folder.url)) {
                    Button("Stop Sharing") { sharing.remove(folder.id) }
                        .buttonStyle(SecondaryButtonStyle(height: 28))
                        .accessibilityLabel("Stop sharing \(folder.name)")
                }
            }
            SettingsRow(
                symbol: "folder.badge.plus", title: sharing.folders.isEmpty ? "No folders are shared" : "Another folder",
                detail: sharing.folders.isEmpty ? "Pick the folders that your phones can open, such as Documents." : "Everything in it can be opened, too."
            ) {
                Button("Share a Folder…") { isChoosing = true }
                    .buttonStyle(SecondaryButtonStyle(height: 30))
            }
        }
    }

    private var filesSection: some View {
        SettingsSection(title: "Downloads") {
            SettingsRow(symbol: "arrow.down.to.line", title: "Download folder", detail: "For what you download, and what your phones send") {
                DownloadLocationMenu(location: .shared)
            }
        }
    }

    private var appearanceSection: some View {
        SettingsSection(title: "Appearance") {
            SettingsRow(symbol: "paintpalette", title: "Theme", detail: "\(Theme.palette.name): \(Theme.palette.summary)") {
                HStack(spacing: 12) {
                    HStack(spacing: -5) {
                        ForEach([Theme.palette.primary, Theme.palette.highlight, Theme.palette.wash], id: \.self) { color in
                            Circle().fill(color).frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 1.5))
                        }
                    }
                    .accessibilityHidden(true)
                    Button("Change…", action: onExploreThemes)
                        .buttonStyle(SecondaryButtonStyle(height: 30))
                }
            }
        }
    }

    private var permissionsSection: some View {
        SettingsSection(title: "Permissions", footer: "macOS asks for the network and notifications once. After that, you can change everything here in the System Settings.") {
            SettingsRow(
                symbol: isNetworkBlocked ? "wifi.exclamationmark" : "wifi", color: isNetworkBlocked ? Theme.warning : Theme.primary,
                title: "Local network", detail: isNetworkBlocked ? "Off. Orbynx can't find your phones without it." : "Finds and reaches your phones, without the internet"
            ) {
                SystemSettingsButton(pane: "com.apple.preference.security?Privacy_LocalNetwork", isNeeded: isNetworkBlocked)
            }
            SettingsRow(symbol: banners.symbol, color: banners == .denied ? Theme.warning : Theme.primary, title: "Notifications", detail: banners.detail) {
                SystemSettingsButton(
                    pane: "com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")", isNeeded: banners == .denied
                )
            }
            // No app can turn this on, or see whether it is.
            SettingsRow(symbol: "square.and.arrow.up", title: "Share menu", detail: "To send files from other apps, turn on Orbynx there under Sharing") {
                SystemSettingsButton(pane: "com.apple.LoginItems-Settings.extension?ExtensionItems", isNeeded: false)
            }
        }
    }

    private var aboutSection: some View {
        SettingsSection(
            title: "About",
            footer: "Everything goes directly between your devices, encrypted, and never through a server. Orbynx stays connected in the menu bar until you quit it."
        ) {
            SettingsRow(symbol: "laptopcomputer", title: Host.current().localizedName ?? "This Mac", detail: "What your phones call this Mac. The name comes from the System Settings.") {}
            HStack(spacing: 14) {
                OrbitMark(size: 36, animated: false)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Orbynx")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Theme.ink)
                    Text("Version \(Self.version)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondaryInk)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
        }
    }

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
}

/// Opens a page of the System Settings.
private struct SystemSettingsButton: View {
    let pane: String
    /// Something is wrong there.
    let isNeeded: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        let button = Button(isNeeded ? "Turn On…" : "Open…") {
            if let url = URL(string: "x-apple.systempreferences:\(pane)") { openURL(url) }
        }
        if isNeeded { button.buttonStyle(PrimaryButtonStyle()) } else { button.buttonStyle(SecondaryButtonStyle(height: 30)) }
    }
}

/// Whether macOS shows banners of Orbynx.
private enum BannerAccess {
    case unknown, notAsked, allowed, denied

    static func current() async -> BannerAccess {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .allowed
        }
    }

    var symbol: String { self == .denied ? "bell.slash" : "bell" }

    var detail: String {
        switch self {
        case .unknown, .allowed: "Shows what arrives on your phones as banners"
        case .notAsked: "macOS asks when a phone first shares its notifications"
        case .denied: "Off. What arrives on your phones is only shown in Orbynx."
        }
    }
}

#Preview {
    SettingsView(sharing: SharedFolders(defaults: UserDefaults(suiteName: "preview")!), onExploreThemes: {})
        .frame(width: 900, height: 900)
        .background(Backdrop())
}
