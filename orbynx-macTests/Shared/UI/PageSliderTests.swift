import AppKit
import SwiftUI
import Testing
@testable import orbynx_mac

@Suite("PageSlider", .timeLimit(.minutes(1)))
struct PageSliderTests {
    @Test func changesThePageOnlyWithItsId() async throws {
        let slider = PageSliderView<Int, Text>(frame: .init(x: 0, y: 0, width: 200, height: 100))
        slider.show(Text("One"), id: 1, isForward: true, slides: true)
        let first = try #require(slider.subviews.first)
        #expect(first.frame == slider.bounds && first.layer?.animation(forKey: "slide") == nil, "the first page is just there")

        slider.show(Text("One, changed"), id: 1, isForward: true, slides: true)
        #expect(slider.subviews == [first])

        slider.show(Text("Two"), id: 2, isForward: true, slides: true)
        #expect(slider.subviews.count == 2 && slider.subviews.first === first)
        #expect(slider.subviews.last?.layer?.animation(forKey: "slide") != nil)
        let hit = try #require(slider.hitTest(.init(x: 100, y: 50)))
        #expect(!hit.isDescendant(of: first), "a page that leaves can't be clicked")
        try await eventually("the first page is gone") { slider.subviews.count == 1 }
        #expect(slider.subviews.first !== first)
    }
}
