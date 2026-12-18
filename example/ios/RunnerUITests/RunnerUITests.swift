import XCTest

/// Names shared with the example app and with whatever runs these tests.
private enum LaunchVariable {
  /// Turns the app's semantics tree on from the start.
  static let uiTest = "MOLTEN_GLASS_UI_TEST"
  static let uiTestOn = "1"
}

/// Set by whoever runs `testDemoMotion` (as `TEST_RUNNER_` plus this name):
/// the render-mode chip the recorded demo runs on.
private enum TestRunnerVariable {
  static let demoMode = "MOLTEN_GLASS_DEMO_MODE"
}

/// The tags the audit prints its lines with, so a reader of the test log can
/// pick them out.
private enum AuditLogTag {
  static let issue = "ACCESSIBILITYAUDIT"
  static let known = "ACCESSIBILITYAUDIT-KNOWN"
  static let summary = "ACCESSIBILITYAUDIT-SUMMARY"
}

/// The package's two renderers, as the audit names the screens it ran on.
private enum RendererPath {
  static let native = "native"
  static let imitation = "imitation"
}

/// The logical width of the phone the scripted motion is laid out for (an
/// iPhone 17).
private enum Phone {
  static let width: CGFloat = 402
}

/// The example's on-screen labels the tests find buttons by.
private enum ButtonLabel {
  static let automaticRenderer = "Auto"
  static let imitationRenderer = "Imitation"
  static let more = "More"
  static let back = "Back"
  static let favorite = "Favorite"
  static let merge = "Merge"
  static let separate = "Separate"
  static let disabled = "Disabled"
  static let pressedInDemo = ["Regular", "Clear", "Continue"]
}

/// Apple's accessibility audit on the demo and checks screens, on both
/// renderers, and a scripted walk through the demo (real touches) for screen
/// recordings.
final class RunnerUITests: XCTestCase {
  private static let launchTimeout: TimeInterval = 30
  private static let settleSeconds: UInt32 = 1
  private static let screenChangeTimeout: TimeInterval = 5

  override func setUpWithError() throws {
    continueAfterFailure = true
  }

