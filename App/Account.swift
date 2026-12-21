import CryptoKit
import Foundation
import Security

typealias Object = [String: Any]
enum Failure: Error { case invalid, denied, network, storage, expired, cancelled, unavailable }

func require(_ condition: Bool) throws {
  if !condition { throw Failure.invalid }
}

extension Data {
  init(urlEncoded value: String) throws {
    let raw = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(
      of: "_", with: "/")
    guard
      let data = Data(base64Encoded: raw + String(repeating: "=", count: (4 - raw.count % 4) % 4))
    else { throw Failure.invalid }
    self = data
  }

  var urlEncoded: String {
    base64EncodedString().replacingOccurrences(of: "=", with: "").replacingOccurrences(
      of: "+", with: "-"
    ).replacingOccurrences(of: "/", with: "_")
  }
  func object() throws -> Object {
    guard let map = try JSONSerialization.jsonObject(with: self) as? Object else {
      throw Failure.invalid
    }
    return map
  }
}

enum Vault {
  private static func query(_ key: String) -> Object {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "OpenToken.Workspace", kSecAttrAccount as String: key,
    ]
  }
  static func load<T: Decodable>(_ key: String, as: T.Type = T.self) throws -> T? {
    var request = query(key)
    request[kSecReturnData as String] = true
    var value: CFTypeRef?
    let result = SecItemCopyMatching(request as CFDictionary, &value)
    if result == errSecItemNotFound { return nil }
    guard result == errSecSuccess, let bytes = value as? Data else { throw Failure.storage }
    return try JSONDecoder().decode(T.self, from: bytes)
  }
  static func save<T: Encodable>(_ key: String, _ item: T) throws {
    let search = query(key)
    let values: Object = [
      kSecValueData as String: try JSONEncoder().encode(item),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    var status = SecItemUpdate(search as CFDictionary, values as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(search.merging(values) { _, new in new } as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw Failure.storage }
  }
  static func remove(_ key: String) throws {
    let status = SecItemDelete(query(key) as CFDictionary)
    if status != errSecSuccess && status != errSecItemNotFound { throw Failure.storage }
  }
}

// Never follow a redirect with a credential, use a browser cookie, or cache a reply.
final class HTTP: NSObject, URLSessionTaskDelegate {
  static let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.urlCache = nil
    config.urlCredentialStorage = nil
    config.timeoutIntervalForRequest = 60
    return URLSession(configuration: config, delegate: HTTP(), delegateQueue: nil)
  }()
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
  static func send(_ request: URLRequest) async throws -> Data {
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw Failure.network }
    if http.statusCode == 401 || http.statusCode == 400 { throw Failure.expired }
    guard http.statusCode == 200 else { throw Failure.network }
    return data
  }
  static func encoded(_ fields: [String: String]) -> String {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    return fields.map { k, v in
      k + "=" + (v.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
    }.joined(separator: "&")
  }
  static func auth(_ path: String, _ fields: [String: String]) async throws -> Data {
    var request = URLRequest(
      url: URL(string: "https://auth.openai.com/api/accounts/oauth/" + path)!)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data(encoded(fields).utf8)
    return try await send(request)
  }
}

struct Registration: Codable {
  let client: String
  let subject: String
}

struct Account: Codable {
  let profile: Registration
  let idToken: String
  let access: String
  let refresh: String
  let expiry: Date
  let scopes: String

  static let resource = "https://api.openai.com/v1"
  static func claims(_ map: Object, client: String, nonce: String?, expected: Registration?) throws
    -> Registration
  {
    let audiences = map["aud"] as? [String] ?? [map["aud"] as? String ?? ""]
    guard map["iss"] as? String == "https://auth.openai.com", audiences.contains(client),
      audiences.count == 1 || map["azp"] as? String == client,
      let sub = map["sub"] as? String, !sub.isEmpty,
      let expires = map["exp"] as? Double, expires > Date().timeIntervalSince1970,
      nonce == nil || map["nonce"] as? String == nonce
    else { throw Failure.invalid }
    if let expected { try require(sub == expected.subject && client == expected.client) }
    return Registration(client: client, subject: sub)
  }

