# OpenToken workspace

Use your own private GitHub Codespace for one of your coding subscriptions.

[Open Codex](https://codespaces.new/ethandgoodhart/opentoken-workspace/tree/opentoken2-codex?quickstart=1) · [Open Claude Code](https://codespaces.new/ethandgoodhart/opentoken-workspace/tree/opentoken2-claude?quickstart=1)

1. Create or resume your Codespace. Allow the startup task when prompted. If the terminal stays closed, choose **Terminal → New Terminal** and run `npm start`.
2. Sign in directly through the official coding tool. For Codex, you may need to enable device login in ChatGPT security settings. Keep provider login codes between you and the provider.
3. If the browser doesn’t return automatically, open the private **Return to OpenToken** link in the terminal. Connect only your own workspace. Keep the terminal running while you build.

[Pick a project](https://opentoken2.vercel.app/start) or [try a Tiny Golf build](https://opentoken2.vercel.app/#invest/tiny-golf). Edit the public brief, enter a token target and review it before you start one build. The result is a separate public prototype. The original GitHub project stays unchanged.

Use **Stop** on the build page to end work early. The coding tool reports usage, including input, output and cache activity. A run can exceed the target before the next reading, especially if usage arrives only at completion. Your provider applies its own billing and plan limits.

## Edit a version with a connected terminal

[Pick a version of Tiny Golf](https://opentoken2.vercel.app/compare#golf) and choose **Remix my pick**, or [open the lighthouse version](https://opentoken2.vercel.app/room/tiny-golf/build/starter-bank-gull?edit=1). Choose **Review one measured run**. If you connected with an older copy, stop it and reconnect with the current command or an updated Codespace.

Check the selected source, public request, model and token target. Start one build when ready. You can also ask other players to try both versions. Each new edit needs your approval. The editor uses the public source you picked. Progress stays in the requesting browser. The resulting game, code, name and usage are public.

## Run a single prototype from your own terminal

If you already use Codex or Claude Code on this computer, sign in to your plan in that app. Use Node.js 20 or newer. Check the connector below. From this checkout, run `node workspace.mjs codex --once` or `node workspace.mjs claude --once`. You can also get the same connector and a command that checks the download on the [project review page](https://opentoken2.vercel.app/#invest/tiny-golf).

Choose **Run once in my terminal** there. Choose your provider and enter the private code shown in your terminal within ten minutes. Anyone with the code can use your plan for one build. Keep it to yourself. Review the idea, model and target before choosing **Start one public build**.

The connector disconnects after one run. Only you can see progress. The saved prototype, reported usage and builder name are public. Leave out secrets. You can press Ctrl+C in the terminal to stop. Codex returns the whole file in one answer. Claude Code can work on a temporary file. A failed answer does not trigger another paid attempt automatically.

Tokens already used still count. Your target can be exceeded by a large amount when the first usage reading arrives at the end. [Play two local examples](https://opentoken2.vercel.app/example) that targeted 20,000 and reported 21,650 and 98,155 tokens, including cached input. Your provider sets the actual rates.

## Check the connector before you start

Read [the connector](workspace.mjs), [startup task](.vscode/tasks.json) and [dependencies](package.json). The terminal download and this branch use the same connector. On macOS or Linux, run the following from this checkout to compare the local copy with the current download. This step downloads and compares bytes without running either file.

```sh
curl --fail --silent --show-error https://opentoken2.vercel.app/workspace.mjs | cmp - workspace.mjs
```

A successful comparison prints nothing. If the files differ, check the branch and review the changes. Use Node 20 or newer to run `npm test` on macOS or Linux. The [test](workspace.test.mjs) supplies temporary local commands and a simulated server so you can check the path from pairing to a final usage receipt offline, without a login or model call.

## What runs here

The startup task launches the tool installed by this branch. OpenToken sends a project description, the last public version, a model and a token target. The tool can edit a temporary HTML file and check its JavaScript syntax. The connector sends that project's code, model, status and usage counts back to OpenToken. It does not upload provider login files, provider tokens or terminal logs. The site cannot run arbitrary terminal commands through the connector.

Keep the return link and workspace code private. They authorize a browser to use your plan. They expire in ten minutes and work once. OpenToken links last up to seven days. If you stop your Codespace, run `npm start` again when you resume. Use an OpenToken passkey to keep your profile across devices.

Press **Ctrl+C** to disconnect. Signing out of OpenToken disconnects the workspace. The official tool can stay signed in until you sign out of it or delete the Codespace. Keep this a dedicated, private workspace. Never share it or put passwords or keys in the repository. Only use a branch and startup task you trust.

GitHub's [Codespaces usage and billing](https://docs.github.com/en/billing/concepts/product-billing/github-codespaces) and your provider's subscription limits apply. Stop the Codespace when you're done to avoid idle compute use. Delete it when you no longer need its storage.
