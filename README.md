# ccpt - ComputerCraft Package Tool

ccpt is a small package manager for [CC:Tweaked](https://tweaked.cc/). It downloads Lua programs from this repository, tracks their versions and metadata, and adds installed programs to the ComputerCraft shell PATH.

## Requirements

- CC:Tweaked on Minecraft 1.20.1 or later
- The HTTP API enabled in the ComputerCraft server configuration
- Internet access from the in-game computer

## Installation

From a CC:Tweaked shell, install (or update) ccpt with a single command:

```lua
wget run https://raw.githubusercontent.com/GGQQmax/cc_package_tool/refs/heads/master/install.lua
```

Alternatively, download `ccpt.lua` manually:

```lua
wget https://raw.githubusercontent.com/GGQQmax/cc_package_tool/refs/heads/master/ccpt.lua
ccpt
```

After installation, ccpt is available through the shell. Installed packages are placed in `/ccpt/bin`; ccpt updates the shell PATH, registers shell tab-completion for itself and installed packages, and adds startup hooks at `/startup/99_ccpt_path.lua` and `/startup/99_ccpt_completion.lua` so everything remains available after reboot.

## Usage

```text
ccpt install <package> [package2 ...] [--force]
ccpt remove <package> [package2 ...] [--force]
ccpt list
ccpt help
```

- `install` downloads one or more packages and automatically installs any declared dependencies. Package names do not need a `.lua` suffix.
- `--force` or `-f` reinstalls a package (including downgrades) on `install`, or forces removal of a package still required by other installed packages on `remove`.
- `remove`, `rm`, and `uninstall` remove one or more installed packages.
- `list` or `ls` shows installed packages, versions, dependencies, descriptions, and missing files.
- `help`, `-h`, and `--help` display command usage.

### Examples

Install one or more packages:

```lua
ccpt install ccvi
ccpt install ccvi ccfetch
```

Force a reinstall:

```lua
ccpt install ccvi --force
```

List, remove, or uninstall packages:

```lua
ccpt list
ccpt remove ccvi
ccpt uninstall ccfetch
```

## Available packages

| Package | Command | Description |
| --- | --- | --- |
| `ccvi` | `ccvi <filename>` | Vim-like text editor with syntax highlighting |
| `ccfetch` | `ccfetch` | GUI system information and peripheral display (depends on `ccluaframeform`) |
| `sampleform` | `sampleform` | CC-LuaFrameForm example GUI (depends on `ccluaframeform`) |
| `ccluaframeform` | *(library)* | CC-LuaFrameForm UI framework library for CC:Tweaked |

## Files and directories

| Path | Purpose |
| --- | --- |
| `/ccpt.lua` | Main ccpt program downloaded during installation |
| `/ccpt/bin` | Installed package scripts |
| `/.ccpt/installed.json` | Installed package database |
| `/startup/99_ccpt_path.lua` | Startup hook that restores `/ccpt/bin` in the shell PATH |
| `/startup/99_ccpt_completion.lua` | Startup hook that registers shell tab-completion for `ccpt` and installed packages |

## Package repository

Packages are Lua scripts in [`repo/`](repo/). To publish package metadata, place header tags near the top of the script:

```lua
-- @version 1.0.0
-- @description A short description
-- @author Your name
-- @dependence ccluaframeform
-- @completion choice:pwd,cat,touch,head,tail,grep,wc file...
```

Multiple dependencies can be listed on separate `-- @dependence` lines or separated by spaces/commas on the same line. Package filenames must contain only letters, numbers, `_`, or `-`, followed by `.lua`. The script must be available at `repo/<package-name>.lua` on the repository's `master` branch.

### Shell tab-completion (`-- @completion`)

Packages can declare CC:Tweaked shell tab-completion using `-- @completion <spec>` with space-separated positional argument tokens. Append `...` (or `*`) to repeat a completer for remaining arguments (`many = true`):

- `file`, `dir`, `dirOrFile`, `program`, `programWithArgs`, `peripheral`, `side`, `setting`, `help`, `command`
- `choice:a,b,c` (or `choice:a|b|c`) for a fixed list of choices
- `none` (or `-`) to skip completion for an argument position (e.g. `-- @completion none file...` for `grep <pattern> <file...>`)