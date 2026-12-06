# CLI end-to-end: workspaces, the DM list, DM history and sending a DM.
# Run: .\test\e2e\dms.ps1 [-Exe <zedu.exe>] [-CredentialsFile <file>]
# Sends one message, to the test account's own DM (a note to self).
param([string]$Exe = '', [string]$CredentialsFile = '')
. "$PSScriptRoot\_helpers.ps1"
$script:Exe = Get-ZeduExe $Exe
if (-not (Initialize-Session (Get-CredentialsFile $CredentialsFile))) {
    Skip-Test 'DMs' 'not signed in and no credentials file'
    Write-Summary 'dms'
}

$me = (Invoke-ZeduCli @('--auth-status')).Json.user

$ws = Invoke-ZeduCli @('--workspaces')
Assert-Exit 'workspaces' $ws 0
Assert-That 'at least one workspace' ($ws.Json.workspaces.Count -ge 1) $ws.Raw
Assert-That 'the selected workspace is listed' (@($ws.Json.workspaces.id) -contains $ws.Json.selected) $ws.Raw

$badOrg = Invoke-ZeduCli @('--dms', '--org', 'no-such-org')
Assert-Exit 'an unknown --org is a usage error' $badOrg 2

$dms = Invoke-ZeduCli @('--dms')
Assert-Exit 'DM list' $dms 0
$list = @($dms.Json.dms)
Assert-That 'the DM list has rows' ($list.Count -ge 1) $dms.Raw
# Group DMs have no single participant.
Assert-That 'every one-to-one row names its participant' (@($list | Where-Object { $_.channel_type -notmatch 'group' -and -not $_.participant_id }).Count -eq 0)

$started = @($list | Where-Object { $_.started })
if ($started.Count -gt 0) {
    $history = Invoke-ZeduCli @('--dm-messages', $started[0].channel_id)
    Assert-Exit 'history of a started DM' $history 0
    Assert-That 'the history is a list' ($null -ne $history.Json.messages) $history.Raw
} else {
    Skip-Test 'history of a started DM' 'no started DM in the list'
}

$notStarted = @($list | Where-Object { -not $_.started })
if ($notStarted.Count -gt 0) {
    # The GUI starts such a DM when it is opened; the CLI does the same.
    $opened = Invoke-ZeduCli @('--dm-open', $notStarted[0].participant_id)
    Assert-Exit 'start a DM with someone not messaged yet' $opened 0
    Assert-That 'starting it gives a channel id' ([bool]$opened.Json.channel_id) $opened.Raw
    $history = Invoke-ZeduCli @('--dm-messages', $opened.Json.channel_id)
    Assert-Exit 'history of the DM just started' $history 0
} else {
    Skip-Test 'start a DM' 'everyone in the list has been messaged'
}

# Group DM (#2315): created on the server, as web's New chat does. The server
# reuses the group with the same members, so repeat runs add nothing new.
$oneMember = Invoke-ZeduCli @('--group-dm-create', 'someone')
Assert-Exit 'a group needs at least two other people' $oneMember 2
$others = @($list | Where-Object { $_.started -and $_.participant_id -and $_.participant_id -ne $me.id -and $_.channel_type -notmatch 'group' } |
    Select-Object -ExpandProperty participant_id -Unique)
if ($others.Count -ge 2) {
    $group = Invoke-ZeduCli @('--group-dm-create', $others[0], $others[1])
    Assert-Exit 'create a group DM' $group 0
    Assert-That 'creating it gives a channel id' ([bool]$group.Json.channel_id) $group.Raw
    $again = Invoke-ZeduCli @('--group-dm-create', $others[1], $others[0])
    Assert-Exit 'create the same group DM again' $again 0
    Assert-That 'the same members give the same group' ($again.Json.channel_id -eq $group.Json.channel_id) $again.Raw
    $groupHistory = Invoke-ZeduCli @('--group-dm-messages', $group.Json.channel_id)
    Assert-Exit 'the server has the group (its history loads)' $groupHistory 0
    # The server pages the DM list (newest first), and a reused group can sit
    # past the first page, so look through the pages.
    $found = $false
    $lastPage = $null
    for ($page = 1; $page -le 20 -and -not $found; $page++) {
        $lastPage = Invoke-ZeduCli @('--dm-conversations', '--page', "$page")
        $found = @($lastPage.Json.dms.channel_id) -contains $group.Json.channel_id
        if (-not $lastPage.Json.has_more) { break }
    }
    if ($found) {
        Assert-That 'the group is in the DM list' $true
    } else {
        # Known backend gap: GET /organisations/{org}/dms leaves out group DMs
        # created with POST /group-dms. Turn this back into an assertion once
        # the backend lists them.
        Skip-Test 'the group is in the DM list' 'the server DM list leaves out group DMs (backend gap)'
    }
} else {
    Skip-Test 'create a group DM' 'fewer than two people with a started DM'
}

$bad = Invoke-ZeduCli @('--dm-messages', 'no-such-channel')
Assert-Exit 'history of an unknown DM fails' $bad 1

$badPage = Invoke-ZeduCli @('--dm-messages', 'x', '--page', '0')
Assert-Exit 'page 0 is a usage error' $badPage 2

# Group DMs (#2953) load their history from /group-dms/channels/{id}/threads.
$groups = @($list | Where-Object { $_.started -and $_.channel_type -match 'group' })
if ($groups.Count -gt 0) {
    $groupHistory = Invoke-ZeduCli @('--group-dm-messages', $groups[0].channel_id)
    Assert-Exit 'history of a group DM' $groupHistory 0
    Assert-That 'the group history is a list' ($null -ne $groupHistory.Json.messages) $groupHistory.Raw
} else {
    Skip-Test 'history of a group DM' 'no group DM in the list'
}

# Note to self: send, then read it back.
$self = Invoke-ZeduCli @('--dm-open', $me.id)
Assert-Exit 'open the note-to-self DM' $self 0
if ($self.Exit -eq 0) {
    $text = "CLI e2e check $([guid]::NewGuid().ToString('N').Substring(0, 8))"
    $sent = Invoke-ZeduCli @('--send-dm', $self.Json.channel_id, $text)
    Assert-Exit 'send a DM' $sent 0
    $after = Invoke-ZeduCli @('--dm-messages', $self.Json.channel_id)
    Assert-That 'the sent DM is in the history' ((@($after.Json.messages.text) -match [regex]::Escape($text)).Count -ge 1) $after.Raw
}

Write-Summary 'dms'
