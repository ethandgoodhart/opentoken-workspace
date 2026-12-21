import XCTest

// Optional network test. Runs only on a disposable, signed-out simulator.
// Do not type credentials or confirm consent as part of this test.
final class BrowserTests: XCTestCase {
  @MainActor
  func testOpenProvider() throws {
    guard ProcessInfo.processInfo.environment["OPENTOKEN_LIVE_TEST"] == "1" else {
      throw XCTSkip("Requires a clean simulator and a live connection")
    }
    let app = XCUIApplication()
    app.launch()
    let signIn = app.buttons["Continue with ChatGPT"].firstMatch
    XCTAssertTrue(signIn.waitForExistence(timeout: 35))
    XCTAssertTrue(app.buttons["Sign in with Anthropic"].firstMatch.exists)
    signIn.tap()
    let provider = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS[c] 'auth.openai.com' OR value CONTAINS[c] 'auth.openai.com'")
    ).firstMatch
    XCTAssertTrue(provider.waitForExistence(timeout: 22))
    let form = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS[c] 'email address' OR label CONTAINS[c] 'continue with google' OR label CONTAINS[c] 'log in or sign up'")
    ).firstMatch
    XCTAssertTrue(form.waitForExistence(timeout: 45))
  }
}
