import CryptoKit
import Foundation
import Network
import SafariServices

struct Attempt {
  static func hostID(saved: String?) -> String {
    if let saved, saved.hasPrefix("urn:uuid:"), UUID(uuidString: String(saved.dropFirst(9))) != nil
    {
      return saved
    }
    let uuid = saved.flatMap(UUID.init(uuidString:)) ?? UUID()
    return "urn:uuid:" + uuid.uuidString.lowercased()
  }
  let host: String
  let saved: Registration?
  let state = random()
  let nonce = random()
  let verifier = random()

  private static func random() -> String {
    var bytes = [UInt8](repeating: 0, count: 32)
    var rng = SystemRandomNumberGenerator()
    for i in bytes.indices { bytes[i] = .random(in: 0...255, using: &rng) }
    return Data(bytes).urlEncoded
  }
  func redirect(_ port: UInt16) -> String { "http://127.0.0.1:\(port)/auth/callback" }
  func authorize(_ port: UInt16) throws -> URL {
    var query = [
      "client_id": saved?.client ?? "dynamic_agent_client",
      "response_type": "code", "redirect_uri": redirect(port),
      "scope": "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct",
      "state": state, "nonce": nonce, "resource": Account.resource, "ext_agent_host_id": host,
      "code_challenge_method": "S256",
      "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).urlEncoded,
    ]
    if saved == nil { query["agent_name_hint"] = "OpenToken" }
    guard
      let url = URL(string: "https://auth.openai.com/api/accounts/authorize?" + HTTP.encoded(query))
    else { throw Failure.invalid }
    return url
  }

  func callback(_ header: String, port: UInt16) throws -> [String: String]? {
    let lines = header.components(separatedBy: "\r\n")
    let request = lines[0].components(separatedBy: " ")
    let hosts = lines.filter { $0.lowercased().hasPrefix("host:") }
    guard request.count == 3, request[0] == "GET", hosts.count == 1,
      hosts[0].lowercased() == "host: 127.0.0.1:\(port)",
      request[1].hasPrefix("/auth/callback?"),
      let q = URLComponents(string: request[1])?.queryItems
    else { return nil }
    func unique(_ key: String) -> String? {
      let items = q.filter { $0.name == key }
      return items.count == 1 ? items[0].value : nil
    }
    guard unique("state") == state else { return nil }
    guard !q.contains(where: { $0.name == "error" }) else { throw Failure.denied }
    let issued = unique("client_id")
    if issued == nil && q.contains(where: { $0.name == "client_id" }) { throw Failure.invalid }
    guard let code = unique("code"), !code.isEmpty,
      let client = issued ?? saved?.client, !client.isEmpty, client != "dynamic_agent_client",
      saved == nil || client == saved?.client
    else { throw Failure.invalid }
    return [
      "grant_type": "authorization_code", "client_id": client, "code": code,
      "code_verifier": verifier, "redirect_uri": redirect(port),
    ]
  }
}

// The system browser and listener live only while the sign-in sheet is open.
@MainActor final class SignIn: NSObject, @preconcurrency SFSafariViewControllerDelegate {
  let attempt: Attempt
  private let listener: NWListener
  private var browser: SFSafariViewController?
  private var continuation: CheckedContinuation<[String: String], Error>?
  private var pending = [NWConnection]()
  private var timer: Task<Void, Never>?

  init(previous: Registration?) throws {
    let host = try Attempt.hostID(saved: Vault.load("host", as: String.self))
    try Vault.save("host", host)
    attempt = Attempt(host: host, saved: previous)
    let config = NWParameters.tcp
    config.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    listener = try NWListener(using: config)
  }
  func login(from owner: UIViewController) async throws -> Account {
    let params: [String: String] = try await withCheckedThrowingContinuation { cont in
      continuation = cont
      timer = Task { [weak self] in
        try? await Task.sleep(for: .seconds(300))
        if !Task.isCancelled { self?.complete(.failure(Failure.cancelled)) }
      }
      listener.stateUpdateHandler = { [weak self] state in
        Task { @MainActor in
          guard let self, self.continuation != nil else { return }
          switch state {
          case .ready:
            guard self.browser == nil, let port = self.listener.port?.rawValue,
              let url = try? self.attempt.authorize(port)
            else {
              self.complete(.failure(Failure.invalid))
              return
            }
            let sheet = SFSafariViewController(url: url)
            sheet.delegate = self
            sheet.isModalInPresentation = true
            self.browser = sheet
            owner.present(sheet, animated: true)
          case .failed: self.complete(.failure(Failure.unavailable))
          default: break
          }
        }
      }
      listener.newConnectionHandler = { [weak self] client in
        Task { @MainActor in
          guard let self, self.continuation != nil, self.pending.count < 12 else {
            client.cancel()
            return
          }
          self.pending.append(client)
          client.start(queue: .main)
          self.receive(client, Data())
        }
      }
      listener.start(queue: .main)
    }
    return try await Account.authorize(params, nonce: attempt.nonce, previous: attempt.saved)
  }
  private func receive(_ client: NWConnection, _ data: Data) {
    client.receive(minimumIncompleteLength: 1, maximumLength: 8192) {
      [weak self] chunk, _, done, error in
      Task { @MainActor in
        guard let self, let chunk, error == nil, let port = self.listener.port?.rawValue else {
          self?.close(client)
          return
        }
        let bytes = data + chunk
        guard bytes.count <= 16384 else {
          self.close(client)
          return
        }
        guard let header = String(data: bytes, encoding: .utf8), header.contains("\r\n\r\n") else {
          if done { self.close(client) } else { self.receive(client, bytes) }
          return
        }
        let outcome = Result { try self.attempt.callback(header, port: port) }
        let response =
          "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\nReturn to OpenToken."
        client.send(
          content: Data(response.utf8),
          completion: .contentProcessed { _ in
            Task { @MainActor in
              self.close(client)
              switch outcome {
              case .success(let fields?): self.complete(.success(fields))
              case .failure(let error): self.complete(.failure(error))
              default: break
              }
            }
          })
      }
    }
  }
  private func close(_ client: NWConnection) {
    pending.removeAll { $0 === client }
    client.cancel()
  }
  func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
    complete(.failure(Failure.cancelled))
  }
  private func complete(_ result: Result<[String: String], Error>) {
    guard let resume = continuation else { return }
    continuation = nil
    listener.cancel()
    pending.forEach { $0.cancel() }
    pending.removeAll()
    timer?.cancel()
    browser?.dismiss(animated: true)
    browser = nil
    resume.resume(with: result)
  }
}
