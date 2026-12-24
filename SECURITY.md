# Security

## Report a problem

Please don't open a public issue. Use
[Report a vulnerability](https://github.com/slavikme/ask-all/security/advisories/new) on the
Security tab, which only the maintainer can read. Say what you did, what happened, and which
version and macOS you use. Leave out real conversations and tokens.

AskAll is a spare-time project. Expect a first answer within about a week. Fixes go into the
newest version only.

## What counts

AskAll runs command-line tools and shows text written by AI models, so these matter most:

- Running a command, a replaced tool or a custom address that the user hasn't seen and allowed
- A prompt, an answer or an `askall://` link that makes something run or send
- A provider getting file access, tools, or another provider's private instructions
- Answers that run scripts or load remote content
- Another user of the Mac reading saved chats

How the app guards against each one is in [docs/DESIGN.md](docs/DESIGN.md#safety).

Problems in Claude Code, Codex, Grok Build, Ollama or a provider's website belong with their
makers.

## Check a download

Releases from 1.0.1 on are signed with a Developer ID and notarized by Apple. macOS checks this when you
open the app, and you can check it yourself:

```bash
spctl --assess --type execute --verbose /Applications/AskAll.app
```

Every release also has a `.sha256` file. With both files in the same folder:

```bash
shasum -a 256 -c AskAll-*.dmg.sha256
```

You can also [build the app yourself](README.md#build-it-yourself).
