#!/bin/zsh
# Bootstrap a brand-new Mac:
#   curl -fsSL https://raw.githubusercontent.com/mswiatlo/SetupMac/main/bootstrap.zsh | zsh
# Installs the Xcode Command Line Tools (for git), clones SetupMac, and starts setup.zsh.
set -e

REPO=https://github.com/mswiatlo/SetupMac.git
DEST=$HOME/Code/SetupMac

if ! xcode-select -p >/dev/null 2>&1; then
  print "==> Installing Xcode Command Line Tools (a dialog will appear)…"
  xcode-select --install 2>/dev/null || true
  until xcode-select -p >/dev/null 2>&1; do sleep 10; done
fi

if [[ -d $DEST/.git ]]; then
  git -C $DEST pull --ff-only
else
  mkdir -p ${DEST:h}
  git clone $REPO $DEST
fi

# stdin is the curl pipe; give setup.zsh the real terminal.
exec $DEST/setup.zsh "$@" </dev/tty
