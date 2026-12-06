# CLI end-to-end: notifications between several running CLIs.
#
# Run: .\test\e2e\notifications_multi.ps1 [-Exe <zedu.exe>] [-Api <url>] [-StackCredentialsFile <file>]
#
# Starts one `zedu.exe --cli --shell` per account, each with its own
# --session, so each is signed in on its own and stays connected to
# realtime the way the app is. Every step is a CLI command typed into a
# shell: creating the workspace, inviting, channels, DMs, threads, mentions,
# settings, what is on screen. A shell prints each banner the app would
# show, and each notification it held back with the reason, as JSON lines.
#
# The one step the app can't do is accepting an emailed invitation (the link
# opens the web app), so the script does that the way a browser would:
# the token from Mailpit, posted for Bob.
#
# Needs the local Docker stack (D:\Code\zedu\zedu-stack) and two accounts in
# its test-accounts.env (EMAIL/PASSWORD for Alice, EMAIL_B/PASSWORD_B for
# Bob). Skipped without them. Ends with a table: each scenario, whether the
# rules in docs/NOTIFICATIONS.md say it should notify, and what arrived.
param(
    [string]$Exe = '',
    [string]$CredentialsFile = '',
    [string]$Api = 'http://localhost:8080/api/v1/',
    [string]$StackCredentialsFile = '',
    [string]$Mailpit = 'http://localhost:8025',
    # Seconds a receiver waits for a notification after each step.
    [int]$Settle = 7
)
. "$PSScriptRoot\_helpers.ps1"
$script:Exe = Get-ZeduExe $Exe

if (-not $StackCredentialsFile) {
    $StackCredentialsFile = if ($env:ZEDU_STACK_CREDENTIALS) { $env:ZEDU_STACK_CREDENTIALS } else { 'D:/Code/zedu/zedu-stack/test-accounts.env' }
}
$creds = @{}
if (Test-Path $StackCredentialsFile) {
    Get-Content $StackCredentialsFile | ForEach-Object {
        $k, $v = $_ -split '=', 2
        if ($k -and $v) { $creds[$k.Trim()] = $v.Trim() }
    }
}
$apiRoot = $Api.TrimEnd('/')
$stackUp = $false
try { Invoke-WebRequest "$apiRoot/../docs/index.html" -UseBasicParsing -TimeoutSec 5 | Out-Null; $stackUp = $true } catch {}
if (-not $stackUp -or -not $creds.EMAIL_B) {
    Skip-Test 'notifications between CLIs' 'needs the local stack at -Api and a credentials file with EMAIL_B/PASSWORD_B'
    Write-Summary 'notifications_multi'
}

$work = Join-Path $env:TEMP "zedu-multi-$PID"
New-Item -ItemType Directory -Force $work | Out-Null
# One credentials file per account for --login; removed at the end.
"EMAIL=$($creds.EMAIL)`nPASSWORD=$($creds.PASSWORD)" | Set-Content (Join-Path $work 'alice.env')
"EMAIL=$($creds.EMAIL_B)`nPASSWORD=$($creds.PASSWORD_B)" | Set-Content (Join-Path $work 'bob.env')

# ---- driving a shell ---------------------------------------------------------

$script:Shells = @()