  static func verify(_ jwt: String, client: String, nonce: String?, expected: Registration?)
    async throws -> Registration
  {
    let split = jwt.components(separatedBy: ".")
    try require(split.count == 3)
    let header = try Data(urlEncoded: split[0]).object()
    guard header["alg"] as? String == "RS256", let kid = header["kid"] as? String else {
      throw Failure.invalid
    }
    let jwks = try await HTTP.send(
      URLRequest(url: URL(string: "https://auth.openai.com/.well-known/jwks.json")!)
    ).object()
    guard let keys = jwks["keys"] as? [Object],
      let entry = keys.first(where: {
        $0["kid"] as? String == kid && $0["kty"] as? String == "RSA"
          && $0["use"] as? String == "sig" && $0["alg"] as? String == "RS256"
      }),
      let cert = (entry["x5c"] as? [String])?.first, let der = Data(base64Encoded: cert),
      let leaf = SecCertificateCreateWithData(nil, der as CFData),
      let key = SecCertificateCopyKey(leaf)
    else { throw Failure.invalid }
    let message = Data((split[0] + "." + split[1]).utf8)
    let signature = try Data(urlEncoded: split[2])
    try require(
      SecKeyVerifySignature(
        key, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, signature as CFData, nil))
    return try claims(
      Data(urlEncoded: split[1]).object(), client: client, nonce: nonce, expected: expected)
  }

  static func authorize(
    _ params: [String: String], nonce: String?, previous: Registration?, oldScopes: String? = nil
  ) async throws -> Account {
    guard let client = params["client_id"], client != "dynamic_agent_client" else {
      throw Failure.invalid
    }
    let fields = params.merging(["resource": resource]) { _, n in n }
    let data = try await HTTP.auth("token", fields).object()
    guard let scopes = data["scope"] as? String ?? oldScopes,
      Set(scopes.split(separator: " ")).isSuperset(of: [
        "resource.invoke", "chatgpt.tokens.use.direct",
      ]),
      let id = data["id_token"] as? String,
      let access = data["access_token"] as? String, !access.isEmpty,
      let refresh = data["refresh_token"] as? String, !refresh.isEmpty,
      let duration = data["expires_in"] as? Double, duration > 0
    else { throw Failure.denied }
    let profile = try await verify(id, client: client, nonce: nonce, expected: previous)
    let account = Account(
      profile: profile, idToken: id, access: access, refresh: refresh,
      expiry: Date().addingTimeInterval(duration), scopes: scopes)
    try Task.checkCancellation()
    try Vault.save("registration", profile)
    try Vault.save("account", account)
    return account
  }
  static func current() async throws -> Account {
    guard let current = try Vault.load("account", as: Account.self) else { throw Failure.expired }
    if current.expiry.timeIntervalSinceNow > 120 { return current }
    return try await authorize(
      [
        "grant_type": "refresh_token", "client_id": current.profile.client,
        "refresh_token": current.refresh,
      ], nonce: nil, previous: current.profile, oldScopes: current.scopes)
  }
  static func signOut() async throws {
    guard let account = try Vault.load("account", as: Account.self) else { return }
    try Vault.remove("account")
    try Vault.remove("registration")
    _ = try await HTTP.auth(
      "revoke",
      [
        "token": account.refresh, "token_type_hint": "refresh_token",
        "client_id": account.profile.client,
      ])
  }
  func request(_ path: String) -> URLRequest {
    var request = URLRequest(url: URL(string: Self.resource + "/" + path)!)
    request.setValue("Bearer " + access, forHTTPHeaderField: "Authorization")
    return request
  }
  func models() async throws -> [String] {
    let reply = try await HTTP.send(request("models")).object()
    let entries = reply["models"] as? [Object] ?? []
    let models = entries.compactMap { item -> String? in
      guard item["visibility"] as? String == "list", let model = item["slug"] as? String,
        model.range(of: "^gpt-[5-9][a-z0-9.-]{0,64}$", options: .regularExpression) != nil,
        !model.contains("mini"), !model.contains("nano")
      else { return nil }
      return model
    }
    guard !models.isEmpty else { throw Failure.unavailable }
    return Array(models.prefix(32))
  }
}
