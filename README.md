# Omarchy Workspace Layouts

An Omarchy shell (Quickshell) bar plugin that saves, restores, and closes your
Hyprland workspace window layout — a "windows" icon in the bar with a popup
menu: **Save Workspaces**, **Restore Workspaces** and **Close Workspaces**, with
the actions of Omarchy's System menu below them. Closing and every system action
ask for confirmation first.

![The menu with a saved layout, the list of commands shown before restoring it, and the question asked before shutting down](preview.png)

The popup also previews the saved layout — one row per workspace listing what
runs on it — so **Restore** isn't a blind action, and it's disabled until
something has been saved.

## How it works

- **Save** walks `hyprctl clients` and records each window's workspace,
  window class, and launch command to
  `~/.local/state/omarchy/workspace-layouts/saved.json`.
  - For Ghostty and foot terminal windows, it walks the process tree to
    capture what's actually running inside the terminal (e.g. `btop`), not
    just how the terminal itself was launched. It stops at the first program
    that isn't a shell, so a program's helper processes aren't mistaken for
    it, and records the folder the terminal is in.
  - Saving with no windows open keeps the existing layout, and each save keeps
    the one before it as `saved.previous.json`.
  - A process can rewrite its own `/proc/PID/cmdline` into one space-joined
    string instead of proper NUL-separated argv (seen with Microsoft Edge);
    Save detects and re-splits that.
  - Installed Omarchy web apps (Discord, Notion, WhatsApp, etc. — anything
    with a `~/.local/share/applications/*.desktop` entry whose `Exec=` calls
    `omarchy-launch-webapp <url>`) are matched by window class and saved as a
    direct `<browser> --app=<url>` launch instead of raw captured argv, so
    a webapp window doesn't get saved as an indistinguishable copy of a
    plain browser window sharing the same process.
  - A terminal running Claude Code is saved with the conversation it has open,
    and restored with `claude --resume <id>`. Its opening prompt isn't sent
    again. Press Save again after starting a new conversation; one that has
    since been deleted is replaced by a new session, and one already open
    anywhere isn't opened twice.
- **Restore** opens whatever is missing from the saved layout, each on its
  saved workspace. A window already open on its saved workspace isn't opened
  again; windows match on workspace, class and the command after `-e`. An app
  moved to another workspace counts as missing.
  - Browsers and many other apps hand a launch to a copy of themselves that is
    already running (Chrome stays in the background with no window open), so
    the "silent workspace" rule on the launched process never reaches the one
    creating the window. Restore therefore also sets an `hl.window_rule`
    matching each app's window class, and switches it off once the window
    appears, or after 20 seconds. Terminals don't need it.
  - Windows of one app on different workspaces are opened in turn, as such a
    rule can only point to one workspace at a time.
  - It lists the exact commands first and runs nothing until you choose
    **Open**. If anything has changed by then, it opens nothing.
  - **Reopen terminal programs** is off by default: terminals then open as plain
    shells in their folders. Switch it on to also rerun what was running in
    them, including Claude Code conversations. Check the list before opening,
    as a command that was safe to run once may not be safe to run again.
  - The saved layout is checked before use. If it's over 64 KiB or anything in
    it isn't valid, nothing is opened.
  - From a terminal, `omarchy-workspace-layout-restore` lists the commands and
    asks. Add `--with-programs` to rerun terminal programs, `--yes` to skip the
    question, or `--dry-run` to only print the entries.
- **Close** closes every window on the normal (non-special) workspaces.
- **Screensaver, Lock, Suspend, Hibernate, Logout, Reboot, Reboot to BIOS and
  Shutdown** run the same commands as Omarchy's System menu. Suspend, Hibernate
  and Reboot to BIOS only show on machines that support them. They don't save
  the layout: choose **Save Workspaces** first to restore it afterwards.

## Requirements

Tested on Omarchy 4.6. The scripts use `bash`, `jq`, `hyprctl`, `pgrep`,
`flock`, `xdg-settings` and Omarchy's own commands, all of which come with it.

They need Hyprland's Lua-based `hyprctl dispatch` API
(`hl.dsp.window.close(...)`, `hl.dsp.exec_cmd(...)`) — see
`/usr/share/hypr/stubs/hl.meta.lua` for the reference. Classic
`hyprctl dispatch <dispatcher> <args>` syntax will not work here.

## Install

```bash
omarchy plugin add https://github.com/pathogen-dev/omarchy-workspace-layouts.git --enable
```

Update it later with:

```bash
omarchy plugin update io.github.pathogen-dev.workspace-layouts
omarchy restart shell
```

The scripts live in the plugin's own `bin/`. To run them from a terminal too:

```bash
ln -s ~/.config/omarchy/plugins/io.github.pathogen-dev.workspace-layouts/bin/* ~/.local/bin/
```

The saved layout stays on your machine, in
`~/.local/state/omarchy/workspace-layouts/`, readable only by you. It holds the
full launch command of each window, including anything sensitive passed on a
command line, whether or not terminal programs are reopened.

## Remove

```bash
omarchy plugin remove io.github.pathogen-dev.workspace-layouts
```

If you linked the scripts, remove those links, and the saved layouts if you no
longer want them:

```bash
rm ~/.local/bin/omarchy-workspace-layout-{save,restore,close}
rm -r ~/.local/state/omarchy/workspace-layouts
```

## Known limitations

- Per-window terminal command capture relies on each terminal window being a
  distinct process. If your terminal uses `--gtk-single-instance` (Ghostty's
  default), multiple terminal windows share one PID and can't be told apart —
  Save falls back to a plain terminal for all of them in that case. Fix: drop
  `--gtk-single-instance` from the terminal's launch command (e.g. via a user
  override of its `.desktop` file's `Exec=` line, with
  `DBusActivatable=false`).
- foot windows opened through `footclient` share the server's process, so they
  come back as plain terminals when there are several.
- Other terminals, such as Alacritty and Kitty, are reopened with the command
  they were launched with, not what was running in them.
- A terminal restored with a program running closes when that program exits.
- Browser windows are restored in the browser's last used profile, as a window
  doesn't show which one it belongs to. Webapp windows do, and keep theirs.
  Tabs aren't saved.
- Window position/size and floating state aren't restored — only which
  workspace a window belongs to.
- Sandboxed apps (Flatpak/Snap/AppImage) and tray-only/no-window apps aren't
  handled — the former often expose a meaningless host-side command, and the
  latter never appear in `hyprctl clients` at all.

## Support

A personal project, shared as is. Issues and pull requests may go unanswered;
forks are welcome.

## About

By [pathogen-dev](https://github.com/pathogen-dev) and Claude, Anthropic's AI
assistant.

## License

[MIT](LICENSE)
