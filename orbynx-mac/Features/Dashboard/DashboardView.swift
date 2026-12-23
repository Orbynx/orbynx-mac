import SwiftUI

/// The dashboard of one linked device: the hero with everything known about
/// it, then its screen time.
struct DashboardView: View {
    let device: LinkedDevice
    /// macOS does not let the app look for devices.
    var isNetworkBlocked = false
    var onRefresh: () -> Void
    /// Stops trusting the device.
    var onRemove: () throws -> Void

    @State private var appeared = false
    @State private var isConfirmingRemoval = false
    @State private var removalError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if isNetworkBlocked { NetworkBlockedNotice() }
                if device.status == .removed {
                    NoticeView(
                        title: "\(device.name) removed this Mac",
                        message: "To connect again, link it with a new code. Otherwise you can remove it here too."
                    )
                }
                DeviceHero(device: device, onRefresh: onRefresh, onRemove: { isConfirmingRemoval = true })
                .entrance(appeared, delay: 0)
                ScreenTimeSection(device: device)
                    .padding(.top, 12)
                    .entrance(appeared, delay: 0.1)
            }
            .padding(24)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .onAppear { appeared = true }
        .alert("Remove \(device.name)?", isPresented: $isConfirmingRemoval) {
            Button("Remove", role: .destructive) {
                do { try onRemove() } catch { removalError = error.localizedDescription }
            }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("This Mac will no longer trust it. You can link it again with a new code.")
        }
        .alert("The device couldn't be removed", isPresented: .constant(removalError != nil)) {
            Button("OK") { removalError = nil }
        } message: {
            Text(removalError ?? "")
        }
    }
}
