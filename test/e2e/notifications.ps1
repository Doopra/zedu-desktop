# CLI end-to-end: which messages raise a desktop notification, against the
# rules in docs/NOTIFICATIONS.md.
#
# Run: .\test\e2e\notifications.ps1 [-Exe <zedu.exe>] [-Api <url>] [-StackCredentialsFile <file>]
#
# Needs two users, so it runs against the local Docker stack
# (D:\Code\zedu\zedu-stack, see its README), not staging:
# - Alice is signed in to the CLI with --api, kept apart from the staging
#   session, and watches with --notify-watch, which reports what the desktop
#   would do with each realtime event and why.
# - Bob acts through the API: DMs, channel messages, mentions, thread replies.
# Without the stack, or without EMAIL_B/PASSWORD_B in the credentials file,
# the suite is skipped. -CredentialsFile (the staging account, passed by
# run_all.ps1) is not used.
#
# Each scenario is tagged [N] in the message text, so its events can be
# found. A check that fails because the app or backend doesn't follow the
# rules yet is a labelled skip naming the gap (see "Gaps" in the doc).
param(
    [string]$Exe = '',
    [string]$CredentialsFile = '',
    [string]$Api = 'http://localhost:8080/api/v1/',
    [string]$StackCredentialsFile = '',
    [string]$Mailpit = 'http://localhost:8025'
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
    Skip-Test 'notifications' 'needs the local stack at -Api and a credentials file with EMAIL_B/PASSWORD_B'
    Write-Summary 'notifications'
}

# Every CLI call runs as Alice against the stack.
$script:ExtraCliArgs = @('--api', $Api)

# ---- the API, as Bob (and Alice for setup) --------------------------------

function Invoke-Api {
    param([string]$Method, [string]$Path, [string]$Token, $Body)
    $headers = @{}
    if ($Token) { $headers.Authorization = "Bearer $Token" }
    $params = @{ Method = $Method; Uri = "$apiRoot$Path"; Headers = $headers; ContentType = 'application/json' }
    if ($null -ne $Body) { $params.Body = ($Body | ConvertTo-Json -Depth 8 -Compress) }
    return (Invoke-RestMethod @params).data
}

function New-ApiUser {
    param([string]$Email, [string]$Password)
    $d = Invoke-Api POST '/auth/login' '' @{ email = $Email; password = $Password }
    return [pscustomobject]@{ Token = $d.access_token; Id = $d.user.id }
}

function Switch-ApiOrg {
    param($User, [string]$OrgId)
    $User.Token = (Invoke-Api PUT '/users/switch-org' $User.Token @{ current_org = $OrgId }).access_token
}

