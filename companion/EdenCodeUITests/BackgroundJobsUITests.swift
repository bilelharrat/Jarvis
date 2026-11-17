import UIKit
import XCTest

/// The session's background jobs above the input bar, as the Mac window has them: one or two
/// on the line, more folded into "↳ N running in the background ›" that opens a list with a
/// Stop on each (demo: "Fix share-sheet crash" runs four, "VoiceOver labels" two). At the
/// largest text sizes one on the line, two or more folded (build 15).
final class BackgroundJobsUITests: EdenUITestCase {
    func testMoreThanTwoFoldIntoOneLineThatOpensWithAStopEach() throws {
        launch("session:5")
        let line = app.buttons["4 running in the background"]
        XCTAssertTrue(line.waitForExistence(timeout: 15), "no folded line above the input bar")
        XCTAssertFalse(app.buttons["Stop: tail -f server.log"].exists, "folded, the jobs don't show")
        XCTAssertTrue(app.textFields["Message Eden Code"].exists)
        XCTAssertLessThan(line.frame.maxY, app.textFields["Message Eden Code"].frame.minY, "the line sits above the input bar")
        shot("jobs-1-folded")

        let lineAt = line.frame
        line.tap()
        let newest = app.buttons["Stop: tail -f server.log"]
        XCTAssertTrue(newest.waitForExistence(timeout: 5), "opened, each job has its Stop")
        pause(0.5)
        shot("jobs-2-open")
        // (VoiceOver's frame of the line is the line, not the whole box: a finger on a job
        // found the line's button instead of the job.)
        XCTAssertEqual(line.frame.height, lineAt.height, accuracy: 2, "the line's frame took in the list")
        // A tap on a job's name doesn't fold the list.
        app.staticTexts["Review the share flow"].tap()
        pause(0.6)
        XCTAssertTrue(newest.exists)
        let oldest = app.buttons["Stop: npm test -- --watch"]
        XCTAssertTrue(oldest.exists)
        XCTAssertLessThan(newest.frame.minY, oldest.frame.minY, "newest first")
        XCTAssertEqual(line.frame.minY, lineAt.minY, accuracy: 2, "the line stays under the finger")
        XCTAssertLessThan(oldest.frame.maxY, line.frame.minY + 1, "the list opens above the line")

        newest.tap()
        XCTAssertTrue(app.buttons["3 running in the background"].waitForExistence(timeout: 8), "the stopped job left the line")
        XCTAssertFalse(app.buttons["Stop: tail -f server.log"].exists)
        shot("jobs-3-one-stopped")

        // Folded again, and kept so for this session.
        app.buttons["3 running in the background"].tap()
        pause(0.6)
        XCTAssertFalse(app.buttons["Stop: npm test -- --watch"].exists)
    }

    func testOneOrTwoSitOnTheLineEachWithItsStop() throws {
        launch("session:7")
        let first = app.buttons["Stop: VoiceOver audit"]
        XCTAssertTrue(first.waitForExistence(timeout: 15), "two jobs sit on the line")
        let second = app.buttons["Stop: xcodebuild test"]
        XCTAssertTrue(second.exists)
        XCTAssertEqual(first.frame.midY, second.frame.midY, accuracy: 2, "side by side, one line")
        XCTAssertFalse(app.buttons["2 running in the background"].exists, "two don't fold")
        shot("jobs-4-two-on-the-line")
    }

    // MARK: - The largest text size (build 15)

    private let biggest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    /// At the largest text size (AX3, the app's cap) nothing on the line is cut and every Stop
    /// can be reached: side by side, build 14 cut "xcodebuild test" to "xco…" and Stop to "St…".
    /// Now two or more fold into the count, whose list gives each job the line's width, its
    /// name wrapping and its Stop whole; one job sits on the line alone. Each Stop is shown
    /// whole inside the list's box and stops its job. On an SE too.
    /// (Not isHittable: the list's scroll bar, an element 30 pt wide down its right edge,
    /// overlaps every row's Stop, so XCTest calls them not hittable at every text size, build
    /// 14's too, while a tap on them works.)
    func testAtTheLargestTextSizeNothingIsCutAndEveryStopCanBeReached() throws {
        launch("session:7", biggest)
        let line = app.buttons["2 running in the background"]
        XCTAssertTrue(line.waitForExistence(timeout: 15), "the two jobs didn't fold into one line")
        let field = app.textFields["Message Eden Code"]
        XCTAssertTrue(field.exists)
        XCTAssertGreaterThanOrEqual(line.frame.height, 44)
        XCTAssertTrue(app.frame.contains(line.frame), "the line runs off the screen")
        XCTAssertLessThan(line.frame.maxY, field.frame.minY + 1, "the line sits above the input bar")
        XCTAssertTrue(whole(app.staticTexts["2 running in the background"], "2 running in the background", size: 13, weight: .semibold))
        pause(1)
        shot("jobs-ax3-1-folded")
        XCTAssertEqual(try clipped(from: line.frame.minY - 1, to: line.frame.maxY + 1), [])

        line.tap()
        let jobs = [("xcodebuild test", app.buttons["Stop: xcodebuild test"]), ("VoiceOver audit", app.buttons["Stop: VoiceOver audit"])]
        XCTAssertTrue(jobs[0].1.waitForExistence(timeout: 5), "opened, each job has its Stop")
        pause(0.8)
        shot("jobs-ax3-2-open")
        for (name, stop) in jobs {
            XCTAssertTrue(reach(stop, under: line), "\(stop.label) can't be brought into the list's box")
            XCTAssertGreaterThanOrEqual(stop.frame.height, 44)
            XCTAssertGreaterThanOrEqual(stop.frame.width, (width("Stop", size: 12, weight: .semibold) + 22) * 0.95, "Stop was cut")
            let words = app.staticTexts[name]
            XCTAssertTrue(whole(words, name, size: 13, weight: .medium), "“\(name)” was cut: \(words.frame)")
            XCTAssertEqual(try clipped(from: stop.frame.minY - 10, to: stop.frame.maxY + 10), [])
        }
        XCTAssertTrue(field.isHittable, "the open list pushed the input bar off the screen")

        // The one now in the box stops: the other sits on the line alone, its name ("xco…" in
        // build 14) and its Stop whole, and its Stop works too.
        jobs[1].1.tap()
        let left = app.buttons["Stop: xcodebuild test"]
        wait("one job on the line") { !self.app.buttons["2 running in the background"].exists && left.exists }
        pause(0.8)
        shot("jobs-ax3-3-one-on-the-line")
        XCTAssertTrue(app.frame.contains(left.frame), "Stop runs off the screen")
        XCTAssertGreaterThanOrEqual(left.frame.height, 44)
        XCTAssertGreaterThanOrEqual(left.frame.width, (width("Stop", size: 12, weight: .semibold) + 22) * 0.95, "Stop was cut")
        XCTAssertTrue(whole(app.staticTexts["xcodebuild test"], "xcodebuild test", size: 13, weight: .medium), "the job's name was cut")
        XCTAssertLessThan(left.frame.maxY, field.frame.minY + 1, "the line sits above the input bar")
        XCTAssertEqual(try clipped(from: left.frame.minY - 10, to: left.frame.maxY + 10), [])
        left.tap()
        wait("the last job to stop") { !left.exists }
    }

