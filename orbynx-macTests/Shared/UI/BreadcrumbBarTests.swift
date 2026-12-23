import CoreGraphics
import Testing
@testable import orbynx_mac

@Suite("BreadcrumbBar")
struct BreadcrumbBarTests {
    private let steps: [CGFloat] = [100, 50, 50, 50, 80]

    @Test func showsEveryStepIfThereIsRoom() {
        let all = 330 + 4 * BreadcrumbBar.jointWidth
        #expect(BreadcrumbBar.hiddenCount(steps: steps, available: all) == 0)
        #expect(BreadcrumbBar.hiddenCount(steps: steps, available: all - 1) > 0)
    }

    @Test func hidesOnlyAsManyAsNeeded() {
        let withoutTwo = 230 + BreadcrumbBar.menuWidth + 3 * BreadcrumbBar.jointWidth
        #expect(BreadcrumbBar.hiddenCount(steps: steps, available: withoutTwo) == 2)
        #expect(BreadcrumbBar.hiddenCount(steps: steps, available: withoutTwo - 1) == 3)
    }

    @Test func keepsTheFirstAndTheLast() {
        #expect(BreadcrumbBar.hiddenCount(steps: steps, available: 0) == 3)
        #expect(BreadcrumbBar.hiddenCount(steps: [100, 80], available: 0) == 0)
        #expect(BreadcrumbBar.hiddenCount(steps: [100], available: 0) == 0)
    }
}
