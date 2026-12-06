# CLI end-to-end: DM paging, search, edit, pin, forward, Later, Threads and
# the Inbox.
# Run: .\test\e2e\conversations.ps1 [-Exe <zedu.exe>] [-CredentialsFile <file>]
# Writes only to the test account's own DM (a note to self): it sends one
# message, edits, pins and forwards it there, saves it for Later and removes
# it again, then deletes both messages.
param([string]$Exe = '', [string]$CredentialsFile = '')
. "$PSScriptRoot\_helpers.ps1"
$script:Exe = Get-ZeduExe $Exe
if (-not (Initialize-Session (Get-CredentialsFile $CredentialsFile))) {
    Skip-Test 'conversations' 'not signed in and no credentials file'
    Write-Summary 'conversations'
}

$me = (Invoke-ZeduCli @('--auth-status')).Json.user

# Runs $Command until $Found says its result holds what we look for, for up to
# about 20 seconds: search indexing can lag behind a send. Returns the last
# result and whether it was found.
function Wait-ForResult {
    param([string[]]$Command, [scriptblock]$Found)
    $result = $null
    for ($try = 1; $try -le 6; $try++) {
        $result = Invoke-ZeduCli $Command
        if ($result.Exit -eq 0 -and (& $Found $result.Json)) {
            return @{ Result = $result; Found = $true; Tries = $try }
        }
        if ($try -lt 6) { Start-Sleep -Seconds 4 }
    }
    return @{ Result = $result; Found = $false; Tries = 6 }
}

# --- Paging through the DM list -------------------------------------------
$page1 = Invoke-ZeduCli @('--dm-conversations')
Assert-Exit 'DM list page 1' $page1 0
Assert-That 'page 1 says it is page 1' ($page1.Json.page -eq 1) $page1.Raw
Assert-That 'page 1 has rows' (@($page1.Json.dms).Count -ge 1) $page1.Raw
Assert-That 'page 1 has paging numbers' ($page1.Json.total_pages -ge 1 -and $null -ne $page1.Json.has_more) $page1.Raw
if ($page1.Json.has_more) {
    $page2 = Invoke-ZeduCli @('--dm-conversations', '--page', '2')
    Assert-Exit 'DM list page 2' $page2 0
    Assert-That 'page 2 says it is page 2' ($page2.Json.page -eq 2) $page2.Raw
    $ids1 = @($page1.Json.dms | Where-Object { $_.channel_id } | ForEach-Object { $_.channel_id })
    $overlap = @($page2.Json.dms | Where-Object { $_.channel_id -and $ids1 -contains $_.channel_id })
    Assert-That 'page 2 repeats no conversation from page 1' ($overlap.Count -eq 0) "repeated: $(@($overlap.channel_id) -join ', ')"
} else {
    Skip-Test 'DM list page 2' 'the account has one page of DMs'
}
$recent = Invoke-ZeduCli @('--dm-conversations', '--recent', 'true')
Assert-Exit 'recent DMs' $recent 0

# --- Note to self: send ----------------------------------------------------
$self = Invoke-ZeduCli @('--dm-open', $me.id)
Assert-Exit 'open the note-to-self DM' $self 0
$selfId = $self.Json.channel_id
$sentIds = @()
$msgId = $null
if ($self.Exit -eq 0) {
    $token = "zcli$([guid]::NewGuid().ToString('N').Substring(0, 12))"
    $text = "CLI conversations check $token"
    $sent = Invoke-ZeduCli @('--send-dm', $selfId, $text)
    Assert-Exit 'send a DM to self' $sent 0
    $history = Invoke-ZeduCli @('--dm-messages', $selfId)
    $mine = @($history.Json.messages | Where-Object { $_.text -match [regex]::Escape($token) })
    Assert-That 'the sent DM is in the history' ($mine.Count -ge 1) $history.Raw
    if ($mine.Count -ge 1) {
        $msgId = $mine[0].id
        $sentIds += $msgId
        Assert-That 'send returns the id the history shows' ($sent.Json.thread_id -eq $msgId) "sent $($sent.Json.thread_id), history $msgId"
    }
}

