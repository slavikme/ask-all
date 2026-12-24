# Contributing

Thank you for helping. Bug reports, ideas, documentation and code are all welcome, and small
changes are the easiest to say yes to. For anything large, please open an issue first so nobody
builds the wrong thing.

Be kind: the [code of conduct](CODE_OF_CONDUCT.md) applies everywhere in this project. Report
security problems [privately](SECURITY.md).

- [Get started](#get-started)
- [Find your way around](#find-your-way-around)
- [Check your work](#check-your-work)
- [Add a provider](#add-a-provider)
- [Change the settings format](#change-the-settings-format)
- [Style](#style)
- [Open a pull request](#open-a-pull-request)
- [Make a release](#make-a-release)

## Get started

You need macOS 26 or later and Xcode 26 or later. There are no packages to fetch.

```bash
git clone https://github.com/slavikme/ask-all.git
```

```bash
cd ask-all && Scripts/test.sh
```

To work in Xcode, open `AskAll.xcodeproj` and run the AskAll scheme. The app lives in the menu bar
and has no Dock icon.

A run from Xcode uses your own settings in `~/.config/ask-all`. To keep them apart, set the
environment variable `ASKALL_HOME` to an empty folder in the scheme (Product › Scheme › Edit
Scheme › Run › Arguments), without saving that change to the project.

The Xcode project is generated from `project.yml` by
[XcodeGen](https://github.com/yonaskolb/XcodeGen). You need it only when you add, move or remove
files, or change build settings. Edit `project.yml`, never the project itself, then run this and
commit both:

```bash
xcodegen generate
```

You don't need any provider's account. The tests and the self-test use stand-ins.

## Find your way around

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) follows a prompt through the code and says what each
file is for. [docs/DESIGN.md](docs/DESIGN.md) explains the decisions, including what the providers'
terms allow.

In short: `Sources/Core` decides, `Sources/App` shows.

## Check your work

| Command | What it does | When |
|---|---|---|
| `Scripts/test.sh` | Unit tests, with small scripts standing in for provider tools | Always |
| `Scripts/self-test.sh` | Opens the real panel for about 15 seconds and operates it with keyboard and mouse events. Don't type meanwhile | Changes to the panel, keyboard, focus or scrolling |
| `Scripts/screenshots.sh` | Draws every screen in light and dark into `docs/screenshots`, with made-up content | Visible changes |
| `Scripts/screenshots.sh build/shots` | The same, into a folder git ignores | While you are designing |
| `Scripts/test.sh live` | Also sends two short prompts with **your** Claude login | Changes to how Claude is run |
| `Scripts/install.sh` | Builds the Release app into `~/Applications` | To use your version |
| `Scripts/make-dmg.sh` | Builds the disk image | Changes to the installer window |

Warnings are errors. Logs are in `build/logs`. GitHub runs the tests and builds the disk image for
every pull request. The self-test needs a screen, so please run that one yourself.

### Write a test

Tests use [Swift Testing](https://developer.apple.com/documentation/testing). `Tests/Support.swift`
has helpers for temporary folders and fake tools.

- Parsers: feed them output recorded from the real tool, cut to what matters, with names, IDs and
  account details replaced.
- The runner and engine: use a fake tool, which is a small shell script.
- A bug fix: first write the test that fails.

A new test suite must also be added to `groups` in `Scripts/test.sh`, or the script won't run it.

## Add a provider

**You may not need code.** Any command or website can be added in Settings, and Ollama models need
only a name. See [Add your own](README.md#add-your-own).

Built-in support makes sense when a tool streams a structured format, can resume a conversation, or
needs particular options to be safe. Before starting, please check that:

- the provider has an **official** command-line tool or local API,
- its terms allow a person to use it this way with their own login, and
- tools, file access and personal instructions can be turned off.

Driving a website by program is not accepted, whatever the provider.

Then follow the compiler. Adding a case to `ProviderKind` in `Settings.swift` makes most places that
need a decision fail to build:

| File in `Sources/Core` | Decide |
|---|---|
| `Settings.swift` | The tool's name, which settings it accepts, the default entry and its colour |
| `SettingsSchema.swift` | The same settings, for editors |
| `Invocation.swift` | The exact arguments, with everything but chatting turned off, and the prompt on standard input |
| `StreamParsers.swift` | A parser from its output to `ProviderEvent` |
| `ProviderEngine.swift` | Which parser to use, and how to ask whether it is installed and signed in |
| `ProviderFailure.swift` | How to install it, and what its common errors mean |
| `Handoff.swift` | How to continue the conversation outside AskAll |
| `Approval.swift` | What needs the user's permission. When in doubt, all of it |

`SettingsView.swift` in `Sources/App` needs a few words for the settings window.

A few places have a `default` that the compiler won't point out: the parser and the status check in
`ProviderEngine.swift`, signing in at the end of `Handoff.swift`, the checks in `Settings.swift`, and
the model field in `SettingsView.swift`. Search for `default:` to find them.

Add tests for the arguments, the parser (an answer, an error, being signed out, a cut-off answer)
and the hand-off. Then add a row to the tables in the README and in `docs/DESIGN.md`, with the date
you read the terms. Use a colour and an initial instead of the provider's logo.

## Change the settings format

People edit `settings.json` by hand, so:

- Every key must be in `Settings.swift` **and** `SettingsSchema.swift`. Unknown keys are errors.
- New keys need a default, so that older files keep working.
- Anything that changes what runs, or where text goes, must be part of the fingerprint in
  `Approval.swift`.

## Style

- Follow the code around you: four spaces, short functions, lines up to about 150 characters.
- Prefer less code. Remove what nothing uses.
- Comments say why, not what.
- No new dependencies. Apple's frameworks have been enough so far.
- Text in the app is plain and short. An error says what to do next.
- Everything works with the keyboard and with VoiceOver, respects Reduce Motion, and reads well in
  light and dark. Right-to-left languages count too.
- Never put personal data, tokens or real conversations in code, tests or pictures.

## Open a pull request

1. Fork the repository and make a branch from `main`.
2. Keep it to one subject. Separate cleanups are welcome separately.
3. Write commit messages that say what changes for people, such as "Keep the prompt when a provider
   fails".
4. Add a line under "Unreleased" in [CHANGELOG.md](CHANGELOG.md) if people will notice.
5. Fill in the template and say how you checked it. Attach a picture for visible changes.

Commits are public, including the e-mail address in them. GitHub can
[keep yours private](https://docs.github.com/en/account-and-profile/how-tos/email-preferences/setting-your-commit-email-address).

By contributing, you agree that your work is published under the [MIT license](LICENSE).

## Make a release

For maintainers.

1. Set `MARKETING_VERSION` in `project.yml`, raise `CURRENT_PROJECT_VERSION`, and run
   `xcodegen generate`.
2. In `CHANGELOG.md`, move "Unreleased" under the new version and date.
3. Run `Scripts/test.sh` and `Scripts/self-test.sh`, then build the signed and notarized disk image:
   `SIGN_IDENTITY="Developer ID Application" NOTARY_PROFILE=notary Scripts/make-dmg.sh`.
4. Open the disk image, look at its window, and start the app from it.
5. Commit, tag `v` and the version, and push both.
6. Make a GitHub release from the tag and attach `build/AskAll-<version>.dmg` and its `.sha256`.

Step 3 needs a paid Apple developer account, a Developer ID Application certificate, and a login saved
once with `xcrun notarytool store-credentials notary`. The certificate shows its owner's name to anyone
who looks. Without these settings the image is signed ad-hoc, and macOS stops the first launch.

The disk image's window is made by the three files in `Scripts/dmg`: `background.swift` draws the
picture, and `layout.py` writes the `.DS_Store` that holds the window's size and the icons' places,
with an alias made by `alias.c`. If you move an icon, change it in both the picture and the layout.
