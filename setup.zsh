#!/bin/zsh
# setup.zsh — resumable new-Mac setup.
#
# Every step has a check_<id> function (returns 0 when the step is already done) and a do_<id>
# function. The runner shows what's done, then walks through the missing steps one at a time.
#
#   ./setup.zsh                 walk through missing steps (Enter = run, s = skip, q = quit)
#   ./setup.zsh --status        just show the status table
#   ./setup.zsh --step <id>     run one step, even if it is already done
#   ./setup.zsh --reset <id>    forget a manually-confirmed step so it is asked again
#   ./setup.zsh --list          list step ids
#   ./setup.zsh --export-settings [app]  save this Mac's Stats/Homerow settings into the dotfiles

emulate -R zsh
setopt no_nomatch extended_glob

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_PATH=${0:A}
SCRIPT_DIR=${SCRIPT_PATH:h}
BREWFILE=$SCRIPT_DIR/Brewfile
STATE_DIR=${XDG_STATE_HOME:-$HOME/.local/state}/setupmac
STATE_FILE=$STATE_DIR/done

DOTFILES_REPO=https://github.com/mswiatlo/dotfiles.git
SSH_KEY=$HOME/.ssh/id_ed25519
SSH_CONFIG=$HOME/.ssh/config

ITERM_PLIST=$HOME/Library/Preferences/com.googlecode.iterm2.plist
ITERM_PROFILES_SRC=$HOME/.config/iterm2/profiles.json        # deployed by chezmoi
ITERM_DYNAMIC_DIR="$HOME/Library/Application Support/iTerm2/DynamicProfiles"
ITERM_DYNAMIC_FILE="$ITERM_DYNAMIC_DIR/setupmac-profiles.json"

# App settings kept in the dotfiles: step-id|preferences domain|app name
# (file: ~/.config/<step-id>/<domain>.plist, deployed by chezmoi)
APP_SETTINGS=(
  "stats|eu.exelban.Stats|Stats"
  "homerow|com.superultra.Homerow|Homerow"
)
ITERM_DEFAULT_GUID=05F2634C-C9F3-438D-80E7-D9D61E9DE240      # "Default"
ITERM_HOTKEY_GUID=10F3EE3E-F5F1-4F36-BEDC-B7436B9F8B43       # "Hotkey Window" (Option-`)

# host|port|ssh-keys page
GIT_HOSTS=(
  "github.com|22|https://github.com/settings/keys"
  "gitlab.cern.ch|7999|https://gitlab.cern.ch/-/user_settings/ssh_keys"
  "gitlab.triumf.ca|22|https://gitlab.triumf.ca/-/user_settings/ssh_keys"
)

# Remote machines (entries in ~/.ssh/config.d/hosts from the dotfiles):
# ssh alias|how the key gets there (copy = ssh-copy-id, web = paste on a page)|host or page|note
REMOTE_HOSTS=(
  "uchicago|web|https://af.uchicago.edu/|In your Analysis Facility profile, paste the key into the 'SSH public key' box and save; it can take a few minutes to work."
  "isabel2|copy|isabel2.triumf.ca|isabel2 is only reachable on-site or over the TRIUMF VPN."
)

MAIL_ACCOUNTS=(TRIUMF UBC CERN Gmail Gformal)
MS_APPS=("Microsoft Teams" "Microsoft OneNote" "Microsoft Word" "Microsoft Excel" "Microsoft PowerPoint")
SIGNIN_APPS=($MS_APPS Slack Mattermost Discord Signal WhatsApp Things3 Claude)

# id|phase|description   (order = run order)
STEPS=(
  "clt|Foundations|Xcode Command Line Tools"
  "homebrew|Foundations|Homebrew"
  "claude|Foundations|Claude desktop app + Claude Code"
  "appstore|Foundations|Signed in to the App Store"
  "packages|Installs|Brewfile apps & tools (brew bundle)"
  "latex|Installs|MacTeX (latest) + tlmgr update"
  "microsoft|Installs|Microsoft Teams, OneNote, Word, Excel, PowerPoint (Company Portal)"
  "sshkey|Shell & dotfiles|SSH key + ~/.ssh/config defaults"
  "dotfiles|Shell & dotfiles|chezmoi dotfiles applied"
  "gitkeys|Shell & dotfiles|SSH key registered on GitHub, CERN & TRIUMF GitLab"
  "hostkeys|Shell & dotfiles|SSH key on remote machines (uchicago, isabel2)"
  "tmux|Shell & dotfiles|tmux plugins (tpm)"
  "vim|Shell & dotfiles|Vim plugins (Vundle)"
  "iterm|Shell & dotfiles|iTerm2 profiles (Default + Hotkey Window)"
  "python|Python & ROOT|pyenv Python 3 installed"
  "pytest|Python & ROOT|Python / ROOT environment test"
  "locale|System preferences|Canadian region, 24-hour clock"
  "greek|System preferences|Greek keyboard input source"
  "mailaccounts|Accounts & apps|Mail accounts"
  "mailsort|Accounts & apps|Mail: newest messages on top"
  "safari|Accounts & apps|Safari: Vimari extension enabled"
  "vscode|Accounts & apps|VS Code Settings Sync (extensions)"
  "eduvpn|Accounts & apps|CERN eduVPN configured"
  "signins|Accounts & apps|Sign in to apps"
  "stats|Accounts & apps|Stats settings (modules, widgets, sensors)"
  "homerow|Accounts & apps|Homerow settings (theme, input source)"
  "permissions|Accounts & apps|Homerow & Stats permissions / login items"
  "widgets|Accounts & apps|Notification & Control Center widgets"
)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
if [[ -t 1 ]]; then
  C_B=$'\e[1m' C_G=$'\e[32m' C_R=$'\e[31m' C_Y=$'\e[33m' C_C=$'\e[36m' C_D=$'\e[2m' C_0=$'\e[0m'
