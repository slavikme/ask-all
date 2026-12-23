# AskAll: plan

A Spotlight-style prompt for macOS. One key opens it, one prompt goes to every AI
provider you have switched on, and the answers stream side by side.

"AskAll" is a working name. Changing it means editing three build settings in
`project.yml`, and `Sources/Core/Branding.swift` for the settings folder.

## What decided the design

### Provider terms (read 2026-12-23)

| Provider | Driving its website from an app | Its official command-line tool |
|---|---|---|
| Anthropic | Consumer Terms (effective 2025-10-08) §3 bars access "through automated or non-human means" without an API key or explicit permission, and bars scraping. | The Claude Code legal page allows a person to sign in to the unmodified `claude` with their own subscription. It bars products that offer Claude.ai login or handle its credentials. A personal local launcher is not addressed by name. |
| OpenAI | Terms of Use (effective 2026-01-01), "What you cannot do", bars programmatic extraction of data or output. | `codex exec` with a saved ChatGPT sign-in is documented. API keys are recommended for CI. |
| xAI (SpaceXSI) | Acceptable Use Policy (effective 2026-08-14) bars using bots to access the service, scraping output, and "unauthorized" automated means. | Grok Build documents headless use "in scripts or bots". Neither legal page mentions the tool, and the docs suggest an API key for CI. |
| Ollama | Not applicable | Runs locally over its own HTTP API. |

This is a reading of the pages, not legal advice.

**Consequence:** the app never types into, clicks in, or reads from a provider's
website. The original idea of driving embedded sites is dropped, not hidden behind a
switch.

### Routes

| Provider | Route | "Continue in app" |
|---|---|---|
| Claude | `claude -p`, prompt on stdin | `claude --desktop --resume <id>`: the **same conversation**, in Claude's Code tab |
| Grok | `grok --prompt-file /dev/stdin` | `grok --resume <id>` in Terminal: the **same conversation** |
| ChatGPT, Codex installed | `codex exec -`, prompt on stdin | `codex resume <id>` in Terminal: the **same conversation** |
| ChatGPT, no Codex | chatgpt.com shown in the card. The first prompt is passed in the address and the user operates the page from there. | Opens the page's current address in the default browser |
| Llama (Ollama) | `POST /api/chat` on 127.0.0.1 | `ollama run <model>` in Terminal: a **new chat**, with the conversation copied to paste |
| Custom | a command, or a web page to show | Optional link template, otherwise unavailable |

Each card says in words which of these its button does.

## Safety

- **Tools off.** Claude: `--safe-mode --tools "" --strict-mcp-config --permission-mode
  dontAsk`. Confirmed: its start event lists no tools and no MCP servers. Grok: an
  allowlist holding only its to-do tool (an allowlist that matches nothing would leave
  every tool on), a deny list, deny rules, and the read-only sandbox. Codex: read-only
  sandbox, user config and rules ignored.
- **No private context.** Grok reads `~/.claude/CLAUDE.md` by default, which would send
  one provider's private instructions to another. It is switched off by environment
  variables.
- Commands run from an empty folder with a small, fixed environment. API keys in the
  user's environment are not passed on, so a stray key can't change who is billed.
- The prompt goes through stdin. Arguments are an array, never a shell string.
- Each command runs in its own process group: Stop sends SIGTERM, then SIGKILL.
- **Approval.** Custom commands, replaced executables, extra arguments, extra
  environment, and non-default web or Ollama addresses do nothing until the user has
  seen exactly what will run and allowed it. Approval is a hash kept outside the
  settings file, so an imported file can't approve itself, and any edit revokes it.
- Answers are untrusted: Markdown becomes native text. There is no HTML or script,
  images are never loaded, and only http, https and mailto links open.
- `askall://ask?prompt=…` fills the box in but never sends, since any web page can
  open a link.
- The app never reads the tools' credential files. It asks each tool for its status.

## Settings and data

Everything is under `~/.config/ask-all/`:

| File | Purpose |
|---|---|
| `settings.json`, `settings.schema.json` | Settings, reloaded live. Unknown keys are errors, so a typo is never silently ignored. |
| `last-good-settings.json` | Used when an edit is invalid |
| `state.json` | Setup finished, approvals |
| `history/` | One JSON file per conversation, readable by the owner only |
| `workspace/` | The empty folder commands run in |

History is on by default (last 50), visible in the panel, clearable, and can be turned
off. The tools keep their own history either way, and the app says so.

While the settings file is invalid the settings window won't overwrite it.

## Interface

- **Panel:** a non-activating `NSPanel`, so the current app keeps its place. It joins
  all Spaces, including full-screen ones. Enter sends, Shift-Enter adds a line, Esc
  hides. Answers keep streaming while it is hidden.
- **Look:** three pieces of Liquid Glass: the prompt bar, a shelf with providers and
  tools, and a tray for the answers. The bar never moves. Cards are nearly opaque, since
  glass is for controls and answers have to be readable. Light runs around the bar while
  answers arrive, unless Reduce Motion is on.
- **Main input:** asks everyone, or follows up with everyone once cards exist. `@grok`
  at the start targets one provider. An unknown name warns before anything is sent.
- **Cards:** 420 pt wide, scrolled by trackpad or by dragging a header.
- **Shortcut:** Carbon `RegisterEventHotKey`, which needs no permission. Default ⌥⇧Space:
  ⌥Space is commonly taken by AI apps, and ⌃Space and ⌃⌥Space switch input sources.
  System shortcuts and exclusive registrations by other apps are detected and reported.
- Reopening after 10 quiet minutes starts a new chat; the old one is in history.

Extras: history, prompt recall with ↑, Stop and Retry on each card, copying all answers
as Markdown, starting Ollama from its card, and right-to-left text.

## Structure

- `Sources/Core`: no UI. Settings, targeting, invocations, stream parsers, process
  runner, engines, Markdown parser, history, handoff. Fully unit tested.
- `Sources/App`: AppKit shell and SwiftUI views.
- `Tests`: fake tools are small shell scripts that replay recorded output.
- XcodeGen project, Swift 6 mode, macOS 26 or later, no third-party packages.

## Order of work

1. Core and its tests  2. Panel, cards, settings, setup  3. Rendered screenshots, light
and dark  4. Release build, install, URL scheme  5. Real providers  6. AI key  7. README