# Starts `--cli --shell` for one account. Commands go in by appending to its
# input file; everything it prints is read from its output file.
function Start-Shell {
    param([string]$Name)
    $in = Join-Path $work "$Name.in.txt"
    $out = Join-Path $work "$Name.jsonl"
    New-Item -ItemType File -Force $in | Out-Null
    Remove-Item $out -ErrorAction SilentlyContinue
    $cliArgs = @('--cli', '--shell', '--session', "multi-$Name", '--api', $Api, '--input', $in, '--out', $out)
    $proc = Start-Process -FilePath $script:Exe -ArgumentList $cliArgs -NoNewWindow -PassThru `
        -RedirectStandardOutput (Join-Path $work "$Name.stdout.txt") -RedirectStandardError (Join-Path $work "$Name.stderr.txt")
    $shell = [pscustomobject]@{ Name = $Name; In = $in; Out = $out; Proc = $proc; Line = 0; UserId = ''; Username = '' }
    $script:Shells += $shell
    for ($i = 0; $i -lt 120; $i++) {
        if (Get-ShellLines $shell | Where-Object type -eq 'ready') { return $shell }
        if ($proc.HasExited) { break }
        Start-Sleep -Milliseconds 500
    }
    throw "the $Name shell did not start: $(Get-Content (Join-Path $work "$Name.stderr.txt") -Raw -ErrorAction SilentlyContinue)"
}

function Get-ShellLines {
    param($Shell)
    if (-not (Test-Path $Shell.Out)) { return @() }
    return @(Get-Content $Shell.Out | Where-Object { $_.StartsWith('{') } | ForEach-Object { $_ | ConvertFrom-Json })
}

# Types one command into a shell and waits for its result. Returns the
# result line (type result or error).
function Invoke-Shell {
    param($Shell, [string]$Command, [int]$TimeoutSeconds = 60)
    $Shell.Line++
    $line = $Shell.Line
    Add-Content -Path $Shell.In -Value $Command
    for ($i = 0; $i -lt $TimeoutSeconds * 4; $i++) {
        $done = Get-ShellLines $Shell | Where-Object { $_.type -in 'result', 'error' -and $_.line -eq $line }
        if ($done) { return @($done)[0] }
        Start-Sleep -Milliseconds 250
    }
    throw "$($Shell.Name): no answer to '$Command'"
}

# Like Invoke-Shell, but a failure stops the script.
function Invoke-ShellOk {
    param($Shell, [string]$Command)
    $r = Invoke-Shell $Shell $Command
    if ($r.type -ne 'result') { throw "$($Shell.Name): '$Command' failed: $($r.error)" }
    return $r.data
}

function Get-Banners {
    param($Shell, [string]$Tag)
    return @(Get-ShellLines $Shell | Where-Object { $_.type -eq 'banner' -and "$($_.body)".Contains($Tag) })
}

function Get-HeldBack {
    param($Shell, [string]$Tag)
    return @(Get-ShellLines $Shell | Where-Object { $_.type -eq 'decision' -and "$($_.text)".Contains($Tag) })
}

# ---- the report --------------------------------------------------------------

$script:Report = @()

# Records one scenario: whether the rules say $Receiver should get a banner
# for the message tagged $Tag, and what arrived. $Gap names a known gap: a
# mismatch is then a labelled skip, not a failure.
function Test-Scenario {
    param([string]$Tag, [string]$Name, $Receiver, [bool]$Expected, [string]$Gap = '', [string]$Kind = '')
    $banners = Get-Banners $Receiver $Tag
    if ($Kind) { $banners = @($banners | Where-Object kind -eq $Kind) }
    $held = Get-HeldBack $Receiver $Tag
    $got = $banners.Count -gt 0
    $why = if ($got) { "banner ($($banners[0].kind)): $($banners[0].title)" }
           elseif ($held) { "held back: $($held[0].reason)" }
           else { 'nothing arrived' }
    $status = if ($got -eq $Expected) { 'PASS' } elseif ($Gap) { 'GAP' } else { 'FAIL' }
    $script:Report += [pscustomobject]@{
        Scenario = "$Tag $Name"; To = $Receiver.Name
        Should = $(if ($Expected) { 'notify' } else { 'no' })
        Sent = $(if ($got) { 'notified' } else { 'no' })
        Status = $status; Detail = $why
    }
    switch ($status) {
        'PASS' { Assert-That "$Tag $Name" $true }
        'GAP' { Skip-Test "$Tag $Name" "gap: $Gap ($why)" }
        'FAIL' { Assert-That "$Tag $Name" $false "expected $(if ($Expected) { 'a banner' } else { 'none' }), got $why" }
    }
}

# A scenario the app can't run at all.
function Skip-Scenario {
    param([string]$Tag, [string]$Name, [string]$Reason)
    $script:Report += [pscustomobject]@{ Scenario = "$Tag $Name"; To = '-'; Should = 'notify'; Sent = '-'; Status = 'GAP'; Detail = $Reason }
    Skip-Test "$Tag $Name" "gap: $Reason"
}

function Wait-Settle { Start-Sleep -Seconds $Settle }

# Accepts Bob's newest invitation the way the emailed link does, since the
# app has no way to (it opens the web app).
function Approve-Invite {
    param([string[]]$Seen)
    $mail = $null
    for ($i = 0; $i -lt 30 -and -not $mail; $i++) {
        Start-Sleep -Seconds 1
        $mail = (Invoke-RestMethod "$Mailpit/api/v1/search?query=$([uri]::EscapeDataString('to:' + $creds.EMAIL_B))").messages |
            Where-Object { $Seen -notcontains $_.ID -and $_.Subject -match 'Invitation' } | Select-Object -First 1
    }
    if (-not $mail) { throw 'no invitation email for Bob' }
    $body = Invoke-RestMethod "$Mailpit/api/v1/message/$($mail.ID)"
    $token = [uri]::UnescapeDataString(([regex]::Match("$($body.Text)`n$($body.HTML)", 'token=([\w.%-]+)')).Groups[1].Value)
    $login = Invoke-RestMethod -Method Post -Uri "$apiRoot/auth/login" -ContentType 'application/json' `
        -Body (@{ email = $creds.EMAIL_B; password = $creds.PASSWORD_B } | ConvertTo-Json)
    Invoke-RestMethod -Method Post -Uri "$apiRoot/invite/accept" -ContentType 'application/json' `
        -Headers @{ Authorization = "Bearer $($login.data.access_token)" } -Body (@{ token = $token } | ConvertTo-Json) | Out-Null
}

