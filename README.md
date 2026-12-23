# AskAll

Ask every AI at once. Press a key, type a question, and the answers stream in side by
side. Follow up with everyone or with one, or carry the chat on in the provider's own app.

![Answers from several providers](docs/screenshots/04-answers-dark.png)

It uses the tools and logins already on your Mac. There are no API keys to paste, and the
app never sees a password.

## Build and install

Needs macOS 26 or later, Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) only
if you add files or change `project.yml` (then run `xcodegen generate`).

```bash
Scripts/install.sh
```

This builds the Release app and puts it in `~/Applications`. It is signed ad-hoc, which is
enough for the Mac that built it. To use your own certificate:

```bash
SIGN_IDENTITY="Apple Development" Scripts/install.sh
```

The first launch asks which providers to use and which shortcut opens the prompt.

## Use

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

| Provider | How it is asked | "Continue in app" |
|---|---|---|
| Claude | Claude Code (`claude`), with your sign-in | Same conversation, in the Claude app's Code tab |
| ChatGPT | Its website, in the card. You use it yourself | The page's address, in your browser |
| ChatGPT (Codex) | Codex (`codex`), off until you turn it on | Same conversation, in Terminal |
| Grok | Grok Build (`grok`), with your sign-in | Same conversation, in Terminal |
| Llama | Ollama, on this Mac | New chat in Terminal, with this one copied to paste |

The command-line tools run with their tools and file access turned off, without your
personal instructions, from an empty folder.

### Why ChatGPT is a web page

OpenAI's terms rule out extracting output from its website by program, and Anthropic's and
xAI's have similar rules. So AskAll never types into, clicks in, or reads a provider's
website. For ChatGPT it puts your first message in the page's address, and you take it from
there. OpenAI doesn't document that address format, so it may stop working. Some sign-in
methods, Google's included, refuse embedded pages; use "Open in browser" then.

For ChatGPT answers in a normal card, install Codex, sign in with `codex login`, and turn on
"ChatGPT (Codex)". What the terms say, with dates, is in [docs/PLAN.md](docs/PLAN.md).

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
- The app sends nothing anywhere itself, apart from asking the providers.

## Develop

| Command | Does |
|---|---|
| `Scripts/test.sh` | Runs the automated tests with fake providers |
| `Scripts/test.sh live` | Also sends two short prompts through your Claude login |
| `Scripts/self-test.sh` | Opens the real panel for some seconds and operates it. Don't type meanwhile |
| `Scripts/screenshots.sh` | Draws every screen into `docs/screenshots` |

`Sources/Core` has no interface code and holds everything that is unit tested. `Sources/App`
is the AppKit and SwiftUI app. Setting `ASKALL_HOME` to a folder keeps a test run away from
your real settings.

### Change the name

Edit the three `APP_…` lines in `project.yml` and run `xcodegen generate`. Text in the app
follows. The settings folder's name is in `Sources/Core/Branding.swift`.

## An App Store version

The App Store requires the sandbox, which stops an app from running tools such as `claude`,
`grok` and `codex` with your existing logins. A store version would lose those, custom
commands, starting Ollama, and "Continue in Terminal". It could keep the website cards,
Ollama when it is already running, and providers reached with an API key, which this app
avoids on purpose. Outside the store, giving it to other people needs a Developer ID
certificate and notarization.