fi
info() { print -r -- "${C_C}==>${C_0} $*"; }
ok()   { print -r -- "${C_G}✓${C_0} $*"; }
warn() { print -r -- "${C_Y}!${C_0} $*"; }
err()  { print -r -- "${C_R}✗${C_0} $*" >&2; }

# Ask on the terminal (works even when stdin is a pipe, e.g. curl | zsh).
ask() { local reply; print -n -- "$1" >/dev/tty; read -r reply </dev/tty; REPLY=$reply; }

# For manual steps: show instructions, wait. Enter = done (returns 0), s = not done (returns 1).
wait_user() {
  print
  print -r -- "${C_B}$1${C_0}"
  ask "Press Enter when done (s = skip for now): "
  [[ $REPLY != [sS]* ]]
}

mark_done()  { mkdir -p $STATE_DIR; grep -qx -- "$1" $STATE_FILE 2>/dev/null || print -r -- "$1" >> $STATE_FILE; }
is_marked()  { grep -qx -- "$1" $STATE_FILE 2>/dev/null; }
unmark()     { [[ -f $STATE_FILE ]] && sed -i '' "/^$1\$/d" $STATE_FILE; }

load_brew() {
  local b
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    [[ -x $b ]] && { eval "$($b shellenv)"; return 0; }
  done
  return 1
}

has_app() { [[ -d "/Applications/$1.app" || -d "$HOME/Applications/$1.app" ]]; }

open_settings() { open "x-apple.systempreferences:$1" 2>/dev/null; }

