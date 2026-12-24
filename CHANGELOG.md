# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.1] - 2026-12-24

### Changed

- Signed with a Developer ID and notarized by Apple, so macOS opens the app without a warning

## [1.0.0] - 2026-12-23

First public version.

### Added

- A Liquid Glass prompt that opens over any app with one shortcut
- One prompt to every enabled provider, with answers streaming side by side
- Claude, ChatGPT (as its website, or through Codex), Grok, and local models through Ollama
- Custom providers: any command or website, allowed only after you have seen what will run
- `@name` to ask one provider, follow-ups to everyone or to one card, stop and retry
- "Continue in app", which picks the conversation up in the provider's own app or Terminal
- History, prompt recall, copying all answers as Markdown, right-to-left text
- `askall://` links for launchers and keyboard tools
- A plain JSON settings file with a schema, reloaded live
- A disk image for Apple silicon and Intel

[Unreleased]: https://github.com/slavikme/ask-all/compare/v1.0.1...HEAD
[1.0.1]: https://github.com/slavikme/ask-all/releases/tag/v1.0.1
[1.0.0]: https://github.com/slavikme/ask-all/releases/tag/v1.0.0