  private func launchApp() -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment[LaunchVariable.uiTest] = LaunchVariable.uiTestOn
    app.launch()
    XCTAssertTrue(
      app.buttons[ButtonLabel.automaticRenderer].waitForExistence(timeout: Self.launchTimeout))
    return app
  }

  private static func auditTypeNames(_ type: XCUIAccessibilityAuditType) -> String {
    let known: [(XCUIAccessibilityAuditType, String)] = [
      (.contrast, "contrast"),
      (.elementDetection, "elementDetection"),
      (.hitRegion, "hitRegion"),
      (.sufficientElementDescription, "sufficientElementDescription"),
      (.dynamicType, "dynamicType"),
      (.textClipped, "textClipped"),
      (.trait, "trait"),
    ]
    let names = known.filter { type.contains($0.0) }.map { $0.1 }
    return names.isEmpty ? "other(\(type.rawValue))" : names.joined(separator: "+")
  }

  // Flutter on iOS exposes every scroll view as an element and gives it no
  // way to carry a label (a Semantics label lands on a node above or below
  // the scrolling one), so the audit reports it as having no description.
  // That is the framework's, not this package's or this screen's; it is
  // printed as known and doesn't fail the run. Anything else does.
  private static func isUnlabeledFlutterScrollView(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
    guard issue.auditType == .sufficientElementDescription else { return false }
    guard let element = issue.element else { return false }
    return element.elementType == .scrollView && element.label.isEmpty
  }

  /// Runs the audit on what is on screen and returns one line per issue that
  /// fails the run. Every issue is printed (the handler returns true) so one
  /// run reports all of them; the caller fails the test at the end.
  private func audit(_ app: XCUIApplication, screen: String) -> [String] {
    var issues: [String] = []
    do {
      try app.performAccessibilityAudit(for: .all) { issue in
        let element = issue.element
        let label = element?.label ?? "(no element)"
        let frame = element.map { NSCoder.string(for: $0.frame) } ?? ""
        let line =
          "\(screen) | \(Self.auditTypeNames(issue.auditType)) | \(label) | \(frame) | \(issue.compactDescription)"
        if Self.isUnlabeledFlutterScrollView(issue) {
          print("\(AuditLogTag.known) \(line) | Flutter scroll view, no label API")
          return true
        }
        issues.append(line)
        print("\(AuditLogTag.issue) \(line)")
        return true
      }
    } catch {
      let line = "\(screen) | auditError | | | \(error)"
      issues.append(line)
      print("\(AuditLogTag.issue) \(line)")
    }
    print("\(AuditLogTag.summary) \(screen) issues=\(issues.count)")
    return issues
  }

  func testAccessibilityAuditOnDemoAndChecksBothRenderers() throws {
    let app = launchApp()
    var issues: [String] = []
    let renderers = [
      (chip: ButtonLabel.automaticRenderer, path: RendererPath.native),
      (chip: ButtonLabel.imitationRenderer, path: RendererPath.imitation),
    ]
    for renderer in renderers {
      app.buttons[renderer.chip].tap()
      sleep(Self.settleSeconds)
      issues += audit(app, screen: "demo/\(renderer.path)")

      app.buttons[ButtonLabel.more].tap()
      XCTAssertTrue(app.buttons[ButtonLabel.back].waitForExistence(timeout: Self.screenChangeTimeout))
      sleep(Self.settleSeconds)
      issues += audit(app, screen: "checks/\(renderer.path)")
      app.buttons[ButtonLabel.back].tap()
      sleep(Self.settleSeconds)
    }
    XCTAssertTrue(issues.isEmpty, issues.joined(separator: "\n"))
  }

  // Scripted motion for the demo recordings: scroll, presses, the merge,
  // a disabled tap. Run it while `xcrun simctl io <id> recordVideo` records.
  // Points are on the phone's screen; the drags run along the right edge,
  // clear of the glass.
  private enum Motion {
    static let dragInsetFromRightEdge: CGFloat = 22
    static let dragX: CGFloat = Phone.width - dragInsetFromRightEdge
    static let scrollUpFrom: CGFloat = 330
    static let scrollUpTo: CGFloat = 120
    static let scrollDownFrom: CGFloat = 200
    static let scrollDownTo: CGFloat = 420
    static let finalScrollFrom: CGFloat = 420
    static let finalScrollTo: CGFloat = 160
    static let touchDownSeconds: TimeInterval = 0.1
    static let holdAfterDragSeconds: TimeInterval = 0.3
    static let holdAfterFinalDragSeconds: TimeInterval = 0.5
    static let longPressSeconds: TimeInterval = 1.2
    static let shortPauseMicroseconds: useconds_t = 500_000
    static let pauseSeconds: UInt32 = 1
    static let animationSeconds: UInt32 = 2
    static let mergeCycles = 2
  }

  func testDemoMotion() throws {
    let app = launchApp()
    let mode =
      ProcessInfo.processInfo.environment[TestRunnerVariable.demoMode] ?? ButtonLabel.automaticRenderer
    app.buttons[mode].tap()
    sleep(Motion.animationSeconds)
    let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
    func drag(from startY: CGFloat, to endY: CGFloat, hold: TimeInterval) {
      origin.withOffset(CGVector(dx: Motion.dragX, dy: startY)).press(
        forDuration: Motion.touchDownSeconds,
        thenDragTo: origin.withOffset(CGVector(dx: Motion.dragX, dy: endY)),
        withVelocity: .slow,
        thenHoldForDuration: hold
      )
    }
    drag(from: Motion.scrollUpFrom, to: Motion.scrollUpTo, hold: Motion.holdAfterDragSeconds)
    drag(from: Motion.scrollDownFrom, to: Motion.scrollDownTo, hold: Motion.holdAfterDragSeconds)
    sleep(Motion.pauseSeconds)
    for label in ButtonLabel.pressedInDemo {
      app.buttons[label].press(forDuration: Motion.longPressSeconds)
      usleep(Motion.shortPauseMicroseconds)
    }
    app.buttons[ButtonLabel.favorite].tap()
    usleep(Motion.shortPauseMicroseconds)
    app.buttons[ButtonLabel.favorite].tap()
    sleep(Motion.pauseSeconds)
    for _ in 0..<Motion.mergeCycles {
      app.buttons[ButtonLabel.merge].tap()
      sleep(Motion.animationSeconds)
      app.buttons[ButtonLabel.separate].tap()
      sleep(Motion.animationSeconds)
    }
    app.buttons[ButtonLabel.disabled].tap()
    sleep(Motion.pauseSeconds)
    drag(from: Motion.finalScrollFrom, to: Motion.finalScrollTo, hold: Motion.holdAfterFinalDragSeconds)
    sleep(Motion.animationSeconds)
  }
}
