#!/bin/bash

# Captures the VS Code setup of THIS machine into the repo (configs/vscode):
# settings.json, keybindings.json, snippets and the extension list.
# Run it on the machine that has your real settings, review with `git diff`, then commit.
# Files that are already symlinks (= managed by the repo) are skipped.
# Afterwards, run install.sh to replace the originals with links to the repo files.

set -euo pipefail

DOTFILES_DIR="$HOME/.dotfiles"
# shellcheck source=lib/common.sh
. "$DOTFILES_DIR/lib/common.sh"
detect_os
# shellcheck disable=SC1090
. "$DOTFILES_DIR/platforms/$DOTFILES_OS/platform.sh"

dest="$CONFIG_DIR/vscode"
user_dir="$(platform_vscode_user_dir)"
mkdir -p "$dest/snippets"

# capture <file in the VS Code user dir> <file in the repo>
capture() {
    local from="$1" to="$2"
    if [ -L "$from" ]; then
        info "Skipping $(basename "$from"): already a link (managed by the repo)."
    elif [ -f "$from" ]; then
        cp "$from" "$to"
        info "Captured $(basename "$from")"
    else
        info "No $(basename "$from") found in $user_dir, skipping."
    fi
}

headline "Capturing VS Code settings from $user_dir"

capture "$user_dir/settings.json" "$dest/settings.json"
capture "$user_dir/keybindings.json" "$dest/keybindings.json"

if [ -d "$user_dir/snippets" ]; then
    while IFS= read -r -d '' file; do
        capture "$file" "$dest/snippets/$(basename "$file")"
    done < <(find "$user_dir/snippets" -maxdepth 1 \( -type f -o -type l \) \( -name '*.json' -o -name '*.code-snippets' \) -print0)
fi

if code="$(find_code_cli)"; then
    extensions="$("$code" --list-extensions </dev/null)" || die "Could not list the installed extensions."

    # Extensions shipped as .vsix (configs/vscode/vsix) are not on the Marketplace: keep them out of the list
    local_ids=""
    for vsix in "$dest"/vsix/*.vsix; do
        [ -f "$vsix" ] || continue
        if id="$(vsix_extension_id "$vsix")"; then
            local_ids="$local_ids$id"$'\n'
            info "Not listing $id (shipped as $(basename "$vsix"))"
        else
            warn "Could not read the extension ID of $(basename "$vsix")"
        fi
    done
    if [ -n "$local_ids" ]; then
        extensions="$(printf '%s\n' "$extensions" | grep -vixFf <(printf '%s' "$local_ids") || true)"
    fi
    {
        echo "# VS Code extensions - one ID (publisher.name) per line, '#' starts a comment."
        echo "# Installed by install.sh / install.ps1; pin a version with publisher.name@1.2.3."
        echo "# Regenerated from the installed extensions by tools/vscode-export.sh"
        printf '%s\n' "$extensions" | sort -f
    } > "$dest/extensions.txt"
    info "Captured $(printf '%s\n' "$extensions" | grep -c .) extension(s)"
else
    warn "VS Code CLI ('code') not found - extension list not updated."
fi

headline "Done. Review with 'git -C $DOTFILES_DIR diff' and commit when happy."
