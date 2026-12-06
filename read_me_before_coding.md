# Read me before coding

Notes for anyone, human or LLM agent, about to change or test this app. Read `AGENTS.md` and `CONTRIBUTING.md` too; they win where this file disagrees.

## How to test a change

Three layers, in this order. Don't start the next while the one before fails.

1. **Unit and widget tests:** `flutter test`. No network.
2. **CLI end-to-end:** `zedu.exe --cli <command>`, against the real staging backend, no window. Catches API, parsing, sign-in and data-store bugs without the UI in the way.
3. **GUI end-to-end:** `zedu.exe --guitest <script.yaml>`, the real app driven from inside itself.

## Testing against the backend: `--cli`

`zedu.exe --cli <command> [values] [options]` runs one command with **no window** and exits. It uses the same providers and repositories as the app (`lib/cli/`), so the answer is what the screens would get. Never add a CLI-only path to the backend: a command calls what the GUI calls.

- **Debug builds only.** Release builds ignore `--cli`. On Windows the runner keeps the window hidden for the whole run (`windows/runner/main.cpp`).
- **Same session as the debug app.** `--login` stores the token where the debug GUI looks, and `--logout` signs that out too.
- **Output.** The result is JSON on stdout; a failure is `{"error": ..., "exit_code": n}` on stderr. The engine and some plugins print their own lines to stdout as well, so pass `--out <file>`: the JSON alone also goes there. Scripts read that file.
- **Exit codes:** `0` ok, `1` the command failed (server error, unknown id), `2` wrong command line, `3` not signed in.
- **Logs:** `--verbose` copies the app's own `AppLogger` lines to stderr.
- `--org <id>` picks the workspace, switching to it the way the workspace switcher does.
- `--api <url>` runs against another backend, such as the local stack (`http://localhost:8080/api/v1/`), with realtime at that host's `/centrifugo/connection/websocket`. Its session is kept apart from the default backend's, so signing in there leaves the staging session alone.
- `--session <name>` keeps a session of its own, so several CLIs can be signed in as different accounts at once. Without it every run shares the debug app's session.
- Switches such as `--off`, `--focused` or `--permanent` take no value. Put them before another `--option` or at the end, not before a value.

### The shell: `--cli --shell`

`zedu.exe --cli --shell [--session <name>] [--api <url>] [--input <file>] [--out <file>]` keeps one app running with no window and reads one command per line: from stdin, or from `--input <file>` as lines are added to it. Every command above works without its `--` (`send-dm <id> "hello there"`; quotes keep words together). It starts what the running app starts, the DM and channel pollers and realtime, and it runs the app's own notification rules on every message. A banner the app would show is printed instead of shown.

Each output line is one JSON object, with a `type`:

| `type` | When |
|---|---|
| `ready` | Started; the signed-in user and workspace. |
| `result` / `error` | The answer to one command, with its `line` number. |
| `banner` | A notification the app showed: `kind` (dm, channel, thread), title, body, ids, `grouped`. |
| `decision` | A message the app held back, and why (`reason`, e.g. `channelMuted`, `conversationOpen`). |
| `connection` | Realtime connected or dropped. |
| `bye` | Stopped. |

Shell commands on top of the CLI's own:

| Command | Does |
|---|---|
| `focus on\|off` | Whether the window counts as focused (off at start). |
| `open dm <channel id>` / `open channel <id> [name]` / `open thread <channel id> <message id>` / `close` | What is on screen, set through the same providers the screens use. |
| `wait <seconds>` | Lets events arrive. |
| `banners` | Every banner so far. |
| `quit` | Stops. |

Run one in a terminal and type into it, or drive several from a script, as `test/e2e/notifications_multi.ps1` does.

Commands added for it, usable on their own too: `--workspaces --refresh`, `--workspace-create <name>` (creates and switches to it), `--workspace-invite <email>[,<email>...] [--role <role>]`. `--send-dm`, `--send-channel` and `--channel-reply` now send @mentions the way the composer does.

Run `--cli --help` for the full list. The main commands:

| Command | Does |
|---|---|
| `--auth-status` | Whether a session is stored, and whose. |
| `--login --credentials-file <file>` | Signs in with `EMAIL=` / `PASSWORD=` from the file (values never printed). |
| `--logout` | Signs out. |
| `--workspaces` | The workspaces and the selected one. |
| `--channels` / `--channel-messages <id> [--page n]` | Channel list / a page of a channel's history, newest first. |
| `--dms` / `--dm-messages <channel id> [--page n]` | DM list as the sidebar shows it (`started: false` rows have no channel yet) / a page of a DM's history. |
| `--dm-open <participant id>` | Opens or starts a DM, as clicking it does; prints the channel id. |
| `--send-dm <channel id> <text>` / `--send-channel <channel id> <text>` | Sends a message. |
| `--delete-dm <channel id> <message id>` | Deletes one of your DM messages. |
| `--db-status` | The local message store: file, size, and each stored conversation. |
| `--sync-dm <id> [--pages n]` / `--sync-channel <id> [--pages n]` | Fetches the newest pages into the store, through the same code the chat screens use to save what they load. |
| `--cached-messages <id> [--limit n]` | Reads a history from the store only. |

The rest of the app has commands too, grouped by feature in `lib/cli/commands/`. `--cli --help` lists each one with its values:

| File | Covers |
|---|---|
| `channel_commands.dart` | `--channel-*`: create, info, update, archive/unarchive, join/leave, members, export, message edit/delete, thread replies, reactions, unread. |
| `conversation_commands.dart` | `--dm-conversations`, `--dm-message`, `--dm-search`, `--dm-edit`, `--dm-pin`, `--dm-forward`, `--search-messages`, `--threads`, `--inbox`, `--later-*` (list, save, locate, remove by message id or `saved_id`). |
| `files_commands.dart` | `--files`, `--folders`, `--file-*` (upload, details, info, preview, download, rename, move, share, pin/unpin, delete `[--permanent]`), `--folder-*`. |
| `account_commands.dart` | `--profile[-update]`, `--notification-prefs[-set]`, `--security-sessions`, `--login-audit`, `--org-profile`, `--team-members`, `--team-member-remove`, `--roles`, `--billing`, `--credit-*`, `--people`, status and presence, `--buzz-meeting-create`. |
| `notification_commands.dart` | `--notify-watch [--seconds n] [--open <channel id>] [--focused] [--raw]` listens to the realtime events in every workspace and says, for each one, whether the desktop would show a banner and why not (the app's own `NotificationService.decide`). Also `--notify-dnd <minutes\|off>`, `--notify-mute-sender <user id> [--off]` and `--channel-notify <channel id> [--level all\|mentions\|channels] [--muted true\|false]`. |

A command body calls the repository through `cliApi` (for calls that throw) or `cliResult` (for calls that return a `Result`), so a server failure becomes exit code 1 with the app's own message.

Running one by hand (PowerShell):

```powershell
$p = Start-Process build\windows\x64\runner\Debug\zedu.exe -ArgumentList '--cli','--dms','--out',"$env:TEMP\dms.json" `
    -NoNewWindow -Wait -PassThru -RedirectStandardOutput "$env:TEMP\o.txt" -RedirectStandardError "$env:TEMP\e.txt"
"Exit: $($p.ExitCode)"; Get-Content "$env:TEMP\dms.json"
```

### The end-to-end scripts

`test/e2e/<feature>.ps1` run commands and check the JSON. `_helpers.ps1` has `Invoke-ZeduCli`, `Assert-Exit`, `Assert-That`, `Skip-Test` and `Write-Summary`. Each script prints `[PASS]`, `[FAIL]` or `[SKIP]` lines and a summary, and exits 1 if anything failed.

```powershell
.\test\e2e\run_all.ps1        # every suite; auth.ps1 first
.\test\e2e\dms.ps1            # one suite
```

They sign in with the staging test account (see Signing in below; override with `-CredentialsFile` or `$env:ZEDU_TEST_CREDENTIALS`). Without the file, signed-in checks are skipped, not failed. `auth.ps1` signs out and back in, and leaves the account signed in. `dms.ps1` sends one message, to the test account's own note-to-self DM. `channels.ps1` posts only when given `-SendTo <channel id>`, because channels are shared.

- `account.ps1`: profile, notification preferences, sessions, roles, billing, credits, people, status. Round trips put every value back.
- `conversations.ps1`: DM edit/pin/forward/search, threads, inbox and Later, all in the note-to-self DM.
- `files.ps1`: uploads a small file, then renames, moves, shares, pins and deletes it, plus a folder.
- `notifications.ps1`: needs the **local stack** (`D:\Code\zedu\zedu-stack`) and its two accounts in `test-accounts.env` (`-StackCredentialsFile` or `$env:ZEDU_STACK_CREDENTIALS`); it skips when the stack is down. It makes a new workspace with both accounts, has the second one send DMs, mentions and thread replies through the API, and checks with `--notify-watch` what the desktop does with each. The rules it checks are in `docs/NOTIFICATIONS.md`, and its skips are the gaps listed there. It takes about 10 minutes; `run_all.ps1` runs it too. Set `$env:ZEDU_NOTIFY_KEEP` to a folder to keep every watch's events.
- `notifications_multi.ps1`: also needs the **local stack**. It starts three shells (Alice, Bob, and Alice on a second device), each with its own `--session`. Alice makes a workspace and invites Bob; Bob and Alice then send DMs, @mentions, @channel and thread replies to each other **through the CLI only**, and the script reads which banners each shell printed. It covers what is on screen, focus, *Mentions* and *Nothing*, channel and sender mute, DND, grouping, edits, reactions and another workspace. It prints a table of every scenario and whether the notification arrived, and writes it to `%TEMP%\zedu-notifications-multi-report.json`. Accepting the invite is the one step done through the API, because the app can't accept invites yet. Each shell's input and output stay in `%TEMP%\zedu-multi-<id>`.
- `channel_admin.ps1`: runs in the test account's **own** workspace (the one named after the user), since it may not create channels in the shared one. It switches there with `--org` and switches back at the end.

Some checks are `[SKIP]` with a reason, because zedu-be doesn't do what the app asks yet. They are backend gaps, not app bugs: `PATCH /profile` can't clear a field, a presence change isn't kept, `GET /organisations/<unknown id>` and its `/roles` answer with the caller's own org, `PATCH /channels/<id>` doesn't save the topic, and archiving is refused even for the channel's owner. Turn a skip back into a check once the backend is fixed.

When you add a command: put it in `cliCommands` (`lib/cli/cli_commands.dart`), give it a stable JSON shape in `cli_json.dart`, cover the parsing in `test/unit/cli/`, and add checks to the feature's script.

## The local message store

Every DM and channel history the app loads is kept in a SQLite file per signed-in user (`<app support>/message_store/<user id>.sqlite`; `--cli --db-status` prints the path). Opening a conversation shows the stored newest page at once, then the server's page replaces it. The code:

- `lib/core/message_store/`: `MessageStore`, the SQLite layer. It keeps the server's JSON unchanged, keyed by conversation and message id. Each newest page saved replaces what was stored for its span, so edits and deletions made elsewhere are picked up. When the server has nothing older, the span is the whole history. An empty page removes nothing.
- `lib/features/message_cache/`: `MessageCache` (DM maps and `ChannelMessage`s to and from the store, keyed `dm:<id>` / `channel:<id>`), `messageCacheProvider` (one store per user, `null` in tests and while signed out), and `MessageSyncService` (used by `--sync-*`).
- `ChatHistoryNotifier` (DMs) and `ChannelHistoryNotifier` save every page they fetch and read the stored page first. A channel view also has a `ChatHistoryNotifier` for its sends; it skips the store for known channels.
- Signing out deletes the user's file.

Check store changes with `test/e2e/message_store.ps1`, then `test/guitest/message_store/reopen_from_store.yaml`. That script proves a reopened channel and DM show the stored copy, using the "Showing N stored messages" debug log.

## Testing the running app: `--guitest`

**Never drive the desktop with computer use, synthetic mouse or keyboard input, or screen captures of other windows to test Zedu.** It takes over the user's screen. Debug from the command line first (unit and widget tests, the logs). When you need to see or exercise the real app, use the built-in GUI test runner: the app runs a YAML script of steps itself and exits.

How it works (`lib/core/guitest/guitest_runner.dart`):

- Only **debug and profile builds** honour the flag. Release builds ignore it.
- Taps are pointer events sent into Flutter's own gesture system, and screenshots come from Flutter's layer tree. Nothing touches the real mouse, keyboard or screen, and the user can keep working. A Zedu window does open while the script runs.
- A test run skips the single-instance check, so it can run next to the user's own Zedu.
- Every step logs `[GUITEST] PASS`, `FAIL` or `SKIP` to stdout and to `<script folder>/<YYYY-MM-DD>.log`. Everything the app logs through `AppLogger` (API failures, exceptions) is copied in as `[APP] <level> <tag>: <message> | <error>`, which is usually where the real cause of a failure shows.
- On a failed step it saves `output/fail_step_<n>.png` next to the script and logs all visible text, so you can see what was on screen.
- The process exits **0** when every step passed, **1** when one failed and **2** when the script could not be read.

### Running a script

Build the debug app first (see your machine notes for any build environment the Windows build needs), then:

```powershell
$out = "$env:TEMP\guitest-out.txt"
$proc = Start-Process -FilePath "build\windows\x64\runner\Debug\zedu.exe" `
    -ArgumentList "--guitest", "test/guitest/dms/open_dm.yaml" `
    -NoNewWindow -Wait -PassThru `
    -RedirectStandardOutput $out -RedirectStandardError "$env:TEMP\guitest-err.txt"
"Exit: $($proc.ExitCode)"
Get-Content $out | Select-String "GUITEST|APP\]"
```

Always read the whole output, not just the exit code. Look at every screenshot a script saves before claiming a visual change works.

A debug `zedu.exe` that is already running (for example one hidden in the tray) locks the exe, and `flutter build windows` then fails. Close it before building. Ask the user first if you didn't start it.

Scripts live in `test/guitest/<feature>/`. Their logs and `output/` folders are gitignored. `threads/threads_and_later.yaml` opens Threads and Later from the rail and checks both load without an error.

### Script format

```yaml
steps:
  - type: wait_for
    target: logged_in
    timeout_ms: 30000
  - type: tap
    key: sidebar_dm_row_0
  - type: wait
    duration_ms: 3000
  - type: screenshot
    path: output/dm.png
  - type: expect_no_text
    text: Couldn't load messages.
```

Steps run in order. A failed step stops the run unless it has `continue_on_fail: true`. A step with `optional: true` logs `SKIP` when it fails and doesn't fail the run. A step with `when: logged_out` (or `when: logged_in`) runs only in that state and logs `SKIP` otherwise: use it for the sign-in steps. Don't make sign-in steps merely `optional`: when already signed in, "Login" text can still be found off-screen, and the next step would type the email into whatever text field comes first.

Widgets are found by `key` (a `ValueKey<String>`, i.e. `Key('name')` in the code), by exact `text`, or by `text_contains`. Add `index: n` to pick the nth match, and `under_key: <key>` to search only inside that widget (e.g. `under_key: sidebar_dm_list`). A match may be scrolled out of view: `tap` scrolls it in first. If a widget you need has no key, add a `Key('...')` to it in the code.

| Step | Parameters | Does |
|---|---|---|
| `wait` | `duration_ms` | Waits that long. |
| `wait_for` | `target: app_ready` or `logged_in`, or a `key` / `text` / `text_contains` matcher (add `gone: true` to wait for it to disappear); `timeout_ms` (default 10000) | Waits until the condition holds. `logged_in` means the router is on Home. |
| `tap` | matcher | Taps the centre of the widget. |
| `enter_text` | `field_index` (nth text field) or `key` (a text field under that widget); `value`, or `secret` + `credentials_file` | Sets the field's text. `secret` reads `KEY=value` from the file and never logs the value. |
| `expect_text` | matcher | Fails unless it is shown. |
| `expect_no_text` | matcher | Fails if it is shown. |
| `log_texts` | optional `under_key` | Logs every visible text, or the text under that widget. |
| `screenshot` | `path` (relative to the script) | Saves the app's current frame as a PNG. |
| `clear_log` | | Forgets the app log lines seen so far, for `expect_log`. |
| `expect_log` | `text_contains`; `timeout_ms` | Waits until an app log line since the start or the last `clear_log` contains the text. Use it to prove something happened inside the app, e.g. a history shown from the local store. |

### Signing in

The debug build talks to the staging backend (`API_BASE_URL` in `.env`). Scripts sign in with the staging test account, whose credentials file lives outside the repo: `D:/Code/zedu-scratch/staging-test-account.env` (`EMAIL=`, `PASSWORD=`). Never print, log or commit those values. Give the sign-in steps `when: logged_out` so a script works whether or not a session is already stored. See `test/guitest/dms/open_dm.yaml` for the full sequence.

### Adding to the runner

New step types go in `_runStep` in `guitest_runner.dart`. Keep the runner free of `features.dart` imports (`lib/core` must not import features). Reach app state through the widget tree or the router, and add a row to the table above.