function New-UuidV7 {
    $bytes = [byte[]]::new(16)
    [Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
    $ms = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    for ($i = 0; $i -lt 6; $i++) { $bytes[$i] = [byte](($ms -shr (8 * (5 - $i))) -band 0xff) }
    $bytes[6] = ($bytes[6] -band 0x0f) -bor 0x70
    $bytes[8] = ($bytes[8] -band 0x3f) -bor 0x80
    $h = -join ($bytes | ForEach-Object { $_.ToString('x2') })
    return "$($h.Substring(0,8))-$($h.Substring(8,4))-$($h.Substring(12,4))-$($h.Substring(16,4))-$($h.Substring(20))"
}

$channelMention = '00000000-0000-0000-0000-000000000000'

function Send-Dm {
    param($From, [string]$ChannelId, [string]$Text)
    Invoke-Api POST "/dms/channels/$ChannelId/threads" $From.Token @{ content = "<p>$Text</p>"; thread_id = (New-UuidV7) }
}

# A top-level channel message; returns its thread id.
function Send-ChannelMessage {
    param($From, [string]$ChannelId, [string]$Text, [string[]]$MentionIds = @())
    $mentions = @($MentionIds | ForEach-Object { @{ type = 'user'; id = $_ } })
    $d = Invoke-Api POST "/threads/$ChannelId" $From.Token @{ content = "<p>$Text</p>"; thread_id = (New-UuidV7); mentions = $mentions }
    return $d.thread_id
}

function Send-ThreadReply {
    param($From, [string]$ChannelId, [string]$ThreadId, [string]$Text)
    Invoke-Api POST "/channels/$ChannelId/messages" $From.Token @{ content = "<p>$Text</p>"; thread_id = $ThreadId; mentions = @() } | Out-Null
}

# A fresh workspace with Alice and Bob in it, a channel both are in, and
# their DM. Bob accepts the invite from the link in his Mailpit inbox.
function New-SharedWorkspace {
    param($Alice, $Bob, [string]$Name)
    $org = Invoke-Api POST '/organisations' $Alice.Token @{ name = $Name; type = 'company'; country = 'Nigeria' }
    Switch-ApiOrg $Alice $org.id
    $roles = @(Invoke-Api GET "/organisations/$($org.id)/roles" $Alice.Token)
    $role = ($roles | Where-Object { $_.name -match '^(user|member)$' } | Select-Object -First 1) ?? $roles[-1]
    $seen = @((Invoke-RestMethod "$Mailpit/api/v1/messages?limit=500").messages.ID)
    Invoke-Api POST '/invite/invite-few' $Alice.Token @{ org_id = $org.id; invitations = @(@{ email = $creds.EMAIL_B; role = $role.id }) } | Out-Null
    $mail = $null
    for ($i = 0; $i -lt 30 -and -not $mail; $i++) {
        Start-Sleep -Seconds 1
        $mail = (Invoke-RestMethod "$Mailpit/api/v1/search?query=$([uri]::EscapeDataString('to:' + $creds.EMAIL_B))").messages |
            Where-Object { $seen -notcontains $_.ID -and $_.Subject -match 'Invitation' } | Select-Object -First 1
    }
    if (-not $mail) { throw 'no invite email for Bob' }
    $body = Invoke-RestMethod "$Mailpit/api/v1/message/$($mail.ID)"
    $token = [uri]::UnescapeDataString(([regex]::Match("$($body.Text)`n$($body.HTML)", 'token=([\w.%-]+)')).Groups[1].Value)
    $accepted = Invoke-Api POST '/invite/accept' $Bob.Token @{ token = $token }
    if ($accepted.access_token) { $Bob.Token = $accepted.access_token }
    Switch-ApiOrg $Bob $org.id
    $channel = Invoke-Api POST '/channels' $Alice.Token @{ organisation_id = $org.id; username = 'alice'; name = "notify-$((Get-Random -Maximum 99999))"; is_private = $false }
    # New members may already be in it.
    try { Invoke-Api POST "/channels/$($channel.channels_id)/join" $Bob.Token @{} | Out-Null } catch { if ("$_" -notmatch 'already in channel') { throw } }
    $dm = Invoke-Api POST "/organisations/$($org.id)/dms" $Bob.Token @{ chat_type = 'user'; participant_id = $Alice.Id }
    return [pscustomobject]@{ OrgId = $org.id; ChannelId = $channel.channels_id; DmId = $dm.channel_id }
}

# ---- watching as Alice --------------------------------------------------

# Starts --notify-watch for $Seconds, waits until it is listening, runs
# $Actions, then returns the events it saw.
function Watch-Notifications {
    param([int]$Seconds, [scriptblock]$Actions, [string[]]$WatchArgs = @())
    $out = Join-Path $env:TEMP "zedu-notify-$PID.json"
    $err = Join-Path $env:TEMP "zedu-notify-$PID.err.txt"
    Remove-Item $out, $err -ErrorAction SilentlyContinue
    $all = @('--cli', '--notify-watch', '--seconds', "$Seconds", '--raw') + $WatchArgs + $script:ExtraCliArgs + @('--out', $out)
    $proc = Start-Process -FilePath $script:Exe -ArgumentList $all -NoNewWindow -PassThru `
        -RedirectStandardOutput (Join-Path $env:TEMP "zedu-notify-$PID.out.txt") -RedirectStandardError $err
    $listening = $false
    for ($i = 0; $i -lt 60 -and -not $listening -and -not $proc.HasExited; $i++) {
        Start-Sleep -Milliseconds 500
        $listening = (Get-Content $err -Raw -ErrorAction SilentlyContinue) -match 'notify-watch: listening'
    }
    if (-not $listening) {
        Assert-That 'notify-watch starts listening' $false (Get-Content $err -Raw -ErrorAction SilentlyContinue)
        return @()
    }
    Start-Sleep -Seconds 2
    & $Actions
    $proc.WaitForExit()
    if ($proc.ExitCode -ne 0) {
        Assert-That 'notify-watch exits 0' $false "exit $($proc.ExitCode): $(Get-Content $err -Raw)"
        return @()
    }
    # Set ZEDU_NOTIFY_KEEP to a folder to keep every watch's events.
    if ($env:ZEDU_NOTIFY_KEEP) { Copy-Item $out (Join-Path $env:ZEDU_NOTIFY_KEEP "watch-$((Get-Date).ToString('HHmmssfff')).json") }
    return @((Get-Content $out -Raw | ConvertFrom-Json).events)
}

# The message and thread-reply events whose text carries $Tag, leaving out a
# reply the desktop already saw in the other thread event.
function Find-Message {
    param($Events, [string]$Tag)
    return @($Events | Where-Object {
        $_.type -in 'new_message', 'thread_reply', 'thread_notification' -and
        $_.reason -ne 'duplicate' -and "$($_.text)".Contains($Tag)
    })
}

# Checks the desktop's action for the message tagged $Tag. With $Gap, a
# mismatch is a skip naming that gap, not a failure.
function Assert-Notification {
    param($Events, [string]$Tag, [string]$Name, [string]$Action, [string]$Reason = '', [string]$Gap = '')
    $found = Find-Message $Events $Tag
    $got = if ($found.Count -eq 0) { 'no new_message event' } else { "$($found[0].action) ($($found[0].reason))" }
    $ok = $found.Count -ge 1 -and $found[0].action -eq $Action -and (-not $Reason -or $found[0].reason -eq $Reason)
    if (-not $ok -and $Gap) { Skip-Test "$Tag $Name" "gap: $Gap (got $got)"; return }
    Assert-That "$Tag $Name" $ok "expected $Action $(if ($Reason) { "($Reason)" }), got $got"
}

# The message tagged $Tag raised no notification, by any event.
function Assert-NoNotification {
    param($Events, [string]$Tag, [string]$Name, [string]$Gap = '')
    $shown = @(Find-Message $Events $Tag | Where-Object { $_.action -eq 'notify' })
    if ($shown.Count -gt 0 -and $Gap) { Skip-Test "$Tag $Name" "gap: $Gap"; return }
    Assert-That "$Tag $Name" ($shown.Count -eq 0) "it notified: $($shown | Select-Object text, kind, action, reason | ConvertTo-Json -Compress)"
}

# ---- setup ------------------------------------------------------------------

$alice = New-ApiUser $creds.EMAIL $creds.PASSWORD
$bob = New-ApiUser $creds.EMAIL_B $creds.PASSWORD_B
$login = Invoke-ZeduCli @('--login', '--credentials-file', $StackCredentialsFile)
Assert-Exit 'Alice signs in to the stack (--api)' $login 0
$staging = Invoke-ZeduCli @('--auth-status')
$script:ExtraCliArgs = @()
$stagingStatus = Invoke-ZeduCli @('--auth-status')
$script:ExtraCliArgs = @('--api', $Api)
Assert-That 'the stack session is Alice''s' ($staging.Json.user.id -eq $alice.Id) $staging.Raw
Assert-That 'the default backend''s session is untouched' ($stagingStatus.Json.user.id -ne $alice.Id) $stagingStatus.Raw

$w = New-SharedWorkspace $alice $bob "Notify e2e $((Get-Date).ToString('HHmmss'))"
Assert-That 'shared workspace, channel and DM ready' ($w.OrgId -and $w.ChannelId -and $w.DmId) ($w | ConvertTo-Json -Compress)
$script:ExtraCliArgs = @('--api', $Api, '--org', $w.OrgId)
$prefs = Invoke-ZeduCli @('--notification-prefs-set', '--mode', 'all')
Assert-Exit 'preferences: all new messages' $prefs 0
Invoke-ZeduCli @('--notify-dnd', 'off') | Out-Null
Invoke-ZeduCli @('--notify-mute-sender', $bob.Id, '--off') | Out-Null
# A thread Alice started, for the reply scenarios.
$aliceThread = Send-ChannelMessage $alice $w.ChannelId 'alice starts a thread'
$bobThread = Send-ChannelMessage $bob $w.ChannelId 'bob starts a thread'
# A thread Bob started and Alice replied in.
$sharedThread = Send-ChannelMessage $bob $w.ChannelId 'bob starts another thread'
Send-ThreadReply $alice $w.ChannelId $sharedThread 'alice replies'
# Bob's sends are 6 seconds apart: the desktop shows one banner per sender
# every 5 seconds.
$gapSeconds = 6

# ---- 1. the defaults ---------------------------------------------------------

$events = Watch-Notifications 56 {
    Send-Dm $bob $w.DmId '[1] dm from bob'; Start-Sleep $gapSeconds
    Send-ChannelMessage $bob $w.ChannelId '[2] plain channel message' | Out-Null; Start-Sleep $gapSeconds
    Send-ChannelMessage $bob $w.ChannelId '[3] hey @alice' @($alice.Id) | Out-Null; Start-Sleep $gapSeconds
    Send-ChannelMessage $bob $w.ChannelId '[4] hey @channel' @($channelMention) | Out-Null; Start-Sleep $gapSeconds
    Send-ThreadReply $bob $w.ChannelId $aliceThread '[5] reply in alice''s thread'; Start-Sleep $gapSeconds
    Send-ThreadReply $bob $w.ChannelId $bobThread '[6] reply in a thread alice is not in'; Start-Sleep $gapSeconds
    Send-ThreadReply $bob $w.ChannelId $sharedThread '[26] reply in a thread alice replied in'; Start-Sleep $gapSeconds
    Send-Dm $alice $w.DmId '[7] alice writes herself'
}
Assert-That 'events arrive on Alice''s channel' ($events.Count -ge 1) 'no events'
Assert-Notification $events '[1]' 'a DM notifies' 'notify' 'show'
Assert-Notification $events '[2]' 'with "All new messages", a plain channel message notifies' 'notify' 'show' `
    -Gap 'zedu-be sends no new_message to members for a plain channel message, so "All new messages" never notifies for channels'
Assert-Notification $events '[3]' 'an @mention in a channel notifies' 'notify' 'show'
Assert-Notification $events '[4]' 'an @channel notifies' 'notify' 'show'
$badge = @($events | Where-Object { $_.action -eq 'badge' -and $_.channel_id -eq $w.ChannelId })
Assert-That 'channel messages update the unread badge' ($badge.Count -ge 1) ($events | ConvertTo-Json -Compress -Depth 4)
$replyToAlice = @($events | Where-Object { $_.type -in 'thread_reply', 'thread_notification' })
Assert-That 'a reply in Alice''s thread reaches her' ($replyToAlice.Count -ge 1) ($events.type -join ', ')
Assert-Notification $events '[5]' 'a reply in a thread Alice started notifies' 'notify' 'show'
Assert-NoNotification $events '[6]' 'a reply in a thread Alice is not in does not notify'
Assert-Notification $events '[26]' 'a reply in a thread Alice replied in notifies' 'notify' 'show'
Assert-NoNotification $events '[7]' 'Alice''s own message does not notify her'

# ---- 2. the conversation is on screen ---------------------------------------

$events = Watch-Notifications 20 -WatchArgs @('--open', $w.DmId, '--focused') {
    Send-Dm $bob $w.DmId '[8] dm while the dm is open'; Start-Sleep $gapSeconds
    Send-ChannelMessage $bob $w.ChannelId '[9] @alice while the dm is open' @($alice.Id) | Out-Null
}
Assert-Notification $events '[8]' 'no banner for the conversation on screen in the focused window' 'suppressed' 'conversationOpen'
Assert-Notification $events '[9]' 'a mention elsewhere still notifies' 'notify' 'show'

$events = Watch-Notifications 14 -WatchArgs @('--open', $w.DmId) {
    Send-Dm $bob $w.DmId '[10] dm while open but the window is in the background'
}
Assert-Notification $events '[10]' 'the open conversation notifies when the window is not focused' 'notify' 'show'

# ---- 3. preferences -----------------------------------------------------------

Invoke-ZeduCli @('--notification-prefs-set', '--mode', 'mentions') | Out-Null
$events = Watch-Notifications 26 {
    Send-Dm $bob $w.DmId '[11] dm with mentions only'; Start-Sleep $gapSeconds
    Send-ChannelMessage $bob $w.ChannelId '[12] @alice with mentions only' @($alice.Id) | Out-Null; Start-Sleep $gapSeconds
    Send-ChannelMessage $bob $w.ChannelId '[13] @channel with mentions only' @($channelMention) | Out-Null
}
Assert-Notification $events '[11]' '"Mentions": a DM still notifies' 'notify' 'show'
$mentionsGap = 'zedu-be filters @mention notifications with the all-messages rule, so with "Mentions" chosen they never arrive'
Assert-Notification $events '[12]' '"Mentions": an @mention notifies' 'notify' 'show' -Gap $mentionsGap
Assert-Notification $events '[13]' '"Mentions": an @channel notifies' 'notify' 'show' -Gap $mentionsGap

Invoke-ZeduCli @('--notification-prefs-set', '--mode', 'none') | Out-Null
$events = Watch-Notifications 20 {
    Send-Dm $bob $w.DmId '[14] dm with nothing'; Start-Sleep $gapSeconds
    Send-ChannelMessage $bob $w.ChannelId '[15] @alice with nothing' @($alice.Id) | Out-Null
}
Assert-NoNotification $events '[14]' '"Nothing": a DM does not notify'
Assert-NoNotification $events '[15]' '"Nothing": a mention does not notify'
Invoke-ZeduCli @('--notification-prefs-set', '--mode', 'all') | Out-Null

# ---- 4. mutes, Do Not Disturb, throttle ----------------------------------------

Invoke-ZeduCli @('--channel-notify', $w.ChannelId, '--muted', 'true') | Out-Null
$events = Watch-Notifications 20 {
    Send-ChannelMessage $bob $w.ChannelId '[16] @alice in a muted channel' @($alice.Id) | Out-Null; Start-Sleep $gapSeconds
    Send-Dm $bob $w.DmId '[17] dm while a channel is muted'
}
Assert-NoNotification $events '[16]' 'a muted channel does not notify, even for a mention'
Assert-Notification $events '[17]' 'muting a channel leaves DMs alone' 'notify' 'show'
Invoke-ZeduCli @('--channel-notify', $w.ChannelId, '--muted', 'false') | Out-Null

# Saving the channel's choice (above) must keep notify_about: a blank one makes
# zedu-be drop the channel's @mention notifications.
$events = Watch-Notifications 14 { Send-ChannelMessage $bob $w.ChannelId '[25] @alice after the channel choice was saved' @($alice.Id) | Out-Null }
Assert-Notification $events '[25]' 'an @mention notifies after the channel''s choice is saved' 'notify' 'show'

$mute = Invoke-ZeduCli @('--notify-mute-sender', $bob.Id)
Assert-That 'mute Bob on this device' ($mute.Json.muted -eq $true) $mute.Raw
$events = Watch-Notifications 14 { Send-Dm $bob $w.DmId '[18] dm from a muted person' }
Assert-Notification $events '[18]' 'a muted person does not notify' 'suppressed' 'senderMuted'
Invoke-ZeduCli @('--notify-mute-sender', $bob.Id, '--off') | Out-Null

$dnd = Invoke-ZeduCli @('--notify-dnd', '10')
Assert-That 'Do Not Disturb on' ($dnd.Json.dnd_active -eq $true) $dnd.Raw
$events = Watch-Notifications 14 { Send-Dm $bob $w.DmId '[19] dm during do not disturb' }
Assert-Notification $events '[19]' 'Do Not Disturb holds DMs back' 'suppressed' 'doNotDisturb'
Invoke-ZeduCli @('--notify-dnd', 'off') | Out-Null

$events = Watch-Notifications 14 {
    Send-Dm $bob $w.DmId '[20] first of two quick dms'
    Send-Dm $bob $w.DmId '[21] second of two quick dms'
}
# zedu-be may deliver the two in either order: whichever comes first shows.
$quick = @(Find-Message $events '[20]'; Find-Message $events '[21]')
Assert-That '[20] one of two quick messages notifies' (@($quick | Where-Object action -eq 'notify').Count -eq 1) ($quick | Select-Object text, action, reason | ConvertTo-Json -Compress)
Assert-That '[21] the other, within 5 seconds, is grouped into the next banner' (@($quick | Where-Object action -eq 'grouped').Count -eq 1) ($quick | Select-Object text, action, reason | ConvertTo-Json -Compress)

# ---- 5. no notification expected -------------------------------------------------

$plain = Send-ChannelMessage $bob $w.ChannelId '[22] will be edited'
$events = Watch-Notifications 14 {
    Invoke-Api PUT "/threads/$plain/channels/$($w.ChannelId)" $bob.Token @{ content = '<p>[22] edited to mention @alice</p>'; mentions = @(@{ type = 'user'; id = $alice.Id }) } | Out-Null
}
Assert-NoNotification $events '[22]' 'an edit that adds a mention does not notify'

# ---- 6. another workspace -----------------------------------------------------------

$w2 = New-SharedWorkspace $alice $bob "Notify e2e other $((Get-Date).ToString('HHmmss'))"
Switch-ApiOrg $alice $w.OrgId
Switch-ApiOrg $bob $w2.OrgId
$events = Watch-Notifications 20 {
    Send-ChannelMessage $bob $w2.ChannelId '[23] @alice in another workspace' @($alice.Id) | Out-Null; Start-Sleep $gapSeconds
    Send-Dm $bob $w2.DmId '[24] dm in another workspace'
}
Assert-Notification $events '[23]' 'a mention in another workspace notifies' 'notify' 'show'
Assert-Notification $events '[24]' 'a DM in another workspace notifies' 'notify' 'show'

Write-Summary 'notifications'
