# CLI end-to-end: the channel list and channel history.
# Run: .\test\e2e\channels.ps1 [-Exe <zedu.exe>] [-CredentialsFile <file>] [-SendTo <channel id>]
# Posts only when -SendTo names a channel, since channels are shared.
param([string]$Exe = '', [string]$CredentialsFile = '', [string]$SendTo = '')
. "$PSScriptRoot\_helpers.ps1"
$script:Exe = Get-ZeduExe $Exe
if (-not (Initialize-Session (Get-CredentialsFile $CredentialsFile))) {
    Skip-Test 'channels' 'not signed in and no credentials file'
    Write-Summary 'channels'
}

$channels = Invoke-ZeduCli @('--channels')
Assert-Exit 'channel list' $channels 0
$list = @($channels.Json.channels)
Assert-That 'the channel list has rows' ($list.Count -ge 1) $channels.Raw

$open = @($list | Where-Object { $_.has_access -and -not $_.archived })
if ($open.Count -gt 0) {
    $history = Invoke-ZeduCli @('--channel-messages', $open[0].id)
    Assert-Exit "history of #$($open[0].name)" $history 0
    Assert-That 'the history is a list' ($null -ne $history.Json.messages) $history.Raw
    $messages = @($history.Json.messages)
    if ($messages.Count -gt 0) {
        Assert-That 'messages carry an id and a time' (@($messages | Where-Object { -not $_.id -or -not $_.created_at }).Count -eq 0)
        $times = @($messages | ForEach-Object { [datetime]$_.created_at })
        $sorted = @($times | Sort-Object -Descending)
        Assert-That 'page 1 is newest first' ((Compare-Object $times $sorted -SyncWindow 0).Count -eq 0)
    }
    if ($history.Json.has_more) {
        $page2 = Invoke-ZeduCli @('--channel-messages', $open[0].id, '--page', '2')
        Assert-Exit 'page 2 of the history' $page2 0
    }
} else {
    Skip-Test 'channel history' 'no channel the account can read'
}

$bad = Invoke-ZeduCli @('--channel-messages', 'no-such-channel')
Assert-Exit 'history of an unknown channel fails' $bad 1

if ($SendTo) {
    $text = "CLI e2e check $([guid]::NewGuid().ToString('N').Substring(0, 8))"
    $sent = Invoke-ZeduCli @('--send-channel', $SendTo, $text)
    Assert-Exit 'post in a channel' $sent 0
    $after = Invoke-ZeduCli @('--channel-messages', $SendTo)
    Assert-That 'the post is in the history' ((@($after.Json.messages.text) -match [regex]::Escape($text)).Count -ge 1) $after.Raw
} else {
    Skip-Test 'post in a channel' 'pass -SendTo <channel id> to post'
}

Write-Summary 'channels'
