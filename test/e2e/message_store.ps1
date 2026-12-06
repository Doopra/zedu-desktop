# CLI end-to-end: the local message store (SQLite, one file per user).
# Run: .\test\e2e\message_store.ps1 [-Exe <zedu.exe>] [-CredentialsFile <file>]
# Uses the test account's own note-to-self DM: sends a message, then deletes
# it. Reads the two-member #test1 channel if it exists. Signs out and back in
# to check sign-out removes the store.
param([string]$Exe = '', [string]$CredentialsFile = '')
. "$PSScriptRoot\_helpers.ps1"
$script:Exe = Get-ZeduExe $Exe
$creds = Get-CredentialsFile $CredentialsFile
if (-not (Initialize-Session $creds)) {
    Skip-Test 'message store' 'not signed in and no credentials file'
    Write-Summary 'message_store'
}

function Get-Ids($messages) { @($messages | ForEach-Object { $_.id }) }

$status = Invoke-ZeduCli @('--db-status')
Assert-Exit 'store status' $status 0
Assert-That 'the store has a file' ([bool]$status.Json.path) $status.Raw

$me = (Invoke-ZeduCli @('--auth-status')).Json.user
$selfDm = (Invoke-ZeduCli @('--dm-open', $me.id)).Json.channel_id
Assert-That 'the note-to-self DM is open' ([bool]$selfDm)

# Sync, then the store holds what the server shows.
$sync = Invoke-ZeduCli @('--sync-dm', $selfDm)
Assert-Exit 'sync a DM into the store' $sync 0
$server = Invoke-ZeduCli @('--dm-messages', $selfDm)
$cached = Invoke-ZeduCli @('--cached-messages', $selfDm)
Assert-Exit 'read the DM from the store' $cached 0
Assert-That 'the read came from the store' ($cached.Json.source -eq 'store' -and $cached.Json.kind -eq 'dm') $cached.Raw
$serverIds = Get-Ids $server.Json.messages
$cachedIds = Get-Ids $cached.Json.messages
Assert-That "the store matches the server's newest page ($($serverIds.Count) messages)" `
    (($serverIds.Count -eq 0 -and $cachedIds.Count -eq 0) -or (($serverIds -join ',') -eq (($cachedIds | Select-Object -First $serverIds.Count) -join ','))) `
    "server: $($serverIds -join ','); store: $($cachedIds -join ',')"

# Syncing again stores nothing twice.
$before = $sync.Json.stored
$again = Invoke-ZeduCli @('--sync-dm', $selfDm)
Assert-That 'syncing again adds no duplicates' ($again.Exit -eq 0 -and $again.Json.stored -eq $before) "before $before, after $($again.Json.stored)"

# A new message is picked up by the next sync.
$text = "store check $([guid]::NewGuid().ToString('N').Substring(0, 8))"
$sent = Invoke-ZeduCli @('--send-dm', $selfDm, $text)
Assert-Exit 'send a DM' $sent 0
$null = Invoke-ZeduCli @('--sync-dm', $selfDm)
$cached = Invoke-ZeduCli @('--cached-messages', $selfDm)
$stored = @($cached.Json.messages | Where-Object { $_.text -like "*$text*" })
Assert-That 'the new message is in the store after a sync' ($stored.Count -eq 1) $cached.Raw
Assert-That 'it is the newest stored message' ($cached.Json.messages[0].text -like "*$text*")

# A message deleted on the server leaves the store on the next sync.
if ($stored.Count -eq 1) {
    $deleted = Invoke-ZeduCli @('--delete-dm', $selfDm, $stored[0].id)
    Assert-Exit 'delete the message on the server' $deleted 0
    $null = Invoke-ZeduCli @('--sync-dm', $selfDm)
    $cached = Invoke-ZeduCli @('--cached-messages', $selfDm)
    Assert-That 'the deleted message is gone from the store' (@($cached.Json.messages | Where-Object { $_.id -eq $stored[0].id }).Count -eq 0) $cached.Raw
}

# Channels: two pages, read back in the same order.
$channel = (Invoke-ZeduCli @('--channels')).Json.channels | Where-Object { $_.name -eq 'test1' } | Select-Object -First 1
if ($channel) {
    $sync = Invoke-ZeduCli @('--sync-channel', $channel.id, '--pages', '2')
    Assert-Exit 'sync two pages of a channel' $sync 0
    Assert-That 'the store holds what was fetched' ($sync.Json.stored -ge $sync.Json.fetched) $sync.Raw
    $server = Invoke-ZeduCli @('--channel-messages', $channel.id)
    $cached = Invoke-ZeduCli @('--cached-messages', $channel.id, '--limit', '200')
    Assert-That 'the channel read came from the store' ($cached.Json.kind -eq 'channel') $cached.Raw
    $serverIds = Get-Ids $server.Json.messages
    $cachedIds = Get-Ids $cached.Json.messages
    Assert-That "the store matches the channel's newest page ($($serverIds.Count) messages)" `
        (($serverIds -join ',') -eq (($cachedIds | Select-Object -First $serverIds.Count) -join ',')) `
        "server: $($serverIds -join ','); store: $($cachedIds -join ',')"
    Assert-That 'stored channel messages keep sender and text' (@($cached.Json.messages | Where-Object { -not $_.sender }).Count -eq 0)
} else {
    Skip-Test 'channel store' 'no #test1 channel'
}

$status = Invoke-ZeduCli @('--db-status')
Assert-That 'the status lists the synced conversations' (@($status.Json.conversations.id) -contains $selfDm) $status.Raw
Assert-That 'the store file has data' ($status.Json.bytes -gt 0) $status.Raw

# Sign-out removes the stored messages from this computer.
$path = $status.Json.path
$null = Invoke-ZeduCli @('--logout')
Assert-That 'sign-out deletes the store file' (-not (Test-Path $path)) $path
$login = Invoke-ZeduCli @('--login', '--credentials-file', $creds)
Assert-Exit 'sign back in' $login 0
$status = Invoke-ZeduCli @('--db-status')
Assert-That 'a fresh sign-in starts with an empty store' ($status.Exit -eq 0 -and $status.Json.messages -eq 0) $status.Raw

Write-Summary 'message_store'
