import SwiftUI

/// Shows `content` once the phone has answered. Until then, or if it can't, it
/// says why there is nothing. For the albums and for the photos in one.
struct PhotoStatusView<Content: View>: View {
    let status: PhotoLibrary.Status
    let deviceName: String
    var onTryAgain: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            switch status {
            case .loading:
                ProgressView().controlSize(.large).transition(.opacity)
            case .loaded:
                content.transition(.opacity)
            case .waiting, .failed(.offline):
                PageMessage(
                    symbol: "wifi.slash", title: "\(deviceName) isn't connected",
                    detail: "The photos appear once the phone connects. This Mac doesn't save them unless you download them."
                )
                .transition(.opacity)
            case .failed(let error):
                PageMessage(
                    symbol: error == .noAccess ? "lock" : "exclamationmark.triangle", title: title(of: error), detail: detail(of: error),
                    onTryAgain: onTryAgain
                )
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.22), value: status)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func title(of error: FileListError) -> String {
        switch error {
        case .noAccess: "\(deviceName) doesn't share its photos yet"
        case .notFound, .unreadable: "The phone can't read its photos"
        case .offline, .disconnected: "The connection was lost"
        case .timedOut: "No answer from \(deviceName)"
        }
    }

    private func detail(of error: FileListError) -> String {
        switch error {
        case .notFound, .unreadable: "Its list of photos may be busy after a restart. Try again in a moment."
        default: error.localizedDescription
        }
    }
}