# Cache of CFBundleIdentifiers of everything in /Applications (built once per run).
typeset -gA APP_BUNDLES
load_app_bundles() {
  (( ${#APP_BUNDLES} )) && return
  local app id
  for app in /Applications/*.app(N) $HOME/Applications/*.app(N); do
    id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null) &&
      APP_BUNDLES[$id]=$app
  done
  APP_BUNDLES[_loaded]=1
}

# Cache of what brew has installed.
typeset -ga BREW_FORMULAE BREW_CASKS
load_brew_lists() {
  BREW_FORMULAE=(${(f)"$(brew list --formula -1 2>/dev/null)"})
  BREW_CASKS=(${(f)"$(brew list --cask -1 2>/dev/null)"})
}

# Parse the Brewfile into lines "type|name|id|hintkind|hint".
brewfile_entries() {
  local line type name id hk hint
  while IFS= read -r line; do
    [[ $line =~ '^(brew|cask|mas) "([^"]+)"(, id: ([0-9]+))?' ]] || continue
    type=$match[1] name=$match[2] id=$match[4] hk= hint=
    if [[ $line =~ '# *(app|cmd|file|bundle): *([^ ]([^ ]| [^ ])*)' ]]; then
      hk=$match[1] hint=$match[2]
    fi
    print -r -- "$type|$name|$id|$hk|$hint"
  done < $BREWFILE
}

# Is a Brewfile entry present?  0 = installed by brew/mas, 2 = present but installed some other way, 1 = missing.
entry_state() {
  local type=$1 name=$2 hk=$4 hint=$5 p
  case $type in
    brew) (( ${BREW_FORMULAE[(Ie)$name]} )) && return 0 ;;
    cask)
      (( ${BREW_CASKS[(Ie)$name]} )) && return 0
      [[ $hk == app ]] && has_app "${hint%.app}" && return 2
      [[ $hk == file && -e ${~hint} ]] && return 2
      if [[ $hk == cmd ]] && p=$(command -v $hint 2>/dev/null); then
        [[ $p != ${HOMEBREW_PREFIX:-/opt/homebrew}/* ]] && return 2
      fi ;;
    mas)
      load_app_bundles
      [[ $hk == bundle && -n ${APP_BUNDLES[$hint]} ]] && return 0 ;;
  esac
  return 1
}

tex_year()       { /Library/TeX/texbin/tex --version 2>/dev/null | sed -n 's/.*TeX Live \([0-9]\{4\}\).*/\1/p'; }
mactex_latest()  { brew info --cask --json=v2 mactex 2>/dev/null | sed -n 's/.*"version": *"\([0-9]\{4\}\).*/\1/p' | head -1; }

ssh_accepts() {   # host port
  ssh -T -p $2 -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new git@$1 2>&1 |
    grep -qiE 'successfully authenticated|welcome to gitlab'
}

code_cli() {
  command -v code 2>/dev/null && return
  local c="/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"
  [[ -x $c ]] && print -r -- $c
}

iterm_profile_known() {   # guid
  plutil -extract "New Bookmarks" json -o - $ITERM_PLIST 2>/dev/null | grep -q "$1" && return 0
  grep -rqs -- "$1" "$ITERM_DYNAMIC_DIR"
}

iterm_profile_static() { plutil -extract "New Bookmarks" json -o - $ITERM_PLIST 2>/dev/null | grep -q "$1"; }

tmux_plugins() { sed -n "s/^[[:space:]]*set -g @plugin ['\"]\([^'\"]*\)['\"].*/\1/p" $HOME/.tmux.conf 2>/dev/null; }

# Vundle plugin directory names from ~/.vimrc (honours {'name': ...}).
vim_plugins() {
  local line spec
  sed -n "s/^[[:space:]]*Plugin[[:space:]]*\(.*\)/\1/p" $HOME/.vimrc 2>/dev/null | while IFS= read -r line; do
    if [[ $line =~ "'name': *'([^']+)'" ]]; then print -r -- $match[1]; continue; fi
    [[ $line =~ "^'([^']+)'" ]] || continue
    spec=${match[1]:t}; print -r -- ${spec%.git}
  done
}

pyenv_versions() { pyenv versions --bare 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$'; }

# ---------------------------------------------------------------------------
# Phase: Foundations
# ---------------------------------------------------------------------------
check_clt() { xcode-select -p >/dev/null 2>&1; }
do_clt() {
  xcode-select --install 2>/dev/null
  wait_user "A dialog is installing the Xcode Command Line Tools. Let it finish."
}

check_homebrew() { load_brew && grep -qs 'brew shellenv' $HOME/.zprofile; }
do_homebrew() {
  if ! load_brew; then
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" || return 1
    load_brew || return 1
  fi
  if ! grep -qs 'brew shellenv' $HOME/.zprofile; then
    print -r -- "eval \"\$(${HOMEBREW_PREFIX}/bin/brew shellenv)\"" >> $HOME/.zprofile
    info "Added brew shellenv to ~/.zprofile"
  fi
}

claude_cli() { command -v claude >/dev/null 2>&1 || [[ -x $HOME/.local/bin/claude ]]; }
check_claude() { has_app Claude && claude_cli; }
do_claude() {
  load_brew || return 1
  if ! has_app Claude; then
    # Homebrew is the only scriptable source for the desktop app (claude.ai's download link blocks scripts).
    if ! brew install --cask claude && ! HOMEBREW_DOWNLOAD_CONCURRENCY=1 brew install --cask claude; then
      warn "Homebrew couldn't download the Claude app."
      open https://claude.ai/download
      wait_user "Download Claude from the page that just opened and drag it into Applications."
    fi
  fi
  if ! claude_cli; then
    info "Installing Claude Code with Anthropic's native installer (auto-updates, goes to ~/.local/bin)…"
    curl -fsSL https://claude.ai/install.sh | bash || return 1
  fi
  info "Claude Code is now available as 'claude' (~/.local/bin is on PATH once the dotfiles are applied)."
}

check_appstore() { is_marked appstore; }
do_appstore() {
  open -a "App Store"
  wait_user "In the App Store, sign in with your Apple ID (Store menu → Sign In, or the account button bottom-left)." &&
    mark_done appstore
}

# ---------------------------------------------------------------------------
# Phase: Installs
# ---------------------------------------------------------------------------
check_packages() {
  load_brew || return 1
  load_brew_lists
  local e
  for e in ${(f)"$(brewfile_entries)"}; do
    entry_state "${(@s:|:)e}" || [[ $? == 2 ]] || return 1
  done
}

do_packages() {
  load_brew || return 1
  load_brew_lists
  local e type name id hk hint rc filtered=$STATE_DIR/Brewfile.effective
  local -a keep external
  mkdir -p $STATE_DIR

  for e in ${(f)"$(brewfile_entries)"}; do
    IFS='|' read -r type name id hk hint <<< "$e"
    entry_state $type $name "$id" "$hk" "$hint"; rc=$?
    if (( rc == 2 )); then
      if [[ $type == cask && $hk == app ]] && brew install --cask --adopt $name >/dev/null 2>&1; then
        ok "$name: adopted the existing $hint into Homebrew"
      else
        external+=("$name")
      fi
      continue
    fi
    (( rc == 0 )) && [[ $type == mas ]] && continue    # already there; nothing for bundle to do
    case $type in
      brew) keep+=("brew \"$name\"") ;;
      cask) keep+=("cask \"$name\"") ;;
      mas)  keep+=("mas \"$name\", id: $id") ;;
    esac
  done
  (( ${#external} )) && info "Already present (installed outside brew/App Store), leaving alone: ${(j:, :)external}"

  print -rl -- $keep > $filtered
  info "Running brew bundle (already-installed items are skipped, nothing is upgraded)…"
  brew bundle --file=$filtered --no-upgrade
  rc=$?

  # App Store fallback: mas can't always "get" an app the account has never downloaded.
  load_brew_lists; APP_BUNDLES=()
  for e in ${(f)"$(brewfile_entries)"}; do
    IFS='|' read -r type name id hk hint <<< "$e"
    [[ $type == mas ]] || continue
    entry_state $type $name "$id" "$hk" "$hint" && continue
    open "macappstore://apps.apple.com/app/id$id"
    wait_user "mas couldn't install \"$name\". Click Get/Install on the App Store page that just opened."
    APP_BUNDLES=()
  done
  return $rc
}

check_latex() {
  local have=$(tex_year) want
  [[ -n $have ]] || return 1
  /Library/TeX/texbin/kpsewhich article.cls >/dev/null 2>&1 || return 1
  load_brew && want=$(mactex_latest)
  [[ -z $want ]] || (( have >= want ))
}

do_latex() {
  load_brew || return 1
  local have=$(tex_year) want=$(mactex_latest)
  info "Installed TeX Live: ${have:-none}; latest MacTeX: ${want:-unknown}. This is a ~6 GB download."
  if (( ${BREW_CASKS[(Ie)mactex]} )) || brew list --cask mactex >/dev/null 2>&1; then
    brew upgrade --cask mactex || return 1
  else
    brew install --cask mactex || return 1
  fi
  eval "$(/usr/libexec/path_helper -s)"
  info "Updating all TeX packages (sudo tlmgr update --self --all)…"
  sudo /Library/TeX/texbin/tlmgr update --self --all || warn "tlmgr update failed; re-run this step later."

  local tmp=$(mktemp -d)
  print -r -- '\documentclass{article}\usepackage{amsmath}\begin{document}Hello $E=mc^2$\end{document}' > $tmp/test.tex
  if (cd $tmp && /Library/TeX/texbin/pdflatex -interaction=nonstopmode test.tex >/dev/null) && [[ -s $tmp/test.pdf ]]; then
    ok "pdflatex test document compiled"
  else
    err "pdflatex test failed (log: $tmp/test.log)"; return 1
  fi
  rm -rf $tmp
  local old=(/usr/local/texlive/<2000-2999>(N/))
  (( ${#old} > 1 )) && info "Older TeX Live trees still on disk (${old[1,-2]}) — remove with sudo rm -rf if you don't need them."
  return 0
}

check_microsoft() { local a; for a in $MS_APPS; do has_app $a || return 1; done; }
do_microsoft() {
  local a missing=()
  for a in $MS_APPS; do has_app $a || missing+=(${a#Microsoft }); done
  if has_app "Company Portal"; then
    open -a "Company Portal"
    wait_user "In Company Portal, install: ${(j:, :)missing}."
  else
    wait_user "Company Portal isn't installed. Enroll this Mac with TRIUMF IT (or get Company Portal from them), then install: ${(j:, :)missing}."
  fi
}

# ---------------------------------------------------------------------------
# Phase: Shell & dotfiles
# ---------------------------------------------------------------------------
SSH_BLOCK="# >>> setupmac >>>
Host gitlab.cern.ch
    Port 7999

Host *
    IgnoreUnknown UseKeychain
    AddKeysToAgent yes
    UseKeychain yes
    IdentityFile ~/.ssh/id_ed25519
# <<< setupmac <<<"

SSH_INCLUDE='Include ~/.ssh/config.d/*'
check_sshkey() {
  [[ -f $SSH_KEY && -f $SSH_KEY.pub ]] && grep -qs '# >>> setupmac >>>' $SSH_CONFIG &&
    grep -qxF -- $SSH_INCLUDE $SSH_CONFIG
}
do_sshkey() {
  mkdir -p -m 700 $HOME/.ssh
  if [[ ! -f $SSH_KEY ]]; then
    info "Generating a new ed25519 key (choose a passphrase; it will be stored in the Keychain)."
    ssh-keygen -t ed25519 -C "$USER@$(scutil --get LocalHostName 2>/dev/null || hostname -s)" -f $SSH_KEY </dev/tty || return 1
  fi
  if ! grep -qs '# >>> setupmac >>>' $SSH_CONFIG; then
    [[ -s $SSH_CONFIG ]] && print >> $SSH_CONFIG
    print -r -- $SSH_BLOCK >> $SSH_CONFIG
    chmod 600 $SSH_CONFIG
    info "Appended Keychain/agent defaults and the CERN GitLab port (7999) to ~/.ssh/config"
  fi
  # Shared host entries (uchicago, isabel2) come from the dotfiles in ~/.ssh/config.d/.
  # Include must be at the top: after a Host line it would only apply to that host.
  if ! grep -qxF -- $SSH_INCLUDE $SSH_CONFIG; then
    local tmp=$(mktemp)
    { print -r -- "# Shared hosts from the dotfiles (chezmoi)"; print -r -- $SSH_INCLUDE; print; cat $SSH_CONFIG; } > $tmp &&
      cat $tmp > $SSH_CONFIG && rm -f $tmp
    info "Added '$SSH_INCLUDE' to the top of ~/.ssh/config"
  fi
  ssh-add --apple-use-keychain $SSH_KEY </dev/tty
}

check_dotfiles() {
  command -v chezmoi >/dev/null || return 1
  [[ -d $(chezmoi source-path 2>/dev/null)/.git ]] || return 1
  # Done when every managed file exists; local edits ("M") are your business, not a failure.
  ! chezmoi status --refresh-externals=never --exclude=scripts,externals 2>/dev/null | grep -q '^.A'
}
do_dotfiles() {
  command -v chezmoi >/dev/null || { err "chezmoi missing — run the packages step first"; return 1; }
  if [[ ! -d $(chezmoi source-path 2>/dev/null)/.git ]]; then
    chezmoi init --apply -v $DOTFILES_REPO </dev/tty
  else
    info "Dotfiles source exists; applying (chezmoi will ask before overwriting files you changed locally)."
    chezmoi apply -v </dev/tty
  fi
}

check_gitkeys() {
  local h host port url
  for h in $GIT_HOSTS; do
    IFS='|' read -r host port url <<< "$h"
    ssh_accepts $host $port || return 1
  done
}
do_gitkeys() {
  local h host port url
  [[ -f $SSH_KEY.pub ]] || { err "No public key — run the sshkey step first"; return 1; }
  for h in $GIT_HOSTS; do
    IFS='|' read -r host port url <<< "$h"
    if ssh_accepts $host $port; then ok "$host accepts your key"; continue; fi
    pbcopy < $SSH_KEY.pub
    open $url
    local note=""
    [[ $host == *triumf* ]] && note=" (gitlab.triumf.ca may only answer on-site or over the TRIUMF VPN.)"
    wait_user "Your public key is on the clipboard. Add it on $host — its SSH keys page just opened.$note" || continue
    ssh_accepts $host $port && ok "$host accepts your key" || warn "$host still rejects the key"
  done
}

host_accepts() { ssh -o BatchMode=yes -o ConnectTimeout=6 -o StrictHostKeyChecking=accept-new $1 true >/dev/null 2>&1 </dev/null; }
check_hostkeys() {
  local h host how target note
  for h in $REMOTE_HOSTS; do
    IFS='|' read -r host how target note <<< "$h"
    host_accepts $host || return 1
  done
}
do_hostkeys() {
  local h host how target note
  [[ -f $SSH_KEY.pub ]] || { err "No public key — run the sshkey step first"; return 1; }
  for h in $REMOTE_HOSTS; do
    IFS='|' read -r host how target note <<< "$h"
    if host_accepts $host; then ok "$host accepts your key"; continue; fi
    if ssh -G $host 2>/dev/null | grep -qx "hostname $host"; then
      err "$host isn't in your SSH config — run the dotfiles and sshkey steps first"; continue
    fi
    case $how in
      copy)
        until nc -z -G 5 $target 22 >/dev/null 2>&1; do
          wait_user "Can't reach $target. $note Connect, then press Enter." || continue 2
        done
        info "Copying your key to $host — enter your $host password when asked."
        ssh-copy-id -i $SSH_KEY.pub $host </dev/tty ;;
      web)
        pbcopy < $SSH_KEY.pub
        open $target
        wait_user "Your public key is on the clipboard. $note" || continue ;;
    esac
    host_accepts $host && ok "$host accepts your key" || warn "$host still doesn't accept the key"
  done
}

check_tmux() {
  local p plugins=(${(f)"$(tmux_plugins)"})
  (( ${#plugins} )) || return 1
  for p in $plugins; do [[ -d $HOME/.tmux/plugins/${p:t} ]] || return 1; done
}
do_tmux() {
  [[ -x $HOME/.tmux/plugins/tpm/bin/install_plugins ]] || { err "tpm missing — run the dotfiles step first"; return 1; }
  # Use a private tmux server so your running sessions aren't touched.
  local sock=$(mktemp -d)
  (
    unset TMUX; export TMUX_TMPDIR=$sock
    tmux new-session -d -s setupmac &&
      $HOME/.tmux/plugins/tpm/bin/install_plugins
    rc=$?
    tmux kill-server 2>/dev/null
    exit $rc
  )
  local rc=$?; rm -rf $sock; return $rc
}

check_vim() {
  local p plugins=(${(f)"$(vim_plugins)"})
  (( ${#plugins} )) || return 1
  for p in $plugins; do [[ -d $HOME/.vim/bundle/$p ]] || return 1; done
}
do_vim() {
  [[ -d $HOME/.vim/bundle/Vundle.vim ]] || { err "Vundle missing — run the dotfiles step first"; return 1; }
  vim +PluginInstall +qall </dev/tty >/dev/tty
}

check_iterm() {
  iterm_profile_known $ITERM_DEFAULT_GUID && iterm_profile_known $ITERM_HOTKEY_GUID || return 1
  # Installed copy must match the dotfiles version (so profile fixes reach machines already set up).
  [[ ! -f $ITERM_DYNAMIC_FILE ]] || cmp -s $ITERM_DYNAMIC_FILE $ITERM_PROFILES_SRC || return 1
  [[ $(defaults read com.googlecode.iterm2 "Default Bookmark Guid" 2>/dev/null) == $ITERM_DEFAULT_GUID ]] || return 1
  is_marked iterm-hotkey
}
do_iterm() {
  if ! iterm_profile_static $ITERM_DEFAULT_GUID || ! iterm_profile_static $ITERM_HOTKEY_GUID; then
    [[ -f $ITERM_PROFILES_SRC ]] || { err "$ITERM_PROFILES_SRC missing — run the dotfiles step first"; return 1; }
    mkdir -p $ITERM_DYNAMIC_DIR
    cmp -s $ITERM_PROFILES_SRC $ITERM_DYNAMIC_FILE && ok "iTerm2 Dynamic Profiles already up to date" || {
      cp $ITERM_PROFILES_SRC $ITERM_DYNAMIC_FILE
      ok "Installed Default + Hotkey Window as iTerm2 Dynamic Profiles (iTerm2 reloads them automatically)"
    }
  else
    ok "Both profiles already exist in iTerm2's own settings; not adding dynamic copies"
  fi
  defaults write com.googlecode.iterm2 "Default Bookmark Guid" -string $ITERM_DEFAULT_GUID
  open -a iTerm
  wait_user "In iTerm2: press Option-\` — the Hotkey Window should drop down. If macOS asks, allow iTerm2 under Privacy & Security → Accessibility. (If you're running this inside iTerm2, restart it so the default profile takes effect.)" &&
    mark_done iterm-hotkey
}

# ---------------------------------------------------------------------------
# Phase: Python & ROOT
# ---------------------------------------------------------------------------
check_python() { command -v pyenv >/dev/null && [[ -n $(pyenv_versions) ]]; }
do_python() {
  command -v pyenv >/dev/null || { err "pyenv missing — run the packages step first"; return 1; }
  local latest=$(pyenv install --list | sed -n 's/^[[:space:]]*\(3\.[0-9]*\.[0-9]*\)$/\1/p' | tail -1)
  [[ -n $latest ]] || { err "Couldn't determine latest Python"; return 1; }
  info "Installing Python $latest with pyenv…"
  pyenv install -s $latest || return 1
  pyenv global $latest
  ok "pyenv global → $latest"
}

check_pytest() { is_marked pytest; }
do_pytest() {
  local ver=$(pyenv global 2>/dev/null) tmp=$(mktemp -d) fail=0 shell_py
  [[ $ver == system || -z $ver ]] && ver=$(pyenv_versions | tail -1)
  [[ -n $ver ]] || { err "No pyenv Python installed"; return 1; }

  shell_py=$(zsh -i -c 'command -v python' 2>/dev/null | tail -1)
  [[ $shell_py == *.pyenv/shims/python ]] && ok "New shells use pyenv's python ($shell_py)" ||
    { err "New shells resolve python to '${shell_py:-nothing}', not the pyenv shim"; fail=1; }

  if PYENV_VERSION=$ver pyenv exec python -m venv $tmp/venv &&
     $tmp/venv/bin/pip install -q --disable-pip-version-check six &&
     $tmp/venv/bin/python -c 'import six, ssl, sqlite3, lzma, ctypes, readline'; then
    ok "Python $ver: venv + pip install + stdlib extensions work"
  else
    err "Python $ver venv/pip test failed"; fail=1
  fi

  if pyenv virtualenv $ver setupmac-test >/dev/null 2>&1 && pyenv virtualenv-delete -f setupmac-test; then
    ok "pyenv-virtualenv works"
  else
    err "pyenv virtualenv failed"; fail=1
  fi

  if command -v root >/dev/null && root -l -b -q -e 'printf("ROOT %s\n", gROOT->GetVersion());' 2>/dev/null | grep -q ROOT; then
    ok "ROOT runs ($(root-config --version))"
    local bpy=$(brew deps root 2>/dev/null | grep -m1 '^python@') pybin
    pybin=$(brew --prefix ${bpy:-python3} 2>/dev/null)/bin/python3
    if [[ -x $pybin ]] && $pybin -c 'import ROOT' 2>/dev/null; then
      ok "PyROOT imports with Homebrew's ${bpy:-python3} (not pyenv's python — that's expected)"
    else
      warn "PyROOT didn't import with $pybin"
    fi
  else
    err "ROOT didn't run"; fail=1
  fi
  rm -rf $tmp
  (( fail )) && return 1
  mark_done pytest
}

# ---------------------------------------------------------------------------
# Phase: System preferences
# ---------------------------------------------------------------------------
check_locale() {
  [[ $(defaults read -g AppleLocale 2>/dev/null) == en_CA* ]] &&
  [[ $(defaults read -g AppleICUForce24HourTime 2>/dev/null) == 1 ]]
}
do_locale() {
  defaults write -g AppleLocale -string en_CA
  defaults write -g AppleICUForce24HourTime -bool true
  defaults write -g AppleMeasurementUnits -string Centimeters
  defaults write -g AppleMetricUnits -bool true
  defaults write -g AppleTemperatureUnit -string Celsius
  ok "Region en_CA, 24-hour clock, metric. Log out/in for every app to pick it up."
}

check_greek() { defaults read com.apple.HIToolbox AppleEnabledInputSources 2>/dev/null | grep -q '"KeyboardLayout Name" = Greek'; }
do_greek() {
  defaults write com.apple.HIToolbox AppleEnabledInputSources -array-add \
    '<dict><key>InputSourceKind</key><string>Keyboard Layout</string><key>KeyboardLayout ID</key><integer>-18944</integer><key>KeyboardLayout Name</key><string>Greek</string></dict>'
  ok "Greek keyboard added (shows in the input menu after you log out/in)."
}

# ---------------------------------------------------------------------------
# Phase: Accounts & apps (manual)
# ---------------------------------------------------------------------------
check_mailaccounts() { is_marked mailaccounts; }
do_mailaccounts() {
  open_settings com.apple.Internet-Accounts-Settings.extension
  wait_user "In Internet Accounts, add: ${(j:, :)MAIL_ACCOUNTS}." && mark_done mailaccounts
}

check_mailsort() { is_marked mailsort; }
do_mailsort() {
  open -a Mail
  wait_user "In Mail: View → Sort By → Date, then View → Sort By → Descending (newest on top)." && mark_done mailsort
}

check_safari() { is_marked safari; }
do_safari() {
  open -a Safari
  wait_user "In Safari: Settings → Extensions → tick Vimari (allow it on all websites)." && mark_done safari
}

check_vscode() { local c=$(code_cli); [[ -n $c ]] && [[ -n $("$c" --list-extensions 2>/dev/null) ]]; }
do_vscode() {
  open -a "Visual Studio Code"
  wait_user "In VS Code: Accounts (bottom-left) → Backup and Sync Settings → sign in with GitHub. Wait for extensions to install."
}

check_eduvpn() { is_marked eduvpn; }
do_eduvpn() {
  open -a eduVPN
  wait_user "In eduVPN: search for CERN, add it, and sign in with your CERN account." && mark_done eduvpn
}

check_signins() { is_marked signins; }
do_signins() {
  local a msg
  for a in $SIGNIN_APPS; do
    has_app $a || { warn "$a isn't installed; skipping"; continue; }
    open -a $a
    msg="Sign in to $a"
    [[ $a == Microsoft* ]] && msg="Sign in to $a with your TRIUMF account (Word/Excel/PowerPoint: the title bar must not say 'Unlicensed Product')"
    ask "  $msg, then press Enter (q = stop here): "
    [[ $REPLY == [qQ]* ]] && return 1
  done
  mark_done signins
}

# App settings (Stats, Homerow): everything except machine-specific keys (install IDs, counters,
# timestamps, versions, window/menu-bar pixel positions, Sparkle updater state).
# Modes: export <in> <out> | check <file> <in> | diff <file> <in> | merge <file> <in> <out>
SETTINGS_PY='
import plistlib, sys
SKIP_PREFIX = ("NSStatusItem ", "NSWindow Frame ", "NSToolbar Configuration ", "SU")
KEEP = {"SUEnableAutomaticChecks", "SUAutomaticallyUpdate"}
SKIP = {"remote_id", "remote_tokens_migrated_to_keychain", "support_pending", "support_pending_ts",
        "support_ts", "updater_check_ts", "updater_install_ts", "version", "runAtLoginInitialized",
        "activation-count"}
def load(p):
    try:
        with open(p, "rb") as f: return plistlib.load(f)
    except Exception: return {}
def portable(d): return {k: v for k, v in d.items() if k in KEEP or (k not in SKIP and not k.startswith(SKIP_PREFIX))}
mode = sys.argv[1]
if mode == "export":
    with open(sys.argv[3], "wb") as f: plistlib.dump(portable(load(sys.argv[2])), f, sort_keys=True)
elif mode == "check":
    want, have = load(sys.argv[2]), load(sys.argv[3])
    sys.exit(0 if want and all(have.get(k) == v for k, v in want.items()) else 1)
elif mode == "diff":
    want, have = load(sys.argv[2]), load(sys.argv[3])
    for k, v in sorted(want.items()):
        if have.get(k) != v:
            got = have[k] if k in have else "<missing>"
            print("    %s: wanted %.50r, have %.50r" % (k, v, got))
elif mode == "merge":
    have = load(sys.argv[3]); have.update(load(sys.argv[2]))
    with open(sys.argv[4], "wb") as f: plistlib.dump(have, f)
'
settings_py() { /usr/bin/python3 -I -c "$SETTINGS_PY" "$@"; }

# app_info <step-id> → sets APP_DOMAIN, APP_NAME, APP_FILE
app_info() {
  local e id
  for e in $APP_SETTINGS; do
    IFS='|' read -r id APP_DOMAIN APP_NAME <<< "$e"
    [[ $id == $1 ]] && { APP_FILE=$HOME/.config/$id/$APP_DOMAIN.plist; return 0; }
  done
  return 1
}
prefs_current() { defaults export $1 $2 2>/dev/null || : > $2; }   # domain → file

check_app_settings() {
  app_info $1 && [[ -f $APP_FILE ]] || return 1
  local tmp=$(mktemp); prefs_current $APP_DOMAIN $tmp
  settings_py check $APP_FILE $tmp
}
restore_app_settings() {
  app_info $1 || return 1
  [[ -f $APP_FILE ]] || { err "$APP_FILE missing — run the dotfiles step first"; return 1; }
  has_app $APP_NAME || { err "$APP_NAME isn't installed — run the packages step first"; return 1; }
  local tmp=$(mktemp) merged=$(mktemp) now=$(mktemp) i bad

  # The app must be fully gone, or it writes its old settings back on exit.
  if pgrep -xq $APP_NAME; then
    info "Quitting $APP_NAME…"
    osascript -e "quit app \"$APP_NAME\"" >/dev/null 2>&1
    for i in {1..20}; do pgrep -xq $APP_NAME || break; sleep 0.5; done
    pgrep -xq $APP_NAME && { pkill -x $APP_NAME; sleep 1; }
    pgrep -xq $APP_NAME && { err "$APP_NAME won't quit; quit it by hand and re-run this step"; return 1; }
  fi

  prefs_current $APP_DOMAIN $tmp
  settings_py merge $APP_FILE $tmp $merged && defaults import $APP_DOMAIN $merged || return 1
  prefs_current $APP_DOMAIN $now
  bad=$(settings_py diff $APP_FILE $now)
  [[ -z $bad ]] || { err "These $APP_NAME settings didn't take:"; print -r -- $bad; return 1; }
  ok "$APP_NAME settings restored from the dotfiles"

  # Start the app and make sure it keeps them.
  open -a $APP_NAME
  sleep 5
  prefs_current $APP_DOMAIN $now
  bad=$(settings_py diff $APP_FILE $now)
  if [[ -n $bad ]]; then
    warn "$APP_NAME changed these settings when it started:"
    print -r -- $bad
    return 1
  fi
  ok "$APP_NAME kept the settings after starting"
}
export_app_settings() {   # [step-id ...]  (default: all)
  local src id e tmp dest ids=("$@")
  src=$(chezmoi source-path 2>/dev/null) || { err "chezmoi isn't set up"; return 1; }
  (( ${#ids} )) || for e in $APP_SETTINGS; do ids+=(${e%%|*}); done
  for id in $ids; do
    app_info $id || { err "Unknown app '$id' (choose from: ${(j:, :)${(@)APP_SETTINGS%%|*}})"; return 1; }
    tmp=$(mktemp); prefs_current $APP_DOMAIN $tmp
    [[ -s $tmp ]] || { warn "No $APP_NAME settings on this Mac; skipping"; continue; }
    dest=$src/dot_config/$id/$APP_DOMAIN.plist
    mkdir -p ${dest:h}
    settings_py export $tmp $dest && plutil -convert xml1 $dest || return 1
    ok "Saved $APP_NAME settings to $dest"
  done
  info "Review and commit: git -C $src diff -- dot_config  (then: chezmoi apply)"
}

check_stats()   { check_app_settings stats; }
do_stats()      { restore_app_settings stats; }
check_homerow() { check_app_settings homerow; }
do_homerow()    { restore_app_settings homerow; }

check_permissions() { is_marked permissions; }
do_permissions() {
  open -a Homerow; open -a Stats
  wait_user "Homerow: grant Accessibility when asked and enter your license. Stats and Homerow: check 'Start at login' / 'Launch at login' is on in their settings (the rest was restored from the dotfiles)." &&
    mark_done permissions
}

check_widgets() { is_marked widgets; }
do_widgets() {
  open_settings com.apple.ControlCenter-Settings.extension
  wait_user "Set up Control Center modules (this pane) and Notification Center widgets (click the clock in the menu bar → Edit Widgets)." &&
    mark_done widgets
}

# ---------------------------------------------------------------------------
# Runner
# ---------------------------------------------------------------------------
typeset -gA STEP_PHASE STEP_DESC
typeset -ga STEP_IDS
for s in $STEPS; do
  IFS='|' read -r id phase desc <<< "$s"
  STEP_IDS+=($id); STEP_PHASE[$id]=$phase; STEP_DESC[$id]=$desc
done

is_done() { check_$1 >/dev/null 2>&1 </dev/null; }

print_status() {
  local id phase= n=0 total=${#STEP_IDS}
  print -r -- "${C_B}SetupMac status${C_0} ${C_D}(checking…)${C_0}"
  for id in $STEP_IDS; do
    if [[ ${STEP_PHASE[$id]} != $phase ]]; then phase=${STEP_PHASE[$id]}; print -r -- "${C_B}$phase${C_0}"; fi
    if is_done $id; then
      (( n++ )); printf "  ${C_G}✓${C_0} %-13s %s\n" $id "${STEP_DESC[$id]}"
    else
      printf "  ${C_R}✗${C_0} %-13s %s\n" $id "${STEP_DESC[$id]}"
    fi
  done
  print -r -- "$n/$total done"
}

run_step() {
  local id=$1
  print; print -r -- "${C_B}── $id: ${STEP_DESC[$id]} ──${C_0}"
  do_$id
  local rc=$?
  if is_done $id; then ok "$id done"; return 0; fi
  (( rc == 0 )) && warn "$id ran but its check still fails" || err "$id failed"
  return 1
}

walk() {
  load_brew
  local id
  for id in $STEP_IDS; do
    is_done $id && continue
    while true; do
      print
      ask "${C_Y}✗${C_0} ${C_B}$id${C_0} — ${STEP_DESC[$id]}.  [Enter] run  [s] skip  [q] quit: "
      case $REPLY in
        [qQ]*) info "Stopped. Re-run ./setup.zsh to continue."; return 0 ;;
        [sS]*) break ;;
      esac
      run_step $id && break
      ask "[r] retry  [s] skip  [q] quit: "
      case $REPLY in
        [qQ]*) info "Stopped. Re-run ./setup.zsh to continue."; return 1 ;;
        [sS]*) break ;;
      esac
    done
  done
  print; print_status
}

usage() { sed -n '2,13s/^# \{0,1\}//p' $SCRIPT_PATH; }

load_brew
case ${1:-} in
  "")        print_status; walk ;;
  --status)  print_status ;;
  --list)    for id in $STEP_IDS; do printf "%-13s %s\n" $id "${STEP_DESC[$id]}"; done ;;
  --step)    [[ -n ${STEP_DESC[$2]} ]] || { err "Unknown step '$2' (see --list)"; exit 2; }; run_step $2 ;;
  --export-settings) shift; export_app_settings "$@" ;;
  --export-stats)    export_app_settings stats ;;
  --reset)   [[ -n ${STEP_DESC[$2]} ]] || { err "Unknown step '$2' (see --list)"; exit 2; }
             unmark $2; [[ $2 == iterm ]] && unmark iterm-hotkey; ok "Reset $2" ;;
  -h|--help) usage ;;
  *)         usage; exit 2 ;;
esac
