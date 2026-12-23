<div align="center">
  <img src="Resources/Assets.xcassets/AppIcon.appiconset/icon-256@1x.png" width="128" height="128" alt="">
  <h1>AskAll</h1>
  <p><b>One question, every AI.</b><br>
  Press a key, type a question, and the answers stream in side by side.</p>

  <a href="https://github.com/slavikme/ask-all/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/slavikme/ask-all/ci.yml?branch=main&label=tests&logo=github"></a>
  <a href="https://github.com/slavikme/ask-all/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/slavikme/ask-all?color=4C9DFF"></a>
  <a href="https://github.com/slavikme/ask-all/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/slavikme/ask-all/total?color=4CD4A9"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/github/license/slavikme/ask-all?color=A66BFF"></a>
  <br>
  <a href="#install"><img alt="macOS 26 or later" src="https://img.shields.io/badge/macOS-26%2B-black?logo=apple"></a>
  <a href="#install"><img alt="Apple silicon and Intel" src="https://img.shields.io/badge/Mac-Apple%20silicon%20%7C%20Intel-555"></a>
  <a href="docs/ARCHITECTURE.md"><img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white"></a>
  <a href="docs/ARCHITECTURE.md"><img alt="No dependencies" src="https://img.shields.io/badge/dependencies-none-4CD4A9"></a>
  <a href="#the-first-launch"><img alt="Not notarized yet" src="https://img.shields.io/badge/notarized-not%20yet-FFB347"></a>
  <br>
  <a href="https://github.com/slavikme/ask-all/issues"><img alt="Open issues" src="https://img.shields.io/github/issues/slavikme/ask-all"></a>
  <a href="https://github.com/slavikme/ask-all/commits/main"><img alt="Last commit" src="https://img.shields.io/github/last-commit/slavikme/ask-all"></a>
  <a href="CONTRIBUTING.md"><img alt="Pull requests welcome" src="https://img.shields.io/badge/pull%20requests-welcome-4CD4A9"></a>

  <p><a href="https://github.com/slavikme/ask-all/releases/latest"><b>Download</b></a> · <a href="#use">Use</a> · <a href="#providers">Providers</a> · <a href="#settings-file">Settings</a> · <a href="#privacy">Privacy</a> · <a href="CONTRIBUTING.md">Contribute</a></p>
</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/04-answers-dark.png">
  <img src="docs/screenshots/04-answers-light.png" alt="Three providers answering the same question side by side" width="100%">
</picture>

AskAll uses the AI tools and logins already on your Mac. There are no API keys to paste, and it
never sees a password. Follow up with everyone or with one, or carry the chat on in the provider's
own app.

## A quick tour

The pictures show the real app with example content. The answers were written for the demo and don't come from
the services named.

### A prompt over any app

One shortcut opens it wherever you are, and Esc puts you back where you were.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/01-prompt-dark.png">
  <img src="docs/screenshots/01-prompt-light.png" alt="The empty prompt bar with the enabled providers below it" width="100%">
</picture>

### Ask everyone, or just some

Start with `@name` to pick who answers. Tab completes the name.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/02-mention-dark.png">
  <img src="docs/screenshots/02-mention-light.png" alt="A prompt that starts with @claude @grok" width="100%">
</picture>

### Every answer in its own card

Cards stream at the same time. Reply to one, stop one, retry one, or type in the main bar to follow
up with all of them. Hebrew, Arabic and other right-to-left text just works.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/06-many-hebrew-dark.png">
  <img src="docs/screenshots/06-many-hebrew-light.png" alt="A row of answers, some of them in Hebrew" width="100%">
</picture>

### Problems that say what to do

If a provider is signed out, not running or out of quota, only its card is affected, and the card
says what to do.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/05-failures-dark.png">
  <img src="docs/screenshots/05-failures-light.png" alt="Cards that explain what is wrong and offer a button to fix it" width="100%">
</picture>

### More

<table>
<tr>
<td width="50%"><picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/07-history-dark.png">
  <img src="docs/screenshots/07-history-light.png" alt="Earlier conversations" width="100%">
</picture><br><b>History.</b> Pick up any earlier chat.</td>
<td width="50%"><picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/08-setup-dark.png">
  <img src="docs/screenshots/08-setup-light.png" alt="The first-launch window" width="100%">
