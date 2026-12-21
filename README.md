# OpenToken iPhone workspace

This is a native, on-device starter for a personal ChatGPT plan. Open `OpenToken.xcodeproj` in Xcode, select the OpenToken scheme, and run it on iOS 17 or newer. For a real phone choose a development signing team and a unique bundle identifier. No API key, GitHub workspace or local Codex installation is needed for the ChatGPT path. This source build is separate from TestFlight and the App Store.

Tap **Continue with ChatGPT**. OpenAI handles sign-in in a system browser. Approve plan usage if offered. Choose a project, set a token target and tap **Invest**. Keep the app in the foreground during the build. The result is public. An investment is one run. Actual usage can exceed the target because OpenAI reports usage at the end of each request.

The Anthropic button opens a separate [Claude Code workspace](https://github.com/ethandgoodhart/opentoken-workspace/tree/claude) in the browser. Complete Claude Code setup there and use the returned browser tab for that build. GitHub quota applies to that path.

## How it works

The app follows [OpenAI’s on-device sign-in guide](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) and [Responses API requirements](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations). It registers OpenToken under the user's own account. A temporary listener binds only to the phone's loopback address. The app validates the callback, identity and granted permissions and stores credentials in the device-only Keychain.

The public website receives a one-time OpenToken link code and the list of supported models. Provider access and refresh tokens are sent only to OpenAI. The native app accepts commands only from the top-level OpenToken site. A real tap is required before requesting a build. The phone sends the public project to the selected model, checks the resulting HTML and JavaScript syntax without executing the project, and allows one repair request if the first draft fails and usage is below target. The workspace returns project code and the provider’s reported counts to OpenToken. A cancelled request can end without a usage report. Signing out disconnects the workspace and requests revocation from OpenAI.

Run the OpenToken scheme's tests for callback, identity, usage and HTML checks. The optional BrowserCheck scheme opens the live sign-in page on a clean simulator. Stop at OpenAI's login screen. It does not type credentials or approve access.

The included Xcode project is generated with XcodeGen from `project.yml`. No signing team or private signing data is included.
