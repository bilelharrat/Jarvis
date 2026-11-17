import ObjectiveC
import XCTest

/// A walk through the iPhone's screens on the demo, taking pictures (EDEN_SHOTS) for a person
/// to look at, and writing down what the accessibility audit finds. These don't judge the
/// pictures; the tests beside them check what was fixed.
final class HuntTests: EdenUITestCase {
    func testWalkThroughTheScreens() throws {
        try phoneLayout()
        launch("session:5")
        XCTAssertTrue(element("Running tests").waitForExistence(timeout: 10))
        shot("hunt-01-session5")

        // The list, by ‹ (the drawer became the list, 2026-11-11; its edge swipe is
        // HomeUITests'), and the session again from its row.
        app.buttons["Sessions, 1 needs you"].tap()
        let list = app.buttons["Inbox, 2"]
        XCTAssertTrue(list.waitForExistence(timeout: 5), "‹ didn't go back to the list")
        pause(1)
        shot("hunt-02-list")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Fix share-sheet crash,")).firstMatch.tap()
        XCTAssertTrue(element("Running tests").waitForExistence(timeout: 5))
        pause(1)
        shot("hunt-03-session-again")

        // A follow-up while it works.
        let field = app.textFields["Message Eden Code"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Also add a test for the empty link")
        pause(0.5)
        shot("hunt-04-typing-while-working")
        // (The input box's Queue instead, 5 A: while it works, words typed go in after this step.)
        let keyboardTop = app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY : .greatestFiniteMagnitude
        try XCTUnwrap(app.buttons.matching(NSPredicate(format: "label == 'Queue instead'")).allElementsBoundByIndex
            .first { $0.frame.maxY <= keyboardTop + 1 }).tap()
        pause(1.5)
        shot("hunt-05-sent-while-working")

        // The changes (the first turn's files chip: "4 files +60 −6 ›", which went up with its
        // turn: back to it first), and back by a swipe from the edge.
        let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "4 files changed")).firstMatch
        for _ in 0..<5 where !(chip.exists && chip.frame.minY > app.frame.height * 0.25 && chip.frame.maxY < app.frame.height * 0.7) {
            app.swipeDown(velocity: .slow)
            pause(0.8)
        }
        chip.tap()
        XCTAssertTrue(app.staticTexts["Changes"].waitForExistence(timeout: 5))
        pause(1)
        shot("hunt-06-changes")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        pause(1.5)
        shot("hunt-07-after-swipe-back")
    }

    func testApprovalAndQueue() throws {
        try phoneLayout()
        launch("session:6")
        XCTAssertTrue(element("Run a database migration").waitForExistence(timeout: 10))
        shot("hunt-10-approval")
        app.buttons["Deny"].tap()
        pause(1.5)
        shot("hunt-11-after-not-now")
        app.terminate()

        launch("queue")
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 10))
        app.buttons["Start"].firstMatch.tap()
        pause(2)
        shot("hunt-12-queue-started")
    }

    func testReadBackALongSession() throws {
        launch("session:99")
        XCTAssertTrue(element("Reply 440").waitForExistence(timeout: 10))
        shot("hunt-20-long-open")
        for step in 1...8 {
            app.swipeDown(velocity: .fast)
            pause(1.2)
            shot("hunt-21-long-up-\(step)")
        }
    }

    func testBigText() throws {
        try phoneLayout()
        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch("session:6", big)
        XCTAssertTrue(element("Run a database migration").waitForExistence(timeout: 10))
        shot("hunt-30-big-approval")
        app.terminate()
        launch("session:5", big)
        pause(2)
        shot("hunt-31-big-session")
        app.terminate()
        launch("home", big)
        pause(2)
        shot("hunt-32-big-list")
        app.terminate()
        launch("changes:5", big)
        pause(2)
        shot("hunt-33-big-changes")
        app.terminate()
        launch("search", big + ["-EDENCODESearch", "passkey"])
        pause(2.5)
        shot("hunt-34-big-search")
        app.terminate()
        launch("usage", big)
        pause(2)
        shot("hunt-35-big-usage")
    }

    /// The screens the audit walks: each launch's screen, its extra arguments, and a tap or two
    /// from there.
    static let auditScreens: [(name: String, open: String, extra: [String], then: ((XCUIApplication) -> Void)?)] = [
        ("session:5", "session:5", [], nil), ("session:6", "session:6", [], nil), ("home", "home", [], nil),
        ("changes:5", "changes:5", [], nil),
        ("changes:5 file", "changes:5", [], { app in
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'share.js in '")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            XCTAssertTrue(app.buttons["Back to the files"].waitForExistence(timeout: 5))
        }),
        ("inbox", "inbox", [], nil), ("queue", "queue", [], nil), ("settings", "settings", [], nil),
        ("usage", "usage", [], nil), ("newtask", "newtask", [], nil), ("search", "search", [], nil),
        ("search passkey", "search", ["-EDENCODESearch", "passkey"], nil),
    ]

    /// Each element on the screen by the id Apple's audit names it with: most findings come with no
    /// element (SwiftUI's own nodes), only that id (private keys; nothing found without them).
    static func elementsByID(_ app: XCUIApplication) -> [String: (label: String, frame: CGRect)] {
        var found: [String: (label: String, frame: CGRect)] = [:]
        func walk(_ snapshot: XCUIElementSnapshot) {
            let object = snapshot as AnyObject
            if Self.has(object, "accessibilityElement"), let id = object.value(forKey: "accessibilityElement") {
                found[String(describing: id)] = (snapshot.label, snapshot.frame)
            }
            snapshot.children.forEach(walk)
        }
        if let root = try? app.snapshot() { walk(root) }
        return found
    }

    /// Whether the element with these words and this frame is covered where it sits (under the
    /// keyboard, a bar or a sheet): not hittable at its own point.
    static func covered(_ app: XCUIApplication, _ label: String, _ frame: CGRect) -> Bool {
        let same = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
        guard let element = same.first(where: { abs($0.frame.minX - frame.minX) < 0.5 && abs($0.frame.minY - frame.minY) < 0.5 }) else { return false }
        return !element.isHittable
    }

    /// Whether the object holds `key` (an accessor or its "_key" variable, as KVC reads it).
    static func has(_ object: AnyObject, _ key: String) -> Bool {
        if object.responds(to: NSSelectorFromString(key)) { return true }
        var cls: AnyClass? = object_getClass(object)
        while let c = cls {
            var count: UInt32 = 0
            if let ivars = class_copyIvarList(c, &count) {
                defer { free(ivars) }
                for i in 0..<Int(count) where [key, "_" + key].contains(String(cString: ivar_getName(ivars[i])!)) { return true }
            }
            cls = class_getSuperclass(c)
        }
        return false
    }

    static func id(of issue: XCUIAccessibilityAuditIssue) -> String {
        let object = issue as AnyObject
        return Self.has(object, "axElement") ? String(describing: object.value(forKey: "axElement") ?? "-") : "-"
    }

    static func named(_ issue: XCUIAccessibilityAuditIssue, in elements: [String: (label: String, frame: CGRect)]) -> String {
        elements[id(of: issue)].map { "'\($0.label)' \($0.frame)" } ?? "-"
    }

    /// Apple's audit on each screen, light and then dark (-EDENCODEDark): every finding, under a
    /// count for each screen. With EDEN_SHOTS, each screen's picture and element tree go beside
    /// it, and each finding's long description (the audit names no element for most contrast
    /// findings; the picture and the tree show which words they are).
    func testAccessibilityAudit() throws {
        try phoneLayout()
        var found: [String] = [], details: [String] = [], counts: [String] = [], system: [String] = [], covered: [String] = []
        let folder = ProcessInfo.processInfo.environment["EDEN_SHOTS"].flatMap { $0.isEmpty ? nil : $0 }
        // (EDEN_AUDIT_ONLY="home,dark home": just those, while fixing them.)
        let only = ProcessInfo.processInfo.environment["EDEN_AUDIT_ONLY"].map { Set($0.components(separatedBy: ",")) }
        for dark in [false, true] {
            for screen in Self.auditScreens where only?.contains((dark ? "dark " : "") + screen.name) ?? true {
                let name = (dark ? "dark " : "") + screen.name
                let file = "audit-" + name.replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: " ", with: "-")
                launch(screen.open, screen.extra + (dark ? ["-EDENCODEDark", "YES"] : []))
                screen.then?(app)
                pause(2.5)
                if let folder {
                    shot(file)
                    try? app.debugDescription.write(toFile: folder + "/\(file).tree.txt", atomically: true, encoding: .utf8)
                }
                var here = 0, coveredHere = 0
                // (The keyboard's suggestion bar is iOS's, not the app's: its three empty cells
                // have no description whatever the field asks for. Counted apart.)
                let keyboard = [app.otherElements["SystemInputAssistantView"], app.keyboards.firstMatch]
                    .filter(\.exists).map { $0.frame.insetBy(dx: -1, dy: -1) }
                var issues: [(kind: String, long: String, label: String?, frame: CGRect?)] = []
                do {
                    // (Contrast first, on its own: the other checks draw the screen again at other
                    // text sizes, and its elements come back with new ids.)
                    for kinds in [XCUIAccessibilityAuditType.contrast, XCUIAccessibilityAuditType.all.subtracting(.contrast)] {
                        let named = Self.elementsByID(app)
                        try app.performAccessibilityAudit(for: kinds) { issue in
                            let element = issue.element.map { ($0.label, $0.frame) } ?? named[Self.id(of: issue)]
                            issues.append((issue.compactDescription, issue.detailedDescription, element?.0, element?.1))
                            return true  // (written down, not failed: this walk only looks)
                        }
                    }
                } catch {
                    // (The audit has its own time limit, which a busy Mac can pass on a long screen:
                    // written down as that screen's line, and the walk goes on.)
                    found.append("\(name): the audit didn't finish: \(error.localizedDescription)")
                }
                for issue in issues {
                    let element = issue.label.map { "'\($0)' \(issue.frame ?? .zero)" } ?? "-"
                    if let frame = issue.frame, keyboard.contains(where: { $0.contains(frame) }) {
                        system.append("\(name): \(issue.kind) · \(frame)")
                    } else if let label = issue.label, let frame = issue.frame, Self.covered(app, label, frame) {
                        // (Under the keyboard, a bar or a sheet: no one reads it there, and Apple's
                        // audit measures what covers it. Listed apart.)
                        coveredHere += 1
                        covered.append("\(name): \(issue.kind) · \(element)")
                    } else {
                        here += 1
                        found.append("\(name): \(issue.kind) · \(element)")
                        details.append("\(name): \(issue.kind) · \(element)\n    \(issue.long)")
                    }
                }
                counts.append("\(name): \(here)" + (coveredHere > 0 ? " (and \(coveredHere) covered)" : ""))
                app.terminate()
            }
        }
        let text = (["\(found.count) findings"] + counts + [""] + found
                    + (covered.isEmpty ? [] : ["", "Covered, under the keyboard, a bar or a sheet (not hittable there): \(covered.count)"] + covered)
                    + (system.isEmpty ? [] : ["", "The keyboard's own (iOS's, not the app's): \(system.count)"] + system))
            .joined(separator: "\n")
        let attachment = XCTAttachment(string: text)
        attachment.name = "accessibility-audit"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder {
            try? text.write(toFile: folder + "/accessibility-audit.txt", atomically: true, encoding: .utf8)
            try? details.joined(separator: "\n").write(toFile: folder + "/accessibility-audit-details.txt", atomically: true, encoding: .utf8)
        }
        print("AUDIT:\n" + text)
    }
}
