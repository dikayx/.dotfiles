#!/bin/bash
# Shared helpers for install.sh and the platform modules (macOS / Linux).
# Sourced, never executed. Keep it bash 3.2 compatible (macOS ships 3.2).

DOTFILES_DIR="$HOME/.dotfiles"
CONFIG_DIR="$DOTFILES_DIR/configs"

### Colors & helpers ###

if [ -t 1 ]; then
    GREEN=$'\033[32m'; YELLOW=$'\033[33m'; RED=$'\033[31m'; BOLD=$'\033[1m'; RESET=$'\033[0m'
else
    GREEN=""; YELLOW=""; RED=""; BOLD=""; RESET=""
fi

headline() { printf '%s* %s%s\n' "${BOLD}${GREEN}" "$1" "$RESET"; }
info()     { printf '  %s\n' "$1"; }
warn()     { printf '%s  %s%s\n' "$YELLOW" "$1" "$RESET"; }
error()    { printf '%s%s%s\n' "$RED" "$1" "$RESET" >&2; }
die()      { error "$1"; exit 1; }

# Prints the entries of a manifest file (one per line, '#' starts a comment)
list_entries() { sed 's/#.*//' "$1" | awk 'NF { print $1 }'; }

# symlink <source> <destination> - backs up real files instead of destroying them
symlink() {
    local src="$1" dest="$2"
    mkdir -p "$(dirname "$dest")"
    if [ -e "$dest" ] && [ ! -L "$dest" ]; then
        mv "$dest" "$dest.bak"
        info "Backed up existing $dest -> $dest.bak"
    fi
    if ln -sfn "$src" "$dest"; then
        info "Linked $dest -> $src"
    else
        error "Failed to link $dest"
    fi
}

### OS detection ###

detect_os() {
    case "$(uname -s)" in
        Darwin) DOTFILES_OS="macos" ;;
        Linux)  DOTFILES_OS="linux" ;;
        *)      die "Unsupported OS '$(uname -s)'. On Windows run install.ps1 instead." ;;
    esac
}

### Command line arguments ###

NEW_HOSTNAME=""
GITNAME=""
GITMAIL=""

show_help() {
    echo "${BOLD}Usage: ./install.sh [OPTIONS]${RESET}"
    echo
    echo "Options:"
    echo "  -hn, --hostname <hostname>  Set the hostname of the system."
    echo "  -gn, --gitname <gitname>    Set the global Git user name."
    echo "  -ge, --gitemail <gitemail>  Set the global Git user email."
    echo "  -h,  --help                 Show this help message and exit."
}

parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
            -hn|--hostname) [ $# -ge 2 ] || die "Missing value for $1"; NEW_HOSTNAME="$2"; shift 2 ;;
            -gn|--gitname)  [ $# -ge 2 ] || die "Missing value for $1"; GITNAME="$2";      shift 2 ;;
            -ge|--gitemail) [ $# -ge 2 ] || die "Missing value for $1"; GITMAIL="$2";      shift 2 ;;
            -h|--help)      show_help; exit 0 ;;
            *) error "Invalid option: $1"; show_help; exit 1 ;;
        esac
    done

    if [ -n "$NEW_HOSTNAME" ] && ! [[ "$NEW_HOSTNAME" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$ ]]; then
        die "Invalid hostname '$NEW_HOSTNAME' (letters, digits and '-' only; no spaces or underscores)."
    fi
}

### Shared installation steps ###

# Links every dotfile from configs/{common,unix,<os>}/ into $HOME, mirroring the folder
# layout: configs/unix/.zshrc -> ~/.zshrc, configs/unix/.config/ghostty/config -> ~/.config/ghostty/config.
# Only paths starting with a dot are linked (the first path component is the dotfile / dot-folder).
link_configs() {
    local dir base src
    for dir in common unix "$DOTFILES_OS"; do
        base="$CONFIG_DIR/$dir"
        [ -d "$base" ] || continue
        while IFS= read -r -d '' src; do
            symlink "$src" "$HOME/${src#"$base"/}"
        done < <(find "$base" -type f -path "$base/.*" ! -name '.DS_Store' -print0)
    done
}

# install_bundled_fonts <dest_dir> - copies fonts/**/*.{ttf,otf} to <dest_dir> (only what is new or changed).
# Sets FONTS_CHANGED to the number of files written, so callers can refresh font caches.
FONTS_CHANGED=0
install_bundled_fonts() {
    local dest="$1" src target
    FONTS_CHANGED=0
    mkdir -p "$dest"
    while IFS= read -r -d '' src; do
        target="$dest/$(basename "$src")"
        if ! cmp -s "$src" "$target"; then
            cp "$src" "$target"
            FONTS_CHANGED=$((FONTS_CHANGED + 1))
        fi
    done < <(find "$DOTFILES_DIR/fonts" -type f \( -name '*.ttf' -o -name '*.otf' \) -print0)
    info "Fonts: $FONTS_CHANGED file(s) installed or updated in $dest"
}