if ($msgId) {
    # --- Search ------------------------------------------------------------
    $dmSearch = Wait-ForResult @('--dm-search', $selfId, $token) {
        param($json) (@($json.hits | Where-Object { $_.text -match [regex]::Escape($token) }).Count -ge 1)
    }
    Assert-Exit 'search the DM' $dmSearch.Result 0
    Assert-That "DM search finds the message (tries: $($dmSearch.Tries))" $dmSearch.Found "not found after ~20 s: $($dmSearch.Result.Raw)"

    $orgSearch = Wait-ForResult @('--search-messages', $token) {
        param($json) (@($json.results | Where-Object { $_.text -match [regex]::Escape($token) }).Count -ge 1)
    }
    Assert-Exit 'search the workspace' $orgSearch.Result 0
    Assert-That "workspace search finds the message (tries: $($orgSearch.Tries))" $orgSearch.Found "not found after ~20 s: $($orgSearch.Result.Raw)"
    if ($orgSearch.Found) {
        $hit = @($orgSearch.Result.Json.results | Where-Object { $_.text -match [regex]::Escape($token) })[0]
        Assert-That 'the workspace hit names the self DM' ($hit.channel_id -eq $selfId) "hit channel $($hit.channel_id), self DM $selfId"
    }

    # --- Edit --------------------------------------------------------------
    $editedText = "$text edited"
    $edit = Invoke-ZeduCli @('--dm-edit', $selfId, $msgId, $editedText)
    Assert-Exit 'edit the DM' $edit 0
    $after = Invoke-ZeduCli @('--dm-messages', $selfId)
    $row = @($after.Json.messages | Where-Object { $_.id -eq $msgId })
    Assert-That 'the history shows the edit' ($row.Count -eq 1 -and $row[0].text -match [regex]::Escape($editedText)) $after.Raw
    $detail = Invoke-ZeduCli @('--dm-message', $selfId, $msgId)
    Assert-Exit 'read the edited message' $detail 0
    Assert-That 'the message is marked edited' ($detail.Json.message.edited -eq $true) $detail.Raw

    # --- Pin ---------------------------------------------------------------
    $pin = Invoke-ZeduCli @('--dm-pin', $selfId, $msgId)
    Assert-Exit 'pin the DM' $pin 0
    $pinned = Invoke-ZeduCli @('--dm-message', $selfId, $msgId)
    if ($null -eq $pinned.Json.message.pinned) {
        Skip-Test 'the message is marked pinned' "the DM history sends no pin flag (fields: $(@($pinned.Json.message.keys) -join ', '))"
    } else {
        Assert-That 'the message is marked pinned' ($pinned.Json.message.pinned -eq $true) $pinned.Raw
    }
    Skip-Test 'unpin the DM' 'the app has no unpin call (DmRepository.pinMessage only pins)'

    # --- Forward -----------------------------------------------------------
    $forward = Invoke-ZeduCli @('--dm-forward', $selfId, $msgId, $selfId)
    Assert-Exit 'forward the DM to self' $forward 0
    $afterForward = Invoke-ZeduCli @('--dm-messages', $selfId)
    $copies = @($afterForward.Json.messages | Where-Object { $_.text -match [regex]::Escape($token) -and $sentIds -notcontains $_.id })
    Assert-That 'the forwarded copy is in the history' ($copies.Count -ge 1) $afterForward.Raw
    foreach ($copy in $copies) { $sentIds += $copy.id }

    # --- Later -------------------------------------------------------------
    $save = Invoke-ZeduCli @('--later-save', $selfId, $msgId)
    Assert-Exit 'save the DM for Later' $save 0
    $later = Invoke-ZeduCli @('--later-list')
    Assert-Exit 'Later list' $later 0
    $saved = @($later.Json.items | Where-Object { $_.id -eq $msgId })
    Assert-That 'Later lists the saved DM' ($saved.Count -ge 1) $later.Raw
    if ($saved.Count -ge 1) {
        Assert-That 'the Later item names the self DM' ($saved[0].channel_id -eq $selfId) ($saved[0] | ConvertTo-Json -Compress)
        $locate = Invoke-ZeduCli @('--later-locate', $saved[0].id)
        Assert-Exit 'open the saved DM from Later' $locate 0
        Assert-That 'Later finds it in its conversation' ($locate.Json.found -eq $true) $locate.Raw
        $remove = Invoke-ZeduCli @('--later-remove', $saved[0].id)
        Assert-Exit 'remove the DM from Later' $remove 0
        $laterAfter = Invoke-ZeduCli @('--later-list')
        Assert-That 'Later no longer lists it' (@($laterAfter.Json.items | Where-Object { $_.id -eq $msgId }).Count -eq 0) $laterAfter.Raw
    }
} else {
    Skip-Test 'search, edit, pin, forward and Later' 'no message was sent'
}

