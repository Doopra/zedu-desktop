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

Running one by hand (PowerShell):

```powershell
$p = Start-Process build\windows\x64\runner\Debug\zedu.exe -ArgumentList '--cli','--dms','--out',"$env:TEMP\dms.json" `
unner\Debug\zedu.exe -ArgumentList '--cli','--dms','--out',"$env:TEMP\dms.json" `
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

When you add a command: put it in `cliCommands` (`lib/cli/cli_commands.dart`), give it a stable JSON shape in `cli_json.dart`, cover the parsing in `test/unit/cli/`, and add checks to the feature's script.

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

Scripts live in `test/guitest/<feature>/`. Their logs and `output/` folders are gitignored.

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

Steps run in order. A failed step stops the run unless it has `continue_on_fail: true`. A step with `optional: true` logs `SKIP` when it fails and doesn't fail the run; use it for steps that only apply in some states, such as signing in when already signed in.

Widgets are found by `key` (a `ValueKey<String>`, i.e. `Key('name')` in the code), by exact `text`, or by `text_contains`. Add `index: n` to pick the nth match. A match may be scrolled out of view: `tap` scrolls it in first. If a widget you need has no key, add a `Key('...')` to it in the code.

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

### Signing in

The debug build talks to the staging backend (`API_BASE_URL` in `.env`). Scripts sign in with the staging test account, whose credentials file lives outside the repo: `D:/Code/zedu-scratch/staging-test-account.env` (`EMAIL=`, `PASSWORD=`). Never print, log or commit those values. Mark the sign-in steps `optional: true` so a script works whether or not a session is already stored. See `test/guitest/dms/open_dm.yaml` for the full sequence.

### Adding to the runner

New step types go in `_runStep` in `guitest_runner.dart`. Keep the runner free of `features.dart` imports (`lib/core` must not import features). Reach app state through the widget tree or the router, and add a row to the table above.
