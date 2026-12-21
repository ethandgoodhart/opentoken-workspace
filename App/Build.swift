import Foundation
import JavaScriptCore

struct Usage {
  var input = 0, cached = 0, output = 0
  var total: Int { input + cached + output }
  mutating func record(_ usage: Object) throws {
    let cachedTokens = (usage["input_tokens_details"] as? Object)?["cached_tokens"] as? Int ?? 0
    guard let inCount = usage["input_tokens"] as? Int, let out = usage["output_tokens"] as? Int,
      (0...100_000_000).contains(inCount), (0...100_000_000).contains(out),
      (0...inCount).contains(cachedTokens), inCount + out > 0
    else { throw Failure.invalid }
    cached += cachedTokens
    input += inCount - cachedTokens
    output += out
  }
  func receipt(final: Bool) -> Object {
    ["input": input, "read": cached, "write": 0, "output": output, "final": final]
  }
}

struct Worker: Codable {
  let token: String
  static let site = "https://moonshot-builds.vercel.app"
  static func start(_ models: [String]) async throws -> (Worker, String) {
    let reply = try await Worker(token: "").send(
      "start", ["provider": "codex", "phoneModels": models])
    guard let key = reply["token"] as? String, key.count == 43, let code = reply["code"] as? String,
      code.count == 12
    else { throw Failure.invalid }
    return (Worker(token: key), code)
  }
  @discardableResult
  func send(_ op: String, _ params: Object = [:]) async throws -> Object {
    var req = URLRequest(url: URL(string: Self.site + "/api/host?mode=workspace")!)
    req.httpMethod = "POST"
    req.httpShouldHandleCookies = false
    req.timeoutInterval = 15
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if !token.isEmpty { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
    req.httpBody = try JSONSerialization.data(
      withJSONObject: params.merging(["op": op]) { _, o in o })
    return try await HTTP.send(req).object()
  }
}

struct Build {
  let id: String
  let amount: Int
  let model: String
  let worker: Worker
  let account: Account

  // Parse scripts without evaluating any project code on the phone.
  static func check(_ source: String) -> String? {
    guard source.utf16.count <= 110000, source.localizedCaseInsensitiveContains("<html"),
      source.localizedCaseInsensitiveContains("</html>")
    else { return "Return one complete HTML document up to 110,000 characters." }
    guard let js = JSGlobalContextCreate(nil) else { return "Could not check the scripts." }
    defer { JSGlobalContextRelease(js) }
    let pattern = try! NSRegularExpression(
      pattern: "<script\\b[^>]*>(.*?)</script>",
      options: [.caseInsensitive, .dotMatchesLineSeparators])
    for match in pattern.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
      guard let range = Range(match.range(at: 1), in: source) else { continue }
      let script = JSStringCreateWithUTF8CString(String(source[range]))
      defer { JSStringRelease(script) }
      if !JSCheckScriptSyntax(js, script, nil, 1, nil) {
        return "Inline script has a syntax error. Fix the JavaScript and return the full document."
      }
    }
    return nil
  }
  private func generate(instructions: String, input: String) async throws -> (String, Object) {
    var req = account.request("responses")
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
    let params: Object = [
      "instructions": instructions
        + " No external tools are available. Return just the complete offline HTML, without Markdown.",
      "model": model, "input": [["role": "user", "content": input]], "store": false, "stream": true,
    ]
    req.httpBody = try JSONSerialization.data(withJSONObject: params)
    let (bytes, response) = try await HTTP.session.bytes(for: req)
    guard let status = response as? HTTPURLResponse, status.statusCode == 200 else {
      throw Failure.denied
    }
    var html = ""
    for try await line in bytes.lines {
      try Task.checkCancellation()
      guard line.hasPrefix("data:"), let item = try? Data(line.dropFirst(5).utf8).object() else {
        continue
      }
      switch item["type"] as? String {
      case "response.output_text.delta":
        if html.utf8.count < 500000 { html += item["delta"] as? String ?? "" }
      case "response.completed", "response.incomplete":
        guard let result = item["response"] as? Object, let usage = result["usage"] as? Object
        else { throw Failure.invalid }
        return (html.trimmingCharacters(in: .whitespacesAndNewlines), usage)
      case "response.failed", "error": throw Failure.denied
      default: continue
      }
    }
    throw Failure.network
  }
  func run() async {
    var finish: Object = ["job": id, "error": "interrupted"]
    var usage = Usage()
    do {
      let reply = try await worker.send("next", ["job": id])
      guard let job = reply["job"] as? Object, job["id"] as? String == id,
        job["model"] as? String == model,
        job["budget"] as? Int == amount, let instructions = job["instructions"] as? String,
        var input = job["input"] as? String
      else { throw Failure.invalid }
      for attempt in 0...1 {
        try Task.checkCancellation()
        let (html, report) = try await generate(instructions: instructions, input: input)
        try usage.record(report)
        finish["receipt"] = usage.receipt(final: true)
        guard let error = Self.check(html) else {
          finish.removeValue(forKey: "error")
          finish["source"] = html
          break
        }
        if usage.total >= amount || attempt == 1 {
          finish["error"] = usage.total >= amount ? "limit" : "invalid"
          break
        }
        let state = try await worker.send(
          "progress", ["job": id, "receipt": usage.receipt(final: false)])
        guard state["stop"] as? Bool != true, state["limit"] as? Bool != true else { break }
        finish["receipt"] = usage.receipt(final: false)
        input +=
          "\nThis draft failed the local check. " + error + "\n" + String(html.prefix(110000))
      }
    } catch Failure.denied { finish["error"] = "account" } catch {}
    // User cancellation also cancels URLSession. Use a separate task to settle
    // the job and any last confirmed usage even after the stream was cancelled.
    await Task {
      for _ in 0..<2 {
        if (try? await worker.send("finish", finish)) != nil { return }
      }
    }.value
  }
}
