# Contributing to Peel

Thanks for helping. Peel is a small app with one job, so the bar for new features is high, but bug fixes, polish and better format support are always welcome.

## Before you start

- **Bugs**: [open an issue](https://github.com/oyanymous/Peel/issues/new/choose) with your macOS version, Peel version and, if you can, the file type that fails.
- **Features**: open an issue to discuss it first, before writing code. Peel follows a few design rules (see [docs/PLAN.md](docs/PLAN.md)): defaults that are right for most people, no dialogs during a conversion, and every feature also works from the Finder Quick Action.
- **Small fixes** (typos, obvious bugs): just send a pull request.

## Development setup

1. Install Xcode 26 or later, and `ffmpeg` from Homebrew (`brew install ffmpeg`) for debug builds and tests.
2. Open `Peel.xcodeproj` and run the **Peel** scheme.
3. To build a release (`scripts/install.sh`), build the bundled LGPL ffmpeg first: `brew install pkg-config nasm`, then `scripts/build-ffmpeg.sh`.
4. Run the tests: `cd PeelKit && swift test`.

Put conversion logic in `PeelKit`, where it can be tested, and keep the app target thin.

## Pull requests

- Branch from `main` and keep each pull request to one change.
- Add or update tests in `PeelKit/Tests` for behaviour changes.
- Make sure `swift test` passes and the app builds without warnings.
- Match the existing style: Swift 6 strict concurrency, SwiftUI with AppKit only where needed, SF Symbols and the system font.
- Follow [Conventional Commits](#commit-messages) for every commit and for the pull request title.
- Add a line under **Unreleased** in [CHANGELOG.md](CHANGELOG.md) for anything users will notice.

## Commit messages

Peel uses [Conventional Commits 1.0](https://www.conventionalcommits.org/en/v1.0.0/). CI checks every commit and every pull request title, and pull requests are squash-merged with their title as the commit message.

```
<type>(<optional scope>): <description>

<optional body: why the change was made>

<optional footer: BREAKING CHANGE: …, Fixes #12>
```

| Type | Use it for |
|---|---|
| `feat` | A new feature users will notice |
| `fix` | A bug fix |
| `perf` | A speed or memory improvement |
| `refactor` | Code changes that neither fix a bug nor add a feature |
| `test` | Adding or fixing tests |
| `docs` | Documentation only |
| `style` | Formatting, whitespace, no code change |
| `build` | The Xcode project, scripts, ffmpeg build, dependencies |
| `ci` | GitHub Actions |
| `chore` | Anything else that doesn't touch the app (for example `.gitignore`) |
| `revert` | Reverting an earlier commit |

Scopes are optional. Common ones are `app`, `kit` (PeelKit), `extension` (Quick Action), `ffmpeg` and `deps`.

- Write the description in the imperative mood, in lower case, with no full stop: `fix(kit): report progress for files without a duration`.
- Keep the header under 72 characters.
- Mark breaking changes with `!` after the type (`feat!: drop macOS 14`) or a `BREAKING CHANGE:` footer.

To have git check your messages before each commit, turn on the repo's hook once:

```bash
git config core.hooksPath .githooks
```

## Licensing

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
Do not add code or dependencies under the GPL: Peel's bundled ffmpeg must stay LGPL-only.

## Code of conduct

This project follows the [Code of Conduct](CODE_OF_CONDUCT.md). By taking part, you agree to follow it.
