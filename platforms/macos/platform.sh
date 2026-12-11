#!/bin/bash
# macOS platform module - sourced by install.sh. Implements the platform_* hooks.

MACOS_DIR="$DOTFILES_DIR/platforms/macos"

platform_set_hostname() {
    info "Changing hostname to $1"
    # Setting all 3 hostname types for network consistency
    local key
    for key in ComputerName HostName LocalHostName; do
        sudo scutil --set "$key" "$1"
    done
}

platform_prepare() {
    if [ "$(uname -m)" = "arm64" ]; then
        if pgrep -q oahd; then
            info "Rosetta 2 already installed, skipping."
        else
            info "Apple Silicon Mac detected. Installing Rosetta 2 ..."
            sudo softwareupdate --install-rosetta --agree-to-license
        fi
    fi
}

platform_install_packages() {
    if ! command -v brew &> /dev/null; then
        info "Installing Homebrew ..."
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        # A fresh install is not on PATH yet in this session (configs/macos/.zprofile does it for new shells)
        if [ -x /opt/homebrew/bin/brew ]; then
            eval "$(/opt/homebrew/bin/brew shellenv)"
        elif [ -x /usr/local/bin/brew ]; then
            eval "$(/usr/local/bin/brew shellenv)"
        fi
    fi

    info "Updating Homebrew ..."
    brew update

    info "Installing packages from Brewfile ..."
    HOMEBREW_NO_ASK=1 HOMEBREW_BUNDLE_NO_UPGRADE=1 brew bundle install --file="$MACOS_DIR/Brewfile"

    info "Cleaning up ..."
    brew cleanup
}

platform_install_fonts() {
    # ~/Library/Fonts is the per-user font folder, picked up by Terminal.app, Ghostty & co.
    install_bundled_fonts "$HOME/Library/Fonts"
}

platform_vscode_user_dir() {
    echo "$HOME/Library/Application Support/Code/User"
}

# Where the 'code' CLI lives when "Shell Command: Install 'code' command in PATH" was never run
platform_vscode_cli_fallbacks() {
    echo "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"
    echo "$HOME/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"
}

# Terminal.app keeps its settings in memory (and the installer usually runs inside it), so writing the
# preferences with `defaults` behind its back gets overwritten. Instead, ask the running app via AppleScript.
_terminal_has_profile() {
    osascript - "$1" <<'APPLESCRIPT' 2>/dev/null | grep -q true
on run argv
    tell application "Terminal" to return (name of every settings set) contains (item 1 of argv)
end run
APPLESCRIPT
}

_terminal_set_default_profile() {
    osascript - "$1" <<'APPLESCRIPT' >/dev/null 2>&1
on run argv
    tell application "Terminal"
        set theSet to settings set (item 1 of argv)
        set default settings to theSet
        set startup settings to theSet
    end tell
end run
APPLESCRIPT
}

platform_setup_terminal() {
    local profile_file="$MACOS_DIR/Predawn.terminal"
    local profile_name found=0
    profile_name=$(plutil -extract name raw -o - "$profile_file" 2>/dev/null || true)

    if [ -z "$profile_name" ]; then
        error "Could not read profile name from $profile_file"
        return 0
    fi

    info "Importing Terminal profile ${profile_name} ..."
    open "$profile_file"

    # The import is asynchronous: wait (max. ~15s) until Terminal really knows the profile
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        if _terminal_has_profile "$profile_name"; then found=1; break; fi
        sleep 1
    done

    if [ "$found" -eq 1 ] && _terminal_set_default_profile "$profile_name"; then
        info "${profile_name} is now the default profile. Open a new Terminal window (Cmd+N) to see it."
        return 0
    fi

    # Fallback: write the preferences. Only reliable if Terminal is restarted afterwards.
    warn "Could not set ${profile_name} through Terminal itself (profile not imported yet, or the Automation"
    warn "permission was denied - see System Settings > Privacy & Security > Automation)."
    defaults write com.apple.Terminal "Default Window Settings" -string "$profile_name"
    defaults write com.apple.Terminal "Startup Window Settings" -string "$profile_name"
    warn "Preferences written instead: quit Terminal completely (Cmd+Q) and reopen it to apply them."
}

platform_finish() { :; }
