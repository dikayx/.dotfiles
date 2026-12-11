# 🏡 Feel like home on any machine

macOS · Linux Mint · Windows 11 — one repository, one command.

> [!IMPORTANT]
> The configurations and scripts in this repository are **HIGHLY PERSONALIZED** to my own preferences and workflows. If you decide to use them, please be aware that they will **MODIFY** your current system, potentially making some changes that are **IRREVERSIBLE** without a fresh installation of your operating system.

## One-click-setup

**macOS / Linux Mint**

```bash
curl -fsSL https://raw.githubusercontent.com/dikayx/.dotfiles/main/setup.sh | bash -s -- -hn "My-Host" -gn "John Doe" -ge "<your_mail>@example.com"
```

**Windows 11** (PowerShell, run as a normal user — the hostname step asks for admin rights by itself)

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/dikayx/.dotfiles/main/setup.ps1))) -Hostname "My-PC" -GitUsername "John Doe" -GitEmail "<your_mail>@example.com"
```

All arguments are optional.

<details>
<summary>Arguments</summary>

| Unix (`install.sh`)         | Windows (`install.ps1`)    | Meaning                                                        |
| --------------------------- | -------------------------- | -------------------------------------------------------------- |
| `-hn`, `--hostname <name>`  | `-Hostname <name>`         | Set the hostname (Windows: max. 15 chars, restart required)    |
| `-gn`, `--gitname <name>`   | `-GitUsername <name>`      | Git user name (stored in the untracked `~/.gitconfig.local`)   |
| `-ge`, `--gitemail <mail>`  | `-GitEmail <mail>`         | Git user email (same)                                          |
| `-h`, `--help`              | `Get-Help .\install.ps1`   | Help                                                           |
| –                           | `-NoTweaks`                | Windows only: skip dark mode / Explorer tweaks                 |
| –                           | `-NoClassicContextMenu`    | Windows only: keep the new Windows 11 context menu             |

</details>

---

<details>
<summary>How it is organized</summary>

```
setup.sh / setup.ps1        Bootstrap: install git, clone to ~/.dotfiles, hand over
install.sh / install.ps1    Entry points, run the same sequence of steps on every OS
lib/                        Shared helpers (common.sh, common.ps1)
configs/
  common/                   All OSes:        .gitconfig, .vimrc
  unix/                     macOS + Linux:   .zshrc, .tmux.conf, .config/ghostty/config
  macos/ linux/ windows/    One OS only:     .zprofile, .zshrc.os, .gitconfig.os, profile.ps1
platforms/
  macos/                    platform.sh, Brewfile, Predawn.terminal
  linux/                    platform.sh, packages.apt, flatpaks.txt, predawn.dconf
  windows/                  platform.ps1, packages.txt, predawn.scheme.json, terminal-defaults.json
fonts/                      Bundled fonts (Source Code Pro, OFL) - installed per user, no admin rights
configs/vscode/             VS Code: settings.json, keybindings.json, snippets/, extensions.txt (all OSes)
scripts/                    cleanup / chkdsk (.sh for macOS + Linux, .ps1 for Windows), clipcopy
tools/                      gen-terminal-themes.py, vscode-export.sh / .ps1
```

**Steps** (`install.sh` / `install.ps1`): hostname → OS preparation → link configs → Git identity → packages → fonts → VS Code → Vim plugins → terminal profile → (Windows: tweaks). The OS specific parts are the `platform_*` functions in `platforms/<os>/platform.sh` (and their PowerShell twins in `platform.ps1`).

**Config layering.** Every file from `configs/common`, `configs/unix` and `configs/<os>` is linked into `$HOME`, mirroring its folder layout (`configs/unix/.config/ghostty/config` → `~/.config/ghostty/config`; only paths starting with a dot are linked, and Windows only uses `common` and `windows`). Shared files pull in their OS-specific part through a small include:

- `.gitconfig` → `~/.gitconfig.os` (credential helper) and `~/.gitconfig.local` (identity from the CLI arguments)
- `.zshrc` → `~/.zshrc.os` (`bubu`, `l`, `ll`)

Because identity lives in `~/.gitconfig.local`, the tracked `.gitconfig` is never modified. Use `git config --file ~/.gitconfig.local user.name "..."` instead of `--global` to change it later.

**Clipboard.** Vim and tmux copy through `scripts/clipcopy` (`pbcopy`, `wl-copy`, `xclip`, …) — on Windows Vim uses `clip`.

**Terminal theme & font.** `tools/gen-terminal-themes.py` is the single source of truth for how every terminal looks. The colors come from `platforms/macos/Predawn.terminal`, the font (Source Code Pro, SemiBold) from the `FONT` block in the script. Run it after changing either and it regenerates the Terminal.app font entry, the gnome-terminal profile and the Windows Terminal defaults. Ghostty is the exception: it has its own hand-written config (`configs/unix/.config/ghostty/config`). The fonts themselves live in `fonts/` and are installed by `install_bundled_fonts` (macOS `~/Library/Fonts`, Linux `~/.local/share/fonts/dotfiles`) or `Install-PlatformFonts` (Windows per-user fonts).

**VS Code.** `configs/vscode/` is linked into the VS Code user folder (macOS `~/Library/Application Support/Code/User`, Linux `~/.config/Code/User`, Windows `%APPDATA%\Code\User`), and every ID in `extensions.txt` is installed through the `code` CLI (already installed ones are skipped). One `settings.json` serves all three systems: OS specific values use VS Code's `.osx` / `.linux` / `.windows` setting variants, keybindings can use `mac` / `linux` / `win` keys. Because the files are links, changing a setting in VS Code edits the repo file directly (on Windows without Developer Mode they are copies, so re-run the installer). Existing files are backed up as `*.bak`. To record newly installed extensions or capture settings from a machine that is not linked yet, run `tools/vscode-export.sh` (Windows: `tools/vscode-export.ps1`) and review with `git diff`. If you use VS Code's own *Settings Sync*, turn it off for settings, otherwise the two will compete.

**Adding a package:** macOS → `Brewfile`, Linux Mint → `packages.apt` / `flatpaks.txt`, Windows → `packages.txt` (winget IDs).

</details>

<details>
<summary>Manual setup</summary>

> `setup.sh` / `setup.ps1` are meant to be used as shown above. To set things up by hand, clone the repo to `~/.dotfiles` (the path is expected by the aliases and the Vim/tmux clipboard setup).

**macOS / Linux Mint**

```bash
# macOS: xcode-select --install     Linux Mint: sudo apt install git
git clone https://github.com/dikayx/.dotfiles.git ~/.dotfiles && chmod +x ~/.dotfiles/*.sh ~/.dotfiles/scripts/*
~/.dotfiles/install.sh -hn "My-Host" -gn "John Doe" -ge "<your_mail>@example.com"
```

**Windows 11**

```powershell
winget install Git.Git   # then reopen the shell
git clone https://github.com/dikayx/.dotfiles.git $HOME\.dotfiles
powershell -ExecutionPolicy Bypass -File $HOME\.dotfiles\install.ps1 -Hostname "My-PC" -GitUsername "John Doe" -GitEmail "<your_mail>@example.com"
```

> **Windows symlinks:** enable *Developer Mode* (Settings → System → For developers) so configs can be symlinked. Without it the installer copies the files instead and you need to re-run it after updating the repo.

> **Note:** I recommend using your GitHub email address and name here.

</details>