</picture><br><b>Setup.</b> Finds your tools and logins on first launch.</td>
</tr>
<tr>
<td><picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/09-settings-providers-dark.png">
  <img src="docs/screenshots/09-settings-providers-light.png" alt="The provider settings" width="100%">
</picture><br><b>Providers.</b> Switch, reorder and tune them.</td>
<td><picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/10-settings-approval-dark.png">
  <img src="docs/screenshots/10-settings-approval-light.png" alt="A custom command waiting for permission" width="100%">
</picture><br><b>Permission.</b> A custom command shows exactly what will run, and does nothing until you allow it.</td>
</tr>
</table>

## Install

Needs macOS 26 or later, on Apple silicon or Intel.

1. Download the `.dmg` from the [latest release](https://github.com/slavikme/ask-all/releases/latest).
2. Open it and drag AskAll into Applications.
3. Allow the first launch, as described next.

### The first launch

Releases are not notarized by Apple yet, because that needs a paid developer account. So macOS stops
the first launch and says it can't check the app. To allow it:

1. Open AskAll once and close the message with **Done**.
2. Go to **System Settings › Privacy & Security**, scroll down, and choose **Open Anyway**.

This is needed once for each version. Leave Gatekeeper itself switched on. If you prefer not to
trust a download, compare its [checksum](SECURITY.md#check-a-download) or build the app yourself.

### Build it yourself

With Xcode 26 or later, this builds the app and puts it in `~/Applications`. An app built on your own
Mac opens without the extra steps.

```bash
git clone https://github.com/slavikme/ask-all.git && cd ask-all && Scripts/install.sh
```

The build is signed ad-hoc. To use your own certificate, set `SIGN_IDENTITY`:

```bash
SIGN_IDENTITY="Apple Development" Scripts/install.sh
```

### Remove it

Quit AskAll from its menu bar icon and move it to the Trash. Settings and saved chats are in
`~/.config/ask-all`; delete that folder too if you don't want to keep them.

## Use

The first launch asks which providers to use and which shortcut opens the prompt. After that, AskAll
waits in the menu bar.

| Key | Does |
|---|---|
| ⌥⇧Space (changeable) | Opens or hides the prompt |
| Return, ⇧Return | Sends, adds a line |
| `@grok …` | Asks only that provider. Tab completes the name; clicking a name does the same |
| ↑ in an empty prompt | Brings back earlier prompts |
| ⌘1 to ⌘9, ⌘0 | Goes to a card's reply box, or back to the main prompt |
| ⌘. | Stops all answers |
| ⌘N, ⌘Y, ⌘, | New chat, history, settings |
| ⇧⌘C | Copies all answers as Markdown |
| Esc | Closes. Answers keep arriving in the background |

Scroll sideways, or drag a card by its header, to move along the row.

### Links

Any launcher or keyboard tool can open these:

| Link | Does |
|---|---|
| `askall://toggle` | Opens or hides the prompt |
| `askall://show`, `askall://hide` | One or the other |
| `askall://ask?prompt=…` | Fills in the prompt. It never sends, because any web page can open a link |
| `askall://settings` | Opens settings |

## Providers

You need at least one of these. AskAll finds what you have.

| Provider | How it is asked | "Continue in app" | Tested with the real service |
|---|---|---|---|
| Claude | [Claude Code](https://claude.com/code) (`claude`), with your sign-in | Same conversation, in the Claude app's Code tab | Yes |
| ChatGPT | Its website, in the card. You use it yourself | The page's address, in your browser | Not yet |
| ChatGPT (Codex) | [Codex](https://developers.openai.com/codex) (`codex`), off until you turn it on | Same conversation, in Terminal | Not yet |
| Grok | Grok Build (`grok`), with your sign-in | Same conversation, in Terminal | Not yet |
| Llama and other local models | [Ollama](https://ollama.com), on this Mac | New chat in Terminal, with this one copied to paste | Not yet |

"Not yet" means the automated tests pass with a stand-in for the tool, but nobody has reported on the
real one. If you use it, [tell us how it went](https://github.com/slavikme/ask-all/issues/new/choose).

The command-line tools run with their tools and file access turned off, without your
personal instructions, from an empty folder.

### Why ChatGPT is a web page

OpenAI's terms rule out extracting output from its website by program, and Anthropic's and
xAI's have similar rules. So AskAll never types into, clicks in, or reads a provider's
website. For ChatGPT it puts your first message in the page's address, and you take it from
there. OpenAI doesn't document that address format, so it may stop working. Some sign-in
methods, Google's included, refuse embedded pages; use "Open in browser" then.

For ChatGPT answers in a normal card, install Codex, sign in with `codex login`, and turn on
"ChatGPT (Codex)". What the terms say, with dates, is in [docs/DESIGN.md](docs/DESIGN.md).

### Add your own

In Settings, choose Add, then a command or a website. A command gets your message where you
write `{prompt}`, or on standard input if you don't, and whatever it prints becomes the
answer. No shell is involved, so quotes and symbols in a message are harmless.

Commands, replaced tools and custom addresses do nothing until you have seen exactly what
will run and allowed it. Any later edit asks again.

## Settings file

`~/.config/ask-all/settings.json` is plain JSON with a schema beside it, and changes apply
when you save. A mistake never breaks the app: it keeps your last good settings and tells
you what is wrong.

```json
{
  "$schema": "./settings.schema.json",
  "version": 1,
  "shortcut": "option+shift+space",
  "newChatAfterMinutes": 10,
  "cardWidth": 420,
  "history": { "enabled": true, "maxConversations": 50 },
  "providers": [
    { "id": "claude", "name": "Claude", "kind": "claude", "enabled": true, "model": "sonnet" },
    {
      "id": "mistral", "name": "Mistral", "kind": "ollama", "enabled": true,
      "color": "#E2832B", "model": "mistral"
    },
    {
      "id": "script", "name": "My Script", "kind": "command", "enabled": true,
      "executable": "~/bin/ask", "arguments": ["--once", "{prompt}"]
    },
    {
      "id": "site", "name": "A Website", "kind": "page", "enabled": true,
      "url": "https://example.com/?q={prompt}"
    }
  ]
}
```

Cards follow the order of `providers`. Every field is explained in `settings.schema.json`.

## Privacy

- Chats are saved in `~/.config/ask-all/history`, readable only by you. You can clear them
  or turn saving off in Settings. The providers' tools keep their own history as well.
- Answers are shown as text. Scripts never run and images are never loaded.
- There is no account, no analytics and no update check. The app contacts nobody except the
  providers you ask.

What a provider does with your messages is up to its own terms. Each one you ask gets your prompt.

## Questions

**The shortcut does nothing.** Another app may own it. Choose a different one in Settings.

**A tool is installed, but the card says it isn't.** AskAll looks in the usual folders, not in your
shell's settings. Put the tool's full path in `executable` for that provider in the
[settings file](#settings-file).

**Does it cost anything?** AskAll is free. Each question counts towards your plan with every provider
you ask.

**Can I use API keys?** Not directly, on purpose. A custom command can call any API you like.

## Contribute

Bug reports, ideas and code are welcome.

| Read | For |
|---|---|
| [CONTRIBUTING.md](CONTRIBUTING.md) | Setting up, testing, adding a provider, opening a pull request |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | How the code is put together |
| [docs/DESIGN.md](docs/DESIGN.md) | Why it works this way, including the providers' terms |
| [SECURITY.md](SECURITY.md) | Reporting a security problem privately |
| [CHANGELOG.md](CHANGELOG.md) | What changed in each version |

To give your own version another name, edit the three `APP_…` lines in `project.yml` and run
`xcodegen generate`. The settings folder's name is in `Sources/Core/Branding.swift`.

### Why it isn't in the App Store

The App Store requires the sandbox, which stops an app from running tools such as `claude`,
`grok` and `codex` with your existing logins. A store version would lose those, custom
commands, starting Ollama, and "Continue in Terminal". It could keep the website cards,
Ollama when it is already running, and providers reached with an API key, which this app
avoids on purpose.

## License

[MIT](LICENSE). AskAll is an independent project. It is not made by, endorsed by or connected to
Anthropic, OpenAI, xAI, Meta, Ollama or Apple. Their names belong to them and are used only to say
which services AskAll works with.
