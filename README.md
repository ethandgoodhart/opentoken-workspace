# OpenToken workspace

Use your own private GitHub Codespace for one of your coding subscriptions.

[Open Codex](https://codespaces.new/ethandgoodhart/opentoken-workspace/tree/opentoken2-codex?quickstart=1) · [Open Claude Code](https://codespaces.new/ethandgoodhart/opentoken-workspace/tree/opentoken2-claude?quickstart=1)

1. Create or resume your Codespace. Allow the startup task when prompted. If the terminal stays closed, choose **Terminal → New Terminal** and run `npm start`.
2. Sign in directly through the official coding tool. For Codex, you may need to enable device login in ChatGPT security settings. Keep provider login codes between you and the provider.
3. If the browser doesn’t return automatically, open the private **Return to OpenToken** link in the terminal. Connect only your own workspace. Keep the terminal running while you build.

At [OpenToken](https://opentoken2.vercel.app/), pick a project and press **Invest**. Each click starts one public coding build. Usage is reported by the coding tool. A target is checked when usage arrives and can be exceeded, especially when the first report arrives at completion.

## What runs here

The startup task launches the tool installed by this branch. OpenToken sends a project description, the last public version, a model and a token target. The tool can edit a temporary HTML file and check its JavaScript syntax. The connector sends that project's code, model, status and usage counts back to OpenToken. It does not upload provider login files, provider tokens or terminal logs. The site cannot run arbitrary terminal commands through the connector.

Keep the return link and workspace code private. They authorize a browser to use your plan. They expire in ten minutes and work once. OpenToken links last up to seven days. If you stop your Codespace, run `npm start` again when you resume. Use an OpenToken passkey to keep your profile across devices.

Press **Ctrl+C** to disconnect. Signing out of OpenToken disconnects the workspace. The official tool can stay signed in until you sign out of it or delete the Codespace. Keep this a dedicated, private workspace. Never share it or put passwords or keys in the repository. Only use a branch and startup task you trust.

GitHub's [Codespaces usage and billing](https://docs.github.com/en/billing/concepts/product-billing/github-codespaces) and your provider's subscription limits apply. Stop the Codespace when you're done to avoid idle compute use. Delete it when you no longer need its storage.
