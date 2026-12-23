# Architecture

AskAll is an AppKit app with SwiftUI views, written in Swift 6 mode with no third-party code. This
page is the map. [DESIGN.md](DESIGN.md) has the reasons behind it.

```mermaid
flowchart TD
  subgraph App [Sources/App]
    Prompt[PromptField] --> AppModel
    AppModel --> Thread[ThreadModel, one per card]
    Thread --> Card[CardView]
    Page[PageController, website cards]
  end
  subgraph Core [Sources/Core]
    Targeting
    Settings[SettingsStore]
    Engine[ProviderEngine]
    Builder[InvocationBuilder]
    Runner[RunningProcess]
    Parser[OutputParser]
    History[HistoryStore]
  end
  AppModel --> Targeting
  AppModel --> Settings
  AppModel --> History
  Thread --> Engine
  Engine --> Builder --> Runner --> Parser
  Parser -- ProviderEvent --> Thread
  Runner <--> Tool[claude, grok, codex, your command]
  Engine <--> Ollama[Ollama on this Mac]
```

## Two layers

| Folder | Holds | Rule |
|---|---|---|
| `Sources/Core` | Everything that can be decided without a window | No AppKit or SwiftUI. New behaviour comes with a test |
| `Sources/App` | Windows, views, keyboard, clipboard, web pages | As little logic as possible |

`Core` isn't a separate module. The app and the tests each compile it, so tests run without
starting the app.

## What happens to a prompt

1. `PromptField` hands the text to `AppModel`, which asks `Targeting` who it is for. An unknown
   `@name` stops here with a warning.
2. `AppModel` finds or creates a `ThreadModel` for each provider. If that card is still answering,
   the message waits in its queue.
3. The thread checks that the provider is **approved at that moment**, then makes a `Turn` and
   gives it to `ProviderEngine.run`, which returns a stream of `ProviderEvent`.
4. For a command, `InvocationBuilder` makes an `Invocation`: the program, an argument array, what
   goes to standard input, and a small environment. `RunningProcess` runs it, and the provider's
   `OutputParser` turns its output into events. Ollama is asked over HTTP instead.
5. The thread collects text in short batches and `MarkdownView` draws it as native text.
6. `HistoryStore` saves the conversation.

A website card skips steps 3 to 6. `PageController` opens the address in a web view, and the app never
looks inside the page.

## Files

### Core

| File | Purpose |
|---|---|
| `Branding.swift` | The product name in code, and where the app keeps files (`AppPaths`) |
| `Settings.swift`, `SettingsSchema.swift` | The settings format: strict reading, checks, and its JSON schema |
| `SettingsStore.swift` | Loads, watches and saves settings. Keeps the last good version and the approvals |
| `Approval.swift` | What needs permission, and the fingerprint that ties a permission to exact content |
| `Targeting.swift` | `@name` at the start of a prompt |
| `ToolLocator.swift` | Finds tools without the shell's `PATH` |
| `Invocation.swift` | The exact command for each provider |
| `ProcessRunner.swift` | Starts, streams and stops a process group |
| `StreamParsers.swift` | One parser for each tool's output format |
| `ProviderEngine.swift` | Runs a turn, and asks tools whether they are ready |
| `ProviderFailure.swift` | Turns errors into a message and a next step |
| `Conversation.swift` | Messages, Markdown export, saved history |
| `Handoff.swift` | "Continue in app" and signing in |
| `Markdown.swift` | Markdown as plain data. No HTML |
| `Shortcut.swift` | Keyboard shortcuts as text |

### App

| File | Purpose |
|---|---|
| `Main.swift` | App start, menu bar icon, `askall://` links |
| `AppModel.swift` | The state behind the panel |
| `ThreadModel.swift` | The state of one card |
| `PanelController.swift` | The floating window: showing, hiding, size, position |
| `PanelView.swift`, `PromptField.swift`, `CardView.swift`, `MarkdownView.swift` | What is inside it |
| `PageController.swift` | Website cards |
| `SettingsView.swift` | Settings, first setup, the editor for custom providers |
| `HotKey.swift` | The global shortcut |
| `Theme.swift` | Colours, glass, the prism, shared controls |
| `Screenshots.swift`, `SelfTest.swift` | Debug builds only. See [CONTRIBUTING.md](../CONTRIBUTING.md#check-your-work) |

## Rules that keep it safe

A change that breaks one of these needs a very good reason, and its own discussion first.

- Prompts are never part of a shell string.
- Nothing the user configured runs before they have seen and allowed exactly that.
- Provider tools run without tools, file access or personal instructions, in an empty folder.
- API keys in the user's environment are not passed on.
- The app never types into, clicks in, or reads a provider's website.
- Credential files are never opened. The app asks a tool for its status.
- Links into the app never send a prompt.
- Answers are text: no HTML, no scripts, no remote images.
