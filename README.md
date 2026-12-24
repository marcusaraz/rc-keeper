# rc-keeper

English · [Türkçe](README.tr.md)

A small macOS tool that keeps your recent **Claude Code** conversations reachable through
**Remote Control** (from the Claude app on your phone, or from Claude on another computer), even after your Mac restarts or Claude Desktop
quits or updates. It needs no action from you.

> Unofficial community project. It is not made by or affiliated with Anthropic. It only runs the
> official `claude` command line tool.

## Why

Remote Control lets you continue a Claude Code session from another device, but only while the
session's process is running on the Mac. When Claude Desktop quits or updates, or the Mac
restarts, those sessions disappear from your other devices until you open them again at the Mac.
rc-keeper reopens them in the background, so a home Mac (for example an always-on Mac mini)
stays reachable.

## How it works

- A LaunchAgent starts `rc-keeper run` at login and scans once a minute.
- It reads Claude Code's live process registry (`~/.claude/sessions/*.json`) to learn which
  conversations are open in Claude Desktop or in a terminal.
- If a conversation closed **because its app went away** (Desktop quit or updated, or the Mac
  restarted), rc-keeper reopens it in its own tmux session, in the conversation's folder:
  `claude --resume <id> --remote-control "<title>" --no-chrome`.
  No message is sent; the session just waits.
- A conversation you closed yourself inside the app (while the app kept running) is not reopened.
- **No duplicates:** when a conversation that rc-keeper is running is opened in Desktop or a
  terminal, rc-keeper closes its own copy within a minute. Desktop always wins.
- A session that drops is restarted: right away the first time, then with growing delays
  (up to 30 minutes).
- A session stuck at a startup question (for example "Do you trust this folder?") is never
  answered automatically. It is shown as waiting for input so you can answer it yourself.

Selection (defaults): up to 8 sessions with activity in the last 7 days, most recent first.
Pinned sessions are always included, excluded ones never. All of this is configurable.

## Menu bar app

`RC Keeper.app` puts an antenna icon in the menu bar. A number with `!` next to it means that many
sessions are waiting for your answer. Click the icon to see:

- the conversations you can reach over Remote Control, and whether rc-keeper or Desktop keeps each one open,
- **Trust folder** / **Don't trust** buttons when a session waits at the folder-trust question, with the
  folder shown. Your click is the answer: rc-keeper checks that exactly this question is on screen and
  that your choice is selected before it presses Enter. Other questions get an **Answer…** button that
  opens Terminal, where you answer,
- a menu per session: pin, stop, restart, never open, show folder,
- settings: how many sessions (or **Keep all recent sessions open**: every session from the chosen
  number of days, up to 50), how many days back, show the icon at login,
- stop or start the service, open the log.

Automated sessions are not opened: finished runs of scheduled tasks you never wrote in, and sessions
started by a program (`claude -p`, the SDK, a bot) that you have not opened in an app. Pin one to
keep it open, or open them all:
`rc-keeper config open_automated true`.

The app is a thin shell: it only runs `rc-keeper` commands (`status --json`, `pin`, `config` …).
Quitting the app does not stop the service.

## Requirements

- macOS 13 or later, `/usr/bin/python3` (Xcode Command Line Tools)
- Claude Code CLI (`claude`), signed in
- tmux: `brew install tmux`
- To build the menu bar app: Swift (Xcode or Command Line Tools). Optional.

## Install and uninstall

### Install

```bash
brew install tmux                     # if you do not have it yet
git clone https://github.com/marcusaraz/rc-keeper.git
cd rc-keeper
./install.sh
```

`install.sh`:

1. Builds the menu bar app, signs it and copies it to `/Applications/RC Keeper.app`
   (`~/Applications` if `/Applications` is not writable).
2. Copies the core to `~/Library/Application Support/rc-keeper/` and links the `rc-keeper`
   command into `~/.local/bin`.
3. Installs the background service (`~/Library/LaunchAgents/local.rc-keeper.plist`), which starts
   at every login.
4. Opens the app. On first launch it adds itself as a login item, and its icon appears in the
   menu bar.

