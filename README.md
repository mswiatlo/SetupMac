# SetupMac

Resumable setup for a new Mac. It checks which steps are already done and walks through
the missing ones one at a time. You can re-run it at any time: finished steps are skipped.

## New Mac

```bash
curl -fsSL https://raw.githubusercontent.com/mswiatlo/SetupMac/main/bootstrap.zsh | zsh
```

This installs the Xcode Command Line Tools, clones this repo to `~/Code/SetupMac`, and starts `setup.zsh`.

## Usage

```bash
./setup.zsh              # status table, then walk through missing steps (Enter = run, s = skip, q = quit)
./setup.zsh --status     # status table only
./setup.zsh --step vim   # run one step, even if it's already done
./setup.zsh --reset mailsort   # forget a manually-confirmed step
./setup.zsh --list
./setup.zsh --export-settings          # save this Mac's Stats + Homerow settings into the dotfiles
./setup.zsh --export-settings homerow  # just one app
```

## What it does

| Phase | Steps |
|---|---|
| Foundations | Xcode CLT · Homebrew · Claude app + Claude Code · App Store sign-in |
| Installs | `brew bundle` of the [Brewfile](Brewfile) · MacTeX (latest) + `tlmgr update` · Teams/OneNote/Word/Excel/PowerPoint via Company Portal |
| Shell & dotfiles | SSH key + `~/.ssh/config` defaults · `chezmoi init --apply` · key on GitHub / gitlab.cern.ch / gitlab.triumf.ca · key on uchicago and isabel2 · tmux plugins · Vim plugins · iTerm2 profiles |
| Python & ROOT | pyenv Python 3 · venv / pyenv-virtualenv / ROOT / PyROOT test |
| System preferences | en_CA + 24-hour clock + metric · Greek keyboard |
| Accounts & apps (manual) | Mail accounts · Mail sort order · Safari Vimari · VS Code Settings Sync · CERN eduVPN · Stats & Homerow settings · app sign-ins (incl. Microsoft apps with the TRIUMF account) · Homerow/Stats permissions · widgets |

Manual steps open the right app or settings pane and wait for you; ones the script can't
detect are remembered in `~/.local/state/setupmac/done`.

## Notes

- **Already-installed apps:** if an app is in `/Applications` but wasn't installed by Homebrew,
  the script tries `brew install --cask --adopt`; if that fails it leaves the app alone. App Store
  entries count as done when an app with the same bundle ID is present. `brew bundle` runs with
  `--no-upgrade`; run `brew upgrade` yourself when you want updates.
- **Claude:** Claude Code is installed with Anthropic's native installer (`curl -fsSL https://claude.ai/install.sh | bash`),
  which keeps itself updated. The desktop app comes from Homebrew; if that download fails, the script opens
  claude.ai/download and waits while you drag the app into Applications.
- **SSH:** the script appends a marked block to `~/.ssh/config` (Keychain/agent defaults and
  port 7999 for gitlab.cern.ch) and adds `Include ~/.ssh/config.d/*` at the top. Hosts you use
  everywhere (uchicago, isabel2) live in the dotfiles as `~/.ssh/config.d/hosts`; private ones
  (e.g. alma9) stay in `~/.ssh/config`. The `hostkeys` step puts your key on each remote machine:
  `ssh-copy-id` for isabel2 (needs the TRIUMF VPN off-site), and the af.uchicago.edu profile page
  for uchicago.
- **iTerm2:** both profiles (Default and the Option-\` Hotkey Window) live in the dotfiles at
  `~/.config/iterm2/profiles.json` and are installed as iTerm2 Dynamic Profiles.
- **PyROOT** comes with Homebrew's `root`, so it imports with Homebrew's Python, not pyenv's.
- **Stats & Homerow settings:** saved in the dotfiles at `~/.config/stats/eu.exelban.Stats.plist` and
  `~/.config/homerow/com.superultra.Homerow.plist`, and merged into each app's preferences by the
  `stats` and `homerow` steps. Machine-specific entries (install IDs, counters, timestamps, versions,
  window/menu-bar positions, updater state) are left out. Homerow's license isn't in its settings, so
  enter it again on a new Mac. After changing settings, run `./setup.zsh --export-settings` and
  commit the dotfiles.
