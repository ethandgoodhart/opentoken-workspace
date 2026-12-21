import XCTest

@testable import OpenToken

final class WorkspaceTests: XCTestCase {
  func testRegistration() throws {
    let host = Attempt.hostID(saved: nil)
    XCTAssertEqual(Attempt.hostID(saved: host), host)
    XCTAssertEqual(Attempt.hostID(saved: String(host.dropFirst(9))), host)
    let a = Attempt(host: host, saved: nil)
    let url = try XCTUnwrap(
      URLComponents(url: try a.authorize(18332), resolvingAgainstBaseURL: false))
    let query = Dictionary(
      uniqueKeysWithValues: (url.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    XCTAssertEqual(url.host, "auth.openai.com")
    XCTAssertEqual(query["client_id"], "dynamic_agent_client")
    XCTAssertTrue(query["ext_agent_host_id"]!.hasPrefix("urn:uuid:"))
    XCTAssertNotNil(UUID(uuidString: String(host.dropFirst(9))))
    XCTAssertEqual(query["redirect_uri"], "http://127.0.0.1:18332/auth/callback")
    XCTAssertFalse(url.description.contains(a.verifier))
    XCTAssertTrue(query["scope"]!.contains("chatgpt.tokens.use.direct"))
    let header =
      "GET /auth/callback?state=\(a.state)&code=test&client_id=issued HTTP/1.1\r\nHost: 127.0.0.1:18332\r\n\r\n"
    let response = try XCTUnwrap(a.callback(header, port: 18332))
    XCTAssertEqual(response["client_id"], "issued")
    XCTAssertEqual(response["redirect_uri"], query["redirect_uri"])
    XCTAssertNil(try a.callback(header, port: 12345))
    XCTAssertNil(
      try a.callback(header.replacingOccurrences(of: a.state, with: "invalid"), port: 18332))
    XCTAssertThrowsError(
      try a.callback(
        header.replacingOccurrences(of: "code=test", with: "error=access_denied"), port: 18332))
    XCTAssertThrowsError(
      try a.callback(header.replacingOccurrences(of: "&client_id=issued", with: ""), port: 18332))
    let b = Attempt(host: "phone", saved: Registration(client: "saved", subject: "person"))
    XCTAssertThrowsError(
      try b.callback(header.replacingOccurrences(of: a.state, with: b.state), port: 18332))
  }
  func testIdentity() throws {
    let claims: Object = [
      "iss": "https://auth.openai.com", "aud": "issued", "exp": Date().timeIntervalSince1970 + 100,
      "nonce": "n", "sub": "test",
    ]
    let profile = try Account.claims(claims, client: "issued", nonce: "n", expected: nil)
    XCTAssertEqual(profile.subject, "test")
    XCTAssertThrowsError(try Account.claims(claims, client: "wrong", nonce: "n", expected: nil))
    XCTAssertThrowsError(
      try Account.claims(claims, client: "issued", nonce: "wrong", expected: nil))
    XCTAssertThrowsError(
      try Account.claims(
        claims, client: "issued", nonce: "n",
        expected: Registration(client: "issued", subject: "someone-else")))
  }
  func testUsageAndCode() throws {
    var use = Usage()
    try use.record([
      "input_tokens": 100, "input_tokens_details": ["cached_tokens": 40], "output_tokens": 11,
    ])
    try use.record(["input_tokens": 4, "output_tokens": 5])
    XCTAssertEqual(use.total, 120)
    XCTAssertEqual(use.input, 64)
    XCTAssertEqual(use.cached, 40)
    XCTAssertThrowsError(
      try use.record([
        "input_tokens": 20, "input_tokens_details": ["cached_tokens": 40], "output_tokens": 1,
      ]))
    XCTAssertNil(Build.check("<html><script>throw Error('do not execute')</script></html>"))
    XCTAssertNotNil(Build.check("<html><script>if(</script></html>"))
    XCTAssertNotNil(Build.check("partial"))
  }
}
