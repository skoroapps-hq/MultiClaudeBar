<img src="icon/AppIcon-1024.png" alt="" width="128" align="right">

# MultiClaudeBar

A tiny macOS menu bar app that shows your **Claude Code 5-hour and 7-day limit usage for every account** you have signed in on this Mac.

If you juggle several Claude accounts with `CLAUDE_CONFIG_DIR` (one for work, one personal, one for a client…), MultiClaudeBar finds them all and shows them side by side.

![Menu bar icon: normal, filling up, over 80%](docs/icon-states.png)

<img src="docs/popup.png" alt="MultiClaudeBar popup with three accounts" width="400">

## What it shows

- **Menu bar icon:** a spark with two small bars. The left bar is the *average* 5-hour usage across your accounts and the right bar the average 7-day usage. The icon turns red when either average reaches 80%.
- **Click it** for a popup with one section per account: name, plan, email, 5h and 7d bars with percentages, and time until each limit resets.
- Refreshes every 3 minutes and each time you open the popup. Includes a "Launch at login" option.

## How it finds accounts

Every folder in your home directory named `.claude` or `.claude-*` that holds a signed-in Claude Code account shows up automatically, labelled by its suffix (`.claude` → `main`, `.claude-work` → `work`). A typical setup:

```sh
alias claude='env CLAUDE_CONFIG_DIR="$HOME/.claude" claude'
alias claudeWork='env CLAUDE_CONFIG_DIR="$HOME/.claude-work" claude'
```

## How it works

- Claude Code stores each account's login in the macOS Keychain under `Claude Code-credentials-<first 8 hex chars of sha256(config dir path)>`. MultiClaudeBar reads it with the built-in `/usr/bin/security` tool, which Claude Code has already been granted access to, so there are usually no Keychain prompts.
- It asks `https://api.anthropic.com/api/oauth/usage` for each account's numbers. This is the same source Claude Code's `/usage` screen uses.
- **It only reads your login and never changes or refreshes it.** If an account hasn't been used for a few hours its token expires; MultiClaudeBar then tells you to run Claude Code with that account once, and keeps showing the last numbers it had.
- Nothing is sent anywhere except to Anthropic's API, and nothing is stored on disk.

> **Note:** the usage address is not officially documented by Anthropic and may change without notice. If it does, the popup will show an HTTP error until MultiClaudeBar is updated.

## Install

Requires macOS 14 or later.

### Homebrew

```sh
brew install skoroapps-hq/tap/multiclaudebar
```

### Download

Get `MultiClaudeBar-<version>.zip` from the [latest release](https://github.com/skoroapps-hq/MultiClaudeBar/releases/latest), unzip it, move `MultiClaudeBar.app` to your Applications folder and open it. The app is signed and notarized by Apple.

### Build from source

Needs the Xcode command line tools (`xcode-select --install`).

```sh
git clone https://github.com/skoroapps-hq/MultiClaudeBar.git
cd MultiClaudeBar
./build.sh
```

`build.sh` builds a universal app (Apple Silicon + Intel), installs it to `~/Applications/MultiClaudeBar.app` and launches it. Run it again after pulling updates.

To uninstall, quit MultiClaudeBar from its popup (power button) and delete `~/Applications/MultiClaudeBar.app`.

## Not affiliated

MultiClaudeBar is an independent project, not made or endorsed by Anthropic. "Claude" and "Claude Code" are trademarks of Anthropic.

## License

MIT, see [LICENSE](LICENSE).