# --- Threads ---------------------------------------------------------------
$threads = Invoke-ZeduCli @('--threads')
Assert-Exit 'Threads page 1' $threads 0
Assert-That 'Threads has a list and paging' ($null -ne $threads.Json.threads -and $null -ne $threads.Json.has_more -and $threads.Json.unseen_count -ge 0) $threads.Raw
Assert-That 'every thread has an id and a channel' (@($threads.Json.threads | Where-Object { -not $_.id -or -not $_.channel_id -or $_.message_count -lt 1 }).Count -eq 0) $threads.Raw
if ($threads.Json.has_more) {
    $threads2 = Invoke-ZeduCli @('--threads', '--page', '2')
    Assert-Exit 'Threads page 2' $threads2 0
}

# --- Inbox -----------------------------------------------------------------
$inbox = Invoke-ZeduCli @('--inbox')
Assert-Exit 'Inbox' $inbox 0
Assert-That 'the Inbox reads at least one workspace' ($inbox.Json.workspaces -ge 1) $inbox.Raw
Assert-That 'no workspace failed to load' (@($inbox.Json.failed_workspaces).Count -eq 0) "failed: $(@($inbox.Json.failed_workspaces) -join ', ')"
Assert-That 'the Inbox has rows' (@($inbox.Json.items).Count -ge 1) $inbox.Raw
Assert-That 'every Inbox row names its workspace and kind' (@($inbox.Json.items | Where-Object { -not $_.workspace_id -or $_.kind -notin @('directMessage', 'groupMessage') }).Count -eq 0) $inbox.Raw
$times = @($inbox.Json.items | ForEach-Object { [datetime]$_.last_activity_at })
$sorted = @($times | Sort-Object -Descending)
Assert-That 'the Inbox is newest first' ($times.Count -eq 0 -or (Compare-Object $times $sorted -SyncWindow 0).Count -eq 0)

# --- Clean up --------------------------------------------------------------
foreach ($id in $sentIds) {
    $del = Invoke-ZeduCli @('--delete-dm', $selfId, $id)
    Assert-Exit "delete $id" $del 0
}
if ($sentIds.Count -gt 0) {
    $final = Invoke-ZeduCli @('--dm-messages', $selfId)
    Assert-That 'the test messages are gone' (@($final.Json.messages | Where-Object { $_.text -match [regex]::Escape($token) }).Count -eq 0) $final.Raw
}

# --- Wrong ids and command lines --------------------------------------------
if ($selfId) {
    $badFind = Invoke-ZeduCli @('--dm-message', $selfId, 'no-such-message')
    Assert-Exit 'an unknown message fails' $badFind 1
    $badForward = Invoke-ZeduCli @('--dm-forward', $selfId, 'no-such-message', $selfId)
    Assert-Exit 'forwarding an unknown message fails' $badForward 1
}
$badEdit = Invoke-ZeduCli @('--dm-edit', 'no-such-channel', 'no-such-message', 'x')
Assert-Exit 'editing in an unknown DM fails' $badEdit 1
$badLocate = Invoke-ZeduCli @('--later-locate', 'no-such-saved-id')
Assert-Exit 'locating an unknown Later item fails' $badLocate 1

$usage = @(
    @{ Name = '--dm-edit without text'; Args = @('--dm-edit', 'a', 'b') },
    @{ Name = '--dm-pin without a message'; Args = @('--dm-pin', 'a') },
    @{ Name = '--dm-forward without a destination'; Args = @('--dm-forward', 'a', 'b') },
    @{ Name = '--dm-search without a query'; Args = @('--dm-search', 'a') },
    @{ Name = '--dm-message without a message'; Args = @('--dm-message', 'a') },
    @{ Name = '--search-messages without a query'; Args = @('--search-messages') },
    @{ Name = '--later-save without a message'; Args = @('--later-save', 'a') },
    @{ Name = '--later-remove without an id'; Args = @('--later-remove') },
    @{ Name = '--later-locate without an id'; Args = @('--later-locate') },
    @{ Name = '--threads page 0'; Args = @('--threads', '--page', '0') },
    @{ Name = '--dm-conversations page 0'; Args = @('--dm-conversations', '--page', '0') },
    @{ Name = '--dm-conversations --recent maybe'; Args = @('--dm-conversations', '--recent', 'maybe') },
    @{ Name = '--inbox --limit 0'; Args = @('--inbox', '--limit', '0') }
)
foreach ($case in $usage) {
    Assert-Exit "$($case.Name) is a usage error" (Invoke-ZeduCli $case.Args) 2
}

Write-Summary 'conversations'