    /// Four jobs at the largest text size: the list scrolls in its box (at most a quarter of
    /// the screen), and the oldest job's Stop can be brought into it and stops its job.
    func testAtTheLargestTextSizeTheOldestJobCanBeStopped() throws {
        launch("session:5", biggest)
        let line = app.buttons["4 running in the background"]
        XCTAssertTrue(line.waitForExistence(timeout: 15), "no folded line above the input bar")
        line.tap()
        let oldest = app.buttons["Stop: npm test -- --watch"]
        // (At AX5 a row is taller than at AX3: the list makes the fourth as it scrolls to it.)
        XCTAssertTrue(app.buttons["Stop: tail -f server.log"].waitForExistence(timeout: 5), "the list didn't open")
        for _ in 0..<6 where !oldest.exists {
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: line.frame.midX, dy: line.frame.minY - 24))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -70)))
            pause(0.6)
        }
        XCTAssertTrue(oldest.waitForExistence(timeout: 5), "the oldest job isn't in the list")
        XCTAssertTrue(reach(oldest, under: line), "the oldest job's Stop can't be brought into the list's box")
        XCTAssertGreaterThanOrEqual(oldest.frame.width, (width("Stop", size: 12, weight: .semibold) + 22) * 0.95, "Stop was cut")
        XCTAssertTrue(whole(app.staticTexts["npm test -- --watch"], "npm test -- --watch", size: 13, weight: .medium), "the name was cut")
        XCTAssertTrue(app.textFields["Message Eden Code"].isHittable, "the open list pushed the input bar off the screen")
        pause(0.5)
        shot("jobs-ax5-4-four-scrolled")
        oldest.tap()
        let three = app.buttons["3 running in the background"]
        XCTAssertTrue(three.waitForExistence(timeout: 8), "the stopped job left the line")
        // It folds again.
        three.tap()
        wait("the list to fold") { !self.app.buttons["Stop: tail -f server.log"].exists }
    }

    /// Scrolls the open list (just above the line) until the job's Stop is wholly inside its
    /// box; whether it got there.
    private func reach(_ stop: XCUIElement, under line: XCUIElement) -> Bool {
        let list = app.scrollViews.containing(NSPredicate(format: "label == %@", stop.label)).firstMatch
        guard list.exists else { return false }
        func inside() -> Bool { list.frame.insetBy(dx: -1, dy: -1).contains(stop.frame) && app.frame.contains(stop.frame) }
        for _ in 0..<8 where !inside() {
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: line.frame.midX, dy: line.frame.minY - 24))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: stop.frame.midY > line.frame.minY - 24 ? -70 : 70)))
            pause(0.6)
        }
        return inside()
    }

    /// The width of the words on one line, in the app's font at AX5 (the largest size, which
    /// the app no longer stops at AX3).
    private func width(_ words: String, size: CGFloat, weight: UIFont.Weight) -> CGFloat {
        (words as NSString).size(withAttributes: [.font: font(size, weight)]).width
    }

    private func font(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let largest = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        return UIFont.systemFont(ofSize: UIFontMetrics.default.scaledValue(for: size, compatibleWith: largest), weight: weight)
    }

    /// The words all show: on one line as wide as they are, or wrapped on more (never one line
    /// that ends in "…").
    private func whole(_ element: XCUIElement, _ words: String, size: CGFloat, weight: UIFont.Weight) -> Bool {
        guard element.exists else { return false }
        let lines = (element.frame.height / font(size, weight).lineHeight).rounded()
        return lines >= 2 || element.frame.width >= width(words, size: size, weight: weight) * 0.95
    }

    /// Apple's audit of words cut short, between two heights on the screen.
    private func clipped(from top: CGFloat, to bottom: CGFloat) throws -> [String] {
        var found: [String] = []
        try app.performAccessibilityAudit(for: .textClipped) { issue in
            guard let element = issue.element else { return true }
            if element.frame.maxY > top && element.frame.minY < bottom {
                found.append("\(issue.compactDescription): \(element.label) \(element.frame)")
            }
            return true
        }
        return found
    }
}