function Get-MailIds { return @((Invoke-RestMethod "$Mailpit/api/v1/messages?limit=500").messages.ID) }

# A new workspace made by Alice with Bob in it, all through the shells.
# Returns its id. Leaves both shells in it.
function New-SharedWorkspace {
    param($Alice, $Bob, [string]$Name)
    $org = (Invoke-ShellOk $Alice "workspace-create `"$Name`"").org_id
    $seen = Get-MailIds
    Invoke-ShellOk $Alice "workspace-invite $($creds.EMAIL_B)" | Out-Null
    Approve-Invite $seen
    Invoke-ShellOk $Bob 'workspaces --refresh' | Out-Null
    Invoke-ShellOk $Bob "workspaces --org $org" | Out-Null
    return $org
}

try {
    # ---- setup: everything through the shells ---------------------------------

    $alice = Start-Shell 'alice'
    $bob = Start-Shell 'bob'
    # Alice's second device: the same account in another shell.
    $alice2 = Start-Shell 'alice2'
    foreach ($pair in @(@($alice, 'alice.env'), @($bob, 'bob.env'), @($alice2, 'alice.env'))) {
        $me = (Invoke-ShellOk $pair[0] "login --credentials-file `"$(Join-Path $work $pair[1])`"").user
        $pair[0].UserId = $me.id
        $pair[0].Username = $me.username
    }
    Assert-That 'three shells signed in, two accounts' ($alice.UserId -and $bob.UserId -and $alice.UserId -eq $alice2.UserId -and $alice.UserId -ne $bob.UserId)

    $stamp = (Get-Date).ToString('HHmmss')
    $org = New-SharedWorkspace $alice $bob "Multi CLI $stamp"
    Invoke-ShellOk $alice2 'workspaces --refresh' | Out-Null
    Invoke-ShellOk $alice2 "workspaces --org $org" | Out-Null
    Assert-That 'Alice made a workspace and Bob joined it' ([bool]$org)

    $channel = Invoke-ShellOk $alice "channel-create notify-$stamp --visibility public"
    $channelId = $channel.channel.id
    $join = Invoke-Shell $bob "channel-join $channelId"
    Assert-That 'Bob joined the channel' ($join.type -eq 'result' -or "$($join.error)" -match 'already') "$($join.error)"
    $dmId = (Invoke-ShellOk $bob "dm-open $($alice.UserId)").channel_id
    $dmFromAlice = (Invoke-ShellOk $alice "dm-open $($bob.UserId)").channel_id
    Assert-That 'Alice and Bob share one DM' ($dmId -and $dmId -eq $dmFromAlice) "$dmId / $dmFromAlice"
    Invoke-ShellOk $alice 'notification-prefs-set --mode all' | Out-Null
    # Threads for the reply scenarios.
    $aliceThread = (Invoke-ShellOk $alice "send-channel $channelId `"alice starts a thread`"").thread_id
    $bobThread = (Invoke-ShellOk $bob "send-channel $channelId `"bob starts a thread`"").thread_id
    $sharedThread = (Invoke-ShellOk $bob "send-channel $channelId `"bob starts another thread`"").thread_id
    Invoke-ShellOk $alice "channel-reply $channelId $sharedThread `"alice replies`"" | Out-Null
    Wait-Settle
    $a = '@' + $alice.Username

    # ---- 1. the defaults --------------------------------------------------------

    Invoke-ShellOk $bob "send-dm $dmId `"[S1] dm from bob`"" | Out-Null; Wait-Settle
    Test-Scenario '[S1]' 'a DM' $alice $true

    Invoke-ShellOk $alice "send-dm $dmId `"[S2] dm from alice`"" | Out-Null; Wait-Settle
    Test-Scenario '[S2]' 'a DM, the other way' $bob $true

    Invoke-ShellOk $bob "send-channel $channelId `"[S3] plain channel message`"" | Out-Null; Wait-Settle
    Test-Scenario '[S3]' 'a plain channel message, with "All new messages"' $alice $true `
        -Gap 'zedu-be publishes no new_message to members for a plain channel message'

    $sent = Invoke-ShellOk $bob "send-channel $channelId `"[S4] hey $a`""; Wait-Settle
    Assert-That '[S4] the CLI sent the @mention' (@($sent.mentions | Where-Object id -eq $alice.UserId).Count -eq 1) ($sent | ConvertTo-Json -Compress -Depth 4)
    Test-Scenario '[S4]' 'an @mention in a channel' $alice $true

    Invoke-ShellOk $bob "send-channel $channelId `"[S5] hey @channel`"" | Out-Null; Wait-Settle
    Test-Scenario '[S5]' 'an @channel' $alice $true

    Invoke-ShellOk $bob "channel-reply $channelId $aliceThread `"[S6] reply in alice's thread`"" | Out-Null; Wait-Settle
    Test-Scenario '[S6]' 'a reply in a thread Alice started' $alice $true

    Invoke-ShellOk $bob "channel-reply $channelId $sharedThread `"[S7] reply in a thread alice replied in`"" | Out-Null; Wait-Settle
    Test-Scenario '[S7]' 'a reply in a thread Alice replied in' $alice $true

    Invoke-ShellOk $bob "channel-reply $channelId $bobThread `"[S8] reply in a thread alice is not in`"" | Out-Null; Wait-Settle
    Test-Scenario '[S8]' 'a reply in a thread Alice is not in' $alice $false

    Invoke-ShellOk $alice2 "send-dm $dmId `"[S9] alice from her other device`"" | Out-Null; Wait-Settle
    Test-Scenario '[S9]' 'your own message from another device' $alice $false

    Skip-Scenario '[S10]' 'a message in a group chat' 'the app creates group chats locally only (group_dm_provider is a mock), so no group chat exists on the server to send in'
    Skip-Scenario '[S11]' 'a reply in a DM thread' 'the app has no thread replies in DMs'

    # ---- 2. what is on screen ---------------------------------------------------

    Invoke-ShellOk $alice "open dm $dmId" | Out-Null; Invoke-ShellOk $alice 'focus on' | Out-Null
    Invoke-ShellOk $bob "send-dm $dmId `"[S12] dm while it is on screen`"" | Out-Null; Wait-Settle
    Test-Scenario '[S12]' 'a DM that is on screen, window focused' $alice $false

    Invoke-ShellOk $alice 'focus off' | Out-Null
    Invoke-ShellOk $bob "send-dm $dmId `"[S13] dm open, window not focused`"" | Out-Null; Wait-Settle
    Test-Scenario '[S13]' 'a DM that is open, window not focused' $alice $true

    Invoke-ShellOk $alice 'focus on' | Out-Null
    Invoke-ShellOk $bob "send-channel $channelId `"[S14] $a while the dm is on screen`"" | Out-Null; Wait-Settle
    Test-Scenario '[S14]' 'a mention elsewhere while a DM is on screen' $alice $true

    Invoke-ShellOk $alice "open channel $channelId" | Out-Null
    Invoke-ShellOk $bob "send-channel $channelId `"[S15] $a in the channel on screen`"" | Out-Null; Wait-Settle
    Test-Scenario '[S15]' 'a mention in the channel on screen' $alice $false

    Invoke-ShellOk $alice "open thread $channelId $aliceThread" | Out-Null
    Invoke-ShellOk $bob "channel-reply $channelId $aliceThread `"[S16] reply in the thread on screen`"" | Out-Null; Wait-Settle
    Test-Scenario '[S16]' 'a reply in the thread on screen' $alice $false

    Invoke-ShellOk $bob "channel-reply $channelId $sharedThread `"[S17] reply in another thread`"" | Out-Null; Wait-Settle
    Test-Scenario '[S17]' 'a reply in another thread while one is on screen' $alice $true
    Invoke-ShellOk $alice 'close' | Out-Null; Invoke-ShellOk $alice 'focus off' | Out-Null

    # ---- 3. preferences ---------------------------------------------------------

    Invoke-ShellOk $alice 'notification-prefs-set --mode mentions' | Out-Null
    Invoke-ShellOk $bob "send-dm $dmId `"[S18] dm with mentions only`"" | Out-Null; Wait-Settle
    Test-Scenario '[S18]' '"Mentions": a DM' $alice $true
    Invoke-ShellOk $bob "send-channel $channelId `"[S19] $a with mentions only`"" | Out-Null; Wait-Settle
    Test-Scenario '[S19]' '"Mentions": an @mention' $alice $true `
        -Gap 'zedu-be filters @mention notifications with the all-messages rule'
    Invoke-ShellOk $bob "channel-reply $channelId $aliceThread `"[S20] thread reply with mentions only`"" | Out-Null; Wait-Settle
    Test-Scenario '[S20]' '"Mentions": a reply in your thread' $alice $true

    Invoke-ShellOk $alice 'notification-prefs-set --mode none' | Out-Null
    Invoke-ShellOk $bob "send-dm $dmId `"[S21] dm with nothing`"" | Out-Null; Wait-Settle
    Test-Scenario '[S21]' '"Nothing": a DM' $alice $false
    Invoke-ShellOk $alice 'notification-prefs-set --mode all' | Out-Null

    # ---- 4. mutes and Do Not Disturb --------------------------------------------

    Invoke-ShellOk $alice "channel-notify $channelId --muted true" | Out-Null
    Invoke-ShellOk $bob "send-channel $channelId `"[S22] $a in a muted channel`"" | Out-Null; Wait-Settle
    Test-Scenario '[S22]' 'a mention in a muted channel' $alice $false
    Invoke-ShellOk $bob "send-dm $dmId `"[S23] dm while a channel is muted`"" | Out-Null; Wait-Settle
    Test-Scenario '[S23]' 'a DM while a channel is muted' $alice $true
    Invoke-ShellOk $alice "channel-notify $channelId --muted false" | Out-Null
    Invoke-ShellOk $bob "send-channel $channelId `"[S24] $a after unmuting`"" | Out-Null; Wait-Settle
    Test-Scenario '[S24]' 'a mention after the channel is unmuted' $alice $true

    Invoke-ShellOk $alice "notify-mute-sender $($bob.UserId)" | Out-Null
    Invoke-ShellOk $bob "send-dm $dmId `"[S25] dm from a muted person`"" | Out-Null; Wait-Settle
    Test-Scenario '[S25]' 'a DM from a muted person' $alice $false
    Invoke-ShellOk $alice "notify-mute-sender $($bob.UserId) --off" | Out-Null

    Invoke-ShellOk $alice 'notify-dnd 10' | Out-Null
    Invoke-ShellOk $bob "send-dm $dmId `"[S26] dm during do not disturb`"" | Out-Null; Wait-Settle
    Test-Scenario '[S26]' 'a DM during Do Not Disturb' $alice $false
    Invoke-ShellOk $alice 'notify-dnd off' | Out-Null

    # ---- 5. two quick messages --------------------------------------------------

    Invoke-ShellOk $bob "send-dm $dmId `"[S27a] first of two quick dms`"" | Out-Null
    Invoke-ShellOk $bob "send-dm $dmId `"[S27b] second of two quick dms`"" | Out-Null
    Start-Sleep -Seconds ($Settle + 5)
    $quick = @(Get-Banners $alice '[S27a]') + @(Get-Banners $alice '[S27b]')
    Test-Scenario '[S27a]' 'the first of two quick DMs' $alice $true
    Test-Scenario '[S27b]' 'the second, grouped into a later banner' $alice $true
    Assert-That '[S27] one banner each, none lost' ($quick.Count -eq 2) ($quick | ConvertTo-Json -Compress)

    # ---- 6. things that never notify ------------------------------------------------

    $edit = (Invoke-ShellOk $bob "send-channel $channelId `"[S28-setup] a message to edit; with All new messages this one notifies`"").thread_id; Wait-Settle
    Invoke-Shell $bob "channel-message-edit $channelId $edit `"[S28] edited to mention $a`"" | Out-Null; Wait-Settle
    Test-Scenario '[S28]' 'an edit that adds a mention' $alice $false -Kind 'channel'

    Invoke-Shell $bob "channel-reaction-toggle $channelId $aliceThread :thumbsup:" | Out-Null; Wait-Settle
    $reactionBanners = @(Get-ShellLines $alice | Where-Object { $_.type -eq 'banner' -and "$($_.body)" -match 'thumbsup|reacted' })
    Assert-That '[S29] a reaction does not notify' ($reactionBanners.Count -eq 0) ($reactionBanners | ConvertTo-Json -Compress)
    $script:Report += [pscustomobject]@{ Scenario = '[S29] a reaction to your message'; To = 'alice'; Should = 'no'; Sent = $(if ($reactionBanners.Count) { 'notified' } else { 'no' }); Status = $(if ($reactionBanners.Count) { 'FAIL' } else { 'PASS' }); Detail = '' }

    # ---- 7. another workspace ---------------------------------------------------

    $other = New-SharedWorkspace $alice $bob "Multi CLI other $stamp"
    # Alice goes back to the first; Bob writes in the other.
    Invoke-ShellOk $alice "workspaces --org $org" | Out-Null
    $otherDm = (Invoke-ShellOk $bob "dm-open $($alice.UserId) --org $other").channel_id
    Invoke-ShellOk $bob "send-dm $otherDm `"[S30] dm in another workspace`" --org $other" | Out-Null; Wait-Settle
    Test-Scenario '[S30]' 'a DM in a workspace Alice is not looking at' $alice $true
    # Alice owns the other workspace, so she makes the channel; Bob joins it.
    $otherChannel = Invoke-ShellOk $alice "channel-create other-$stamp --visibility public --org $other"
    $otherChannelId = $otherChannel.channel.id
    Invoke-Shell $bob "channel-join $otherChannelId --org $other" | Out-Null
    Invoke-ShellOk $alice "workspaces --org $org" | Out-Null
    Invoke-ShellOk $bob "send-channel $otherChannelId `"[S31] $a in another workspace`" --org $other" | Out-Null; Wait-Settle
    Test-Scenario '[S31]' 'a mention in a workspace Alice is not looking at' $alice $true

    # ---- the report -------------------------------------------------------------

    Write-Host ''
    Write-Host 'Notifications between CLIs (should = what docs/NOTIFICATIONS.md says; sent = what the receiving CLI got):'
    $script:Report | Format-Table Scenario, To, Should, Sent, Status, Detail -AutoSize -Wrap | Out-String -Width 220 | Write-Host
    $script:Report | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $env:TEMP 'zedu-notifications-multi-report.json')
    Write-Host "Shell logs: $work (JSON lines per shell); report: $(Join-Path $env:TEMP 'zedu-notifications-multi-report.json')"
} finally {
    foreach ($shell in $script:Shells) {
        try { Add-Content -Path $shell.In -Value 'quit' } catch {}
    }
    Start-Sleep -Seconds 2
    foreach ($shell in $script:Shells) {
        if (-not $shell.Proc.HasExited) { $shell.Proc.Kill() }
    }
    Remove-Item (Join-Path $work '*.env') -ErrorAction SilentlyContinue
}

Write-Summary 'notifications_multi'
