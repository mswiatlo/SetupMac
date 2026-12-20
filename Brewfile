# SetupMac Brewfile — installed by `setup.zsh` (step "packages") via `brew bundle --no-upgrade`.
# Order of preference: brew formula (CLI) → Mac App Store (mas) → brew cask (GUI not on the App Store).
# MacTeX is installed in its own step (it's ~6 GB); Microsoft apps come from Company Portal;
# Claude Code comes from Anthropic's native installer (claude step), not brew.
#
# The trailing "# app:", "# cmd:", "# file:" and "# bundle:" comments are read by setup.zsh to spot apps that
# are already present but weren't installed by brew/mas (e.g. dragged into /Applications), so it can
# adopt them or leave them alone instead of failing or installing a duplicate.

# --- CLI tools -------------------------------------------------------------
brew "pyenv"
brew "pyenv-virtualenv"
brew "tmux"
brew "fzf"
brew "chezmoi"
brew "mas"
brew "root"

# Libraries pyenv needs to build CPython
brew "openssl@3"
brew "readline"
brew "sqlite"
brew "xz"
brew "zlib"
brew "tcl-tk@8"
brew "libb2"
brew "zstd"
brew "pkgconf"

# --- GUI apps not on the App Store ------------------------------------------
cask "iterm2"               # app: iTerm.app
cask "visual-studio-code"   # app: Visual Studio Code.app
cask "macvim-app"           # app: MacVim.app
cask "stats"                # app: Stats.app
cask "homerow"              # app: Homerow.app
cask "discord"              # app: Discord.app
cask "signal"               # app: Signal.app
cask "claude"               # app: Claude.app
cask "font-powerline-symbols"  # file: ~/Library/Fonts/PowerlineSymbols.otf   (iTerm2 profiles use it)

# --- Mac App Store ----------------------------------------------------------
mas "Things 3", id: 904280696              # bundle: com.culturedcode.ThingsMac
mas "WhatsApp Messenger", id: 310633997    # bundle: net.whatsapp.WhatsApp
mas "Vimari", id: 1480933944               # bundle: net.televator.Vimari
mas "Mattermost Desktop", id: 1614666244   # bundle: Mattermost.Desktop
mas "Slack for Desktop", id: 803453959     # bundle: com.tinyspeck.slackmacgap
mas "eduVPN client", id: 1317704208        # bundle: org.eduvpn.app