When macOS asks whether RC Keeper may access your Documents folder or an external volume, allow it
(see [Folder access](#folder-access)).

To skip the menu bar app: `RC_KEEPER_NO_APP=1 ./install.sh`. To build only the app:
`app/build-app.sh`.

### Update

```bash
cd rc-keeper
git pull
./install.sh
```

Running `install.sh` again keeps your settings, state and log.

### Uninstall

```bash
cd rc-keeper
./uninstall.sh
```

`uninstall.sh` quits the app, stops the service and closes the Claude sessions rc-keeper opened
(its own tmux socket only). It then removes the app, the login item, the service, the `rc-keeper`
command, config, state and log. Your session transcripts (`~/.claude/projects/*.jsonl`) are never
touched.

Two things stay:

- The folder access you gave RC Keeper. Remove it in *System Settings > Privacy & Security* if you
  want.
- The cloned `rc-keeper` folder itself. Delete it by hand.

Do not uninstall by dragging the app to the Trash: the service runs through a program inside the
app, so it would keep restarting and failing, and the config would stay behind. Use
`./uninstall.sh`.

### Start automatically after a restart

For the Mac to come back on its own after a restart: turn on *System Settings > Users & Groups >
Automatically log in as*. This is not available while FileVault is on; then rc-keeper starts once
you log in. In *Energy* settings, turn off sleep and turn on *Start up automatically after a power
failure*.

### Folder access

macOS asks once whether **RC Keeper** may access your Documents folder or a removable volume.
Allow it: Claude Code cannot start a session in a folder it cannot read. The service runs through
a small program inside the app (`rc-keeper-agent`) so that this access belongs to RC Keeper.

The app is signed ad-hoc by default, and macOS ties the access to that signature, so it asks again
after a rebuild. To sign with your own certificate and keep the access across updates:

```bash
echo "Developer ID Application: Your Name (TEAMID)" > ~/.config/rc-keeper/sign-identity
./install.sh
```

Running sessions can lose this access even while the permission is still on. rc-keeper checks for
that at every scan. When it happens, it stops trying to open sessions there, marks them `no access`
and shows **No access to …** in the panel with a **Restart sessions** button
(`rc-keeper restart --sessions`). That closes and reopens all sessions rc-keeper keeps open, so it
never does it on its own.

## Commands

| Command | What it does |
| --- | --- |
| `rc-keeper status [--json]` | live, starting, failed and waiting sessions |
| `rc-keeper scan --dry-run` | shows what it would open or close, without doing it |
| `rc-keeper start` / `stop` / `restart` | the service (with its sessions) |
| `rc-keeper start\|stop\|restart <session>` | one session |
| `rc-keeper restart --sessions` | closes and reopens all its sessions, keeps the service running; fixes lost folder access |
| `rc-keeper pin\|unpin\|exclude\|include <session\|folder>` | selection lists |
| `rc-keeper config [key [value]]` | show or change settings: `max_sessions`, `keep_all`, `open_automated`, `max_age_days`, `interval_seconds`, `restore_closed_app_sessions`, `chrome`, `permission_mode` |
| `rc-keeper attach <session>` | attach to a session's terminal to answer a question (detach with Ctrl-b d) |
| `rc-keeper answer <session> trust\|exit` | answer the folder-trust question with your choice |
| `rc-keeper logs [-f]` | log |

`<session>` is a session ID or a prefix of it (`status` shows the first 8 characters).

## Files

- Config: `~/.config/rc-keeper/config.json` (documented in `DEFAULT_CONFIG` at the top of the script)
- State: `~/.local/state/rc-keeper/`
- Log: `~/Library/Logs/rc-keeper/rc-keeper.log` (1 MB × 5, rotating)
- tmux: a separate socket (`tmux -L rc-keeper`); your own tmux sessions are not touched.
- Menu bar app: `/Applications/RC Keeper.app` (or `~/Applications` if `/Applications` is not writable)

## Security and limits

- Session logs (`~/.claude/projects/**/*.jsonl`) are only read, never changed, moved or deleted.
  Under `~/.claude/sessions` only `*.json` files are read. No tokens, keys or cookies are read or stored.
- No permission-loosening flags are used. Sessions open in your normal Claude Code permission mode;
  `bypassPermissions` is rejected in the config.
- Startup questions such as folder trust are never answered by the tool.
- Sessions get only a few basic environment variables (`HOME`, `PATH`, `LANG` …).
- No direct requests to Anthropic. The network check uses `scutil -r`; no HTTP request is made.
- `--resume` makes one quota check at startup and writes a 0-token synthetic line to the log.
  Idle sessions make no model calls.
- Each resumed session uses roughly 350 MB of memory, including its MCP servers.
- A reopened session may show up as a new entry on your other devices.

## License

[MIT](LICENSE)
