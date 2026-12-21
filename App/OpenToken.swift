import SwiftUI
import WebKit

@main struct OpenToken: App {
  var body: some Scene {
    WindowGroup {
      Browser().ignoresSafeArea(.container, edges: .bottom)
    }
  }
}
struct Browser: UIViewControllerRepresentable {
  func makeUIViewController(context: Context) -> WorkspaceController { WorkspaceController() }
  func updateUIViewController(_ uiViewController: WorkspaceController, context: Context) {}
}

@MainActor
final class WorkspaceController: UIViewController, WKScriptMessageHandlerWithReply,
  WKNavigationDelegate, WKUIDelegate
{
  private var web: WKWebView!
  private let loading = UIActivityIndicatorView(style: .medium)
  private var worker: Worker?
  private var candidate: Worker?
  private var pending: (Int, String, Date, Account)?
  private var active: Task<Void, Never>?
  private var keepAlive: Task<Void, Never>?
  private var signingIn = false
  private var preparing = false
  private var tap: (String, Date)?
  private let isolated = WKContentWorld.world(name: "OpenToken tap")
  private let origin = URL(string: Worker.site)!

  override func viewDidLoad() {
    super.viewDidLoad()
    let config = WKWebViewConfiguration()
    config.allowsInlineMediaPlayback = true
    let controller = config.userContentController
    controller.addScriptMessageHandler(self, contentWorld: .page, name: "openTokenWorkspace")
    controller.addScriptMessageHandler(self, contentWorld: isolated, name: "userTap")
    // Only a real tap in the main view can authorize an iPhone build. Page
    // JavaScript and sandboxed previews cannot manufacture these messages.
    let gate = """
      document.addEventListener('click', e => {
        if (!e.isTrusted) return
        const target = e.target.closest('button')
        if (!target || target.disabled) return
        const kind = target.matches('.signProviders button:first-child') ? 'signIn' :
          target.matches('.investNow') ? 'prepare' : ''
        if (kind) window.webkit.messageHandlers.userTap.postMessage(kind)
      },true)
      """
    controller.addUserScript(
      WKUserScript(
        source: gate, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: isolated))
    web = WKWebView(frame: .zero, configuration: config)
    web.navigationDelegate = self
    web.uiDelegate = self
    web.allowsBackForwardNavigationGestures = true
    view = web
    loading.translatesAutoresizingMaskIntoConstraints = false
    loading.accessibilityLabel = "Opening OpenToken"
    loading.color = .systemBlue
    view.addSubview(loading)
    NSLayoutConstraint.activate([
      loading.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      loading.centerYAnchor.constraint(equalTo: view.centerYAnchor),
    ])
    loading.startAnimating()
    worker = try? Vault.load("worker", as: Worker.self)
    if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
    let path = worker == nil ? "/#signin" : "/"
    web.load(URLRequest(url: URL(string: Worker.site + path)!))
    renew()
    NotificationCenter.default.addObserver(
      self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification,
      object: nil)
  }
  func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    loading.stopAnimating()
  }
  @objc private func resume() { renew() }
  private func renew() {
    keepAlive?.cancel()
    guard let current = worker else { return }
    keepAlive = Task {
      while !Task.isCancelled {
        if UIApplication.shared.applicationState == .active {
          _ = try? await current.send("awake")
        }
        try? await Task.sleep(for: .seconds(18))
      }
    }
  }
  private func connect() async throws -> String {
    guard !signingIn, !preparing, active == nil else { throw Failure.denied }
    signingIn = true
    defer { signingIn = false }
    var models: [String]
    do {
      let account = try await Account.current()
      models = try await account.models()
    } catch Failure.expired {
      let flow = try SignIn(previous: Vault.load("registration", as: Registration.self))
      let account = try await flow.login(from: self)
      models = try await account.models()
    }
    let (worker, code) = try await Worker.start(models)
    candidate = worker
    return code
  }
  private func launch(_ id: String) throws {
    guard active == nil, let worker, let (amount, model, time, account) = pending,
      time.timeIntervalSinceNow > -30, UUID(uuidString: id) != nil
    else { throw Failure.invalid }
    pending = nil
    let build = Build(id: id, amount: amount, model: model, worker: worker, account: account)
    UIApplication.shared.isIdleTimerDisabled = true
    let task = Task { await build.run() }
    active = task
    Task {
      let monitor = Task {
        var lastContact = Date()
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(4))
          guard !Task.isCancelled else { return }
          do {
            let state = try await worker.send("progress", ["job": id])
            if state["stop"] as? Bool == true || state["limit"] as? Bool == true {
              task.cancel()
              return
            }
            lastContact = Date()
          } catch {
            if Date().timeIntervalSince(lastContact) > 30 {
              task.cancel()
              return
            }
          }
        }
      }
      await task.value
      monitor.cancel()
      active = nil
      UIApplication.shared.isIdleTimerDisabled = false
    }
  }
  private func handle(_ message: WKScriptMessage) async throws -> Any {
    let frame = message.frameInfo
    let from = frame.securityOrigin
    guard frame.isMainFrame, message.webView === web, from.protocol == "https",
      from.host == origin.host,
      from.port == 0 || from.port == 443
    else { throw Failure.invalid }
    if message.name == "userTap", let kind = message.body as? String {
      tap = (kind, Date())
      return true
    }
    guard let body = message.body as? Object, let action = body["action"] as? String else {
      throw Failure.invalid
    }
    if action == "signIn" || action == "prepare" {
      guard tap?.0 == action, let time = tap?.1, time.timeIntervalSinceNow > -2 else {
        throw Failure.denied
      }
      tap = nil
    }
    switch action {
    case "signIn": return try await connect()
    case "connected":
      guard let candidate else { throw Failure.invalid }
      try await candidate.send("awake")
      try Vault.save("worker", candidate)
      worker = candidate
      self.candidate = nil
      renew()
    case "prepare":
      guard !signingIn, !preparing, active == nil, let worker,
        let amount = body["amount"] as? Int, 1...10_000_000 ~= amount,
        let model = body["model"] as? String
      else { throw Failure.invalid }
      preparing = true
      defer { preparing = false }
      pending = nil
      let account = try await Account.current()
      try await worker.send("awake")
      pending = (amount, model, Date(), account)
    case "build":
      guard let id = body["job"] as? String else { throw Failure.invalid }
      try launch(id)
    case "signOut":
      active?.cancel()
      keepAlive?.cancel()
      pending = nil
      worker = nil
      candidate = nil
      try Vault.remove("worker")
      try await Account.signOut()
    default: throw Failure.invalid
    }
    return true
  }
  func userContentController(
    _ controller: WKUserContentController, didReceive message: WKScriptMessage,
    replyHandler: @escaping (Any?, String?) -> Void
  ) {
    Task {
      do { replyHandler(try await handle(message), nil) } catch Failure.unavailable {
        replyHandler(nil, "No supported ChatGPT coding model is available on this account.")
      } catch Failure.denied {
        replyHandler(nil, "Allow access to your ChatGPT plan to continue.")
      } catch { replyHandler(nil, "Could not complete the request on this iPhone.") }
    }
  }
  func webView(
    _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    guard let url = navigationAction.request.url else {
      decisionHandler(.cancel)
      return
    }
    if navigationAction.targetFrame?.isMainFrame == false
      || (url.scheme == "https" && url.host == origin.host && (url.port ?? 443) == 443
        && navigationAction.targetFrame != nil)
    {
      decisionHandler(.allow)
    } else {
      decisionHandler(.cancel)
      if url.scheme == "https" { UIApplication.shared.open(url) }
    }
  }
  func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    if (error as NSError).code == NSURLErrorCancelled || presentedViewController != nil { return }
    let alert = UIAlertController(
      title: "Couldn’t load OpenToken", message: "Check your internet connection and try again.",
      preferredStyle: .alert)
    alert.addAction(
      UIAlertAction(title: "Retry", style: .default) { [weak self] _ in
        self?.web.load(URLRequest(url: URL(string: Worker.site)!))
      })
    present(alert, animated: true)
  }
}