# Identity goes to the untracked ~/.gitconfig.local (included by .gitconfig), so the
# tracked config in this repo never gets modified.
set_git_identity() {
    local local_cfg="$HOME/.gitconfig.local"
    if [ -n "$GITNAME" ]; then git config --file "$local_cfg" user.name "$GITNAME"; fi
    if [ -n "$GITMAIL" ]; then git config --file "$local_cfg" user.email "$GITMAIL"; fi
    return 0
}

setup_vim() {
    local plug_file="$HOME/.vim/autoload/plug.vim"

    if [ ! -f "$plug_file" ]; then
        info "Installing vim plugin manager ..."
        if curl -fLo "$plug_file" --create-dirs \
            https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim; then
            info "Vim plugin manager installed."
        else
            error "Failed to install vim plugin manager!"
        fi
    else
        info "Vim plugin manager already installed, skipping."
    fi

    info "Installing Vim plugins ..."
    vim -es -u "$CONFIG_DIR/common/.vimrc" +PlugInstall +qall </dev/null \
        || warn "Vim plugin installation reported an error."
    return 0
}

### VS Code ###
# Needs two hooks from the platform module: platform_vscode_user_dir and platform_vscode_cli_fallbacks.

# Prints the path of the VS Code CLI or fails when VS Code is not installed. The 'code' command is only on
# PATH when the shell command was installed, so the platform can list fallback locations.
find_code_cli() {
    local candidate
    if command -v code >/dev/null 2>&1; then
        command -v code
        return 0
    fi
    while IFS= read -r candidate; do
        if [ -n "$candidate" ] && [ -x "$candidate" ]; then
            echo "$candidate"
            return 0
        fi
    done < <(platform_vscode_cli_fallbacks)
    return 1
}

# Links settings, keybindings and snippets from configs/vscode into the VS Code user directory.
# Existing real files are backed up as *.bak by symlink(); other snippets in the user dir stay untouched.
link_vscode_settings() {
    local src="$CONFIG_DIR/vscode" user_dir file
    [ -d "$src" ] || return 0
    user_dir="$(platform_vscode_user_dir)"

    for file in settings.json keybindings.json; do
        if [ -f "$src/$file" ]; then symlink "$src/$file" "$user_dir/$file"; fi
    done

    if [ -d "$src/snippets" ]; then
        while IFS= read -r -d '' file; do
            symlink "$file" "$user_dir/snippets/$(basename "$file")"
        done < <(find "$src/snippets" -type f \( -name '*.json' -o -name '*.code-snippets' \) -print0)
    fi
    return 0
}

# Prints the extension ID (publisher.name) of a .vsix package, read from its package.json.
vsix_extension_id() {
    local manifest publisher name
    manifest="$(unzip -p "$1" extension/package.json 2>/dev/null)" || return 1
    publisher="$(printf '%s\n' "$manifest" | grep -o '"publisher"[[:space:]]*:[[:space:]]*"[^"]*"' | head -n 1 | sed 's/.*:[[:space:]]*"//; s/"$//')"
    name="$(printf '%s\n' "$manifest" | grep -o '"name"[[:space:]]*:[[:space:]]*"[^"]*"' | head -n 1 | sed 's/.*:[[:space:]]*"//; s/"$//')"
    if [ -z "$publisher" ] || [ -z "$name" ]; then return 1; fi
    printf '%s.%s\n' "$publisher" "$name"
}

# install_vscode_extensions <code cli> - installs every extension from configs/vscode/extensions.txt
# that is not installed yet.
install_vscode_extensions() {
    local code="$1" list="$CONFIG_DIR/vscode/extensions.txt" installed ext id out
    [ -f "$list" ] || return 0

    installed="$("$code" --list-extensions </dev/null 2>/dev/null || true)"
    for ext in $(list_entries "$list"); do
        id="${ext%%@*}"   # 'publisher.name@1.2.3' -> 'publisher.name'
        if printf '%s\n' "$installed" | grep -qixF -- "$id"; then
            info "$id already installed, skipping."
            continue
        fi
        info "Installing $ext ..."
        if ! out="$("$code" --install-extension "$ext" </dev/null 2>&1)"; then
            warn "Could not install $ext: $(printf '%s\n' "$out" | tail -n 1)"
        fi
    done
    return 0
}

# install_vscode_local_extensions <code cli> - installs the packages in configs/vscode/vsix/ (own extensions
# such as the Predawn theme that are not on the Marketplace). Always forced, so a rebuilt package with the
# same version number is picked up as well.
install_vscode_local_extensions() {
    local code="$1" dir="$CONFIG_DIR/vscode/vsix" vsix out
    [ -d "$dir" ] || return 0

    while IFS= read -r -d '' vsix; do
        info "Installing local extension $(basename "$vsix") ..."
        if ! out="$("$code" --install-extension "$vsix" --force </dev/null 2>&1)"; then
            warn "Could not install $(basename "$vsix"): $(printf '%s\n' "$out" | tail -n 1)"
        fi
    done < <(find "$dir" -maxdepth 1 -type f -name '*.vsix' -print0)
    return 0
}

setup_vscode() {
    local code
    link_vscode_settings

    if ! code="$(find_code_cli)"; then
        warn "VS Code CLI ('code') not found - skipping extensions. Install VS Code and re-run the installer."
        return 0
    fi
    install_vscode_extensions "$code"
    install_vscode_local_extensions "$code"
}
