# Read me before coding

Notes for anyone, human or LLM agent, about to change or test this app. Read `AGENTS.md` and `CONTRIBUTING.md` too; they win where this file disagrees.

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
