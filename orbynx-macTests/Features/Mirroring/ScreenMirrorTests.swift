import Foundation
import OrbynxProtocol
import SwiftUI
import Testing
@testable import orbynx_mac

/// The test plays the phone.
@Suite("ScreenMirror", .timeLimit(.minutes(1)))
struct ScreenMirrorTests {
    private final class Phone {
        private(set) var receivers: [any ScreenReceiver] = []
        private(set) var stops = 0
        private var answers: [CheckedContinuation<MirrorEnd, Never>] = []

        func show(on receiver: any ScreenReceiver) async -> MirrorEnd {
            receivers.append(receiver)
            return await withTaskCancellationHandler {
                await withCheckedContinuation { answers.append($0) }
            } onCancel: { Task { @MainActor in self.stops += 1 } }
        }

        func end(_ index: Int, _ end: MirrorEnd) { answers[index].resume(returning: end) }
    }

    private let phone = Phone()

    private static func show(_ gray: UInt8 = 90, on receiver: any ScreenReceiver) throws {
        let video = try TestVideo.encode(width: 128, height: 256, grays: [gray])
        try receiver.start(TestVideo.video(video.parameters, width: 128, height: 256))
        #expect(try receiver.show(video.frames[0]))
    }

    @Test func waitsForThePhoneThenShowsItsScreen() async throws {
        let mirror = ScreenMirror(source: phone.show)
        #expect(mirror.state == .idle && mirror.shape == .typical)
        mirror.start()
        mirror.start()
        #expect(mirror.state == .waiting)
        try await eventually("asked once") { phone.receivers.count == 1 }
        try Self.show(on: phone.receivers[0])
        try await eventually("live") { mirror.isLive }
        #expect(mirror.shape.size == CGSize(width: 128, height: 256))

        phone.end(0, .stopped)
        try await eventually("over") { mirror.state == .ended(.stopped) }
        #expect(mirror.shape.size.width == 128, "the drawn phone stays as it is")
    }

    @Test func whatComesAfterAStopIsIgnored() async throws {
        let mirror = ScreenMirror(source: phone.show)
        mirror.stop()
        #expect(mirror.state == .idle)
        mirror.start()
        try await eventually("asked") { phone.receivers.count == 1 }
        mirror.stop()
        #expect(mirror.state == .idle)
        try await eventually("the phone is told") { phone.stops == 1 }

        mirror.start()
        try await eventually("asked again") { phone.receivers.count == 2 }
        try Self.show(on: phone.receivers[0])
        phone.end(0, .failed)
        try await Task.sleep(for: .milliseconds(50))
        #expect(mirror.state == .waiting, "neither the picture nor the end of the first one counts")
        phone.end(1, .declined)
        try await eventually("declined") { mirror.state == .ended(.declined) }
        mirror.start()
        #expect(mirror.state == .waiting, "try again")
    }

    @Test func eachDeviceHasItsOwn() async throws {
        let mirrors = ScreenMirrors { [phone] in await phone.show(on: $1) }
        let (a, b) = (mirrors.mirror(of: "a"), mirrors.mirror(of: "b"))
        #expect(a === mirrors.mirror(of: "a") && a !== b)
        a.start()
        b.start()
        mirrors.keep(only: ["b"])
        #expect(a.state == .idle && b.state == .waiting && mirrors.mirror(of: "a") !== a)
        mirrors.stopAll()
        #expect(b.state == .idle)
    }

    // MARK: - The drawn phone

    @Test(arguments: [CGSize(width: 1080, height: 2340), CGSize(width: 2340, height: 1080), CGSize(width: 1600, height: 1600), CGSize(width: 16, height: 8192)])
    func thePhoneFitsAndKeepsItsShape(pixels: CGSize) {
        for space in [CGSize(width: 500, height: 480), CGSize(width: 900, height: 700), .zero, CGSize(width: -50, height: 100)] {
            let metrics = PhoneMetrics(shape: ScreenShape(size: pixels, cornerRadius: 0, cutouts: []), fitting: space)
            #expect(metrics.screen.width > 0 && metrics.screen.height > 0 && metrics.cornerRadius > 0)
            #expect(abs(metrics.screen.width / metrics.screen.height - pixels.width / pixels.height) < 0.001)
            guard space.width > 0 else { continue }
            #expect(metrics.bodySize.width <= space.width + 0.01 && metrics.bodySize.height <= space.height + 0.01)
        }
    }

    @Test func theButtonsFollowTheCamera() {
        func side(_ width: CGFloat, _ height: CGFloat, camera: CGRect?) -> CGRectEdge {
            ScreenShape(size: .init(width: width, height: height), cornerRadius: 0, cutouts: camera.map { [$0] } ?? []).buttonSide
        }
        #expect(side(1080, 2340, camera: CGRect(x: 505, y: 40, width: 70, height: 70)) == .maxXEdge)
        #expect(side(2340, 1080, camera: CGRect(x: 40, y: 505, width: 70, height: 70)) == .minYEdge, "its top is on the left")
        #expect(side(2340, 1080, camera: CGRect(x: 2230, y: 505, width: 70, height: 70)) == .maxYEdge)
        #expect(side(2340, 1080, camera: nil) == .minYEdge)
    }

    @Test func everyEndButTheUsersOwnHasWords() {
        #expect(MirrorNotice(.cancelled, phone: "Pixel") == nil)
        for end: MirrorEnd in [.declined, .noAnswer, .cannotAsk, .busy, .stopped, .failed, .unreadable, .offline, .disconnected] {
            #expect(MirrorNotice(end, phone: "Pixel")?.title.isEmpty == false)
        }
    }
}
