# CLI end-to-end: profile, notification preferences, security, organisation,
# team, roles, billing, credits, people, status, presence and Buzz.
# Run: .\test\e2e\account.ps1 [-Exe <zedu.exe>] [-CredentialsFile <file>] [-CreateMeeting]
# Changes the test account's profile title, one notification preference, its
# custom status and its presence, and puts each back before it exits, even
# when a check fails. Creates a Buzz meeting only with -CreateMeeting (the
# server keeps it; there is no way to delete one).
param([string]$Exe = '', [string]$CredentialsFile = '', [switch]$CreateMeeting)
. "$PSScriptRoot\_helpers.ps1"
$script:Exe = Get-ZeduExe $Exe

# Wrong command lines need no session.
foreach ($case in @(
        @{ Name = 'profile-update without a field'; Args = @('--profile-update') },
        @{ Name = 'profile-update of a field it may not change'; Args = @('--profile-update', 'email', 'x@example.com') },
        @{ Name = 'notification-prefs-set with nothing to set'; Args = @('--notification-prefs-set') },
        @{ Name = 'notification-prefs-set with a bad --email'; Args = @('--notification-prefs-set', '--email', 'maybe') },
        @{ Name = 'notification-prefs-set with a bad --mode'; Args = @('--notification-prefs-set', '--mode', 'loud') },
        @{ Name = 'set-status without text'; Args = @('--set-status') },
        @{ Name = 'set-status with a bad --clear-after'; Args = @('--set-status', 'x', '--clear-after', 'forever') },
        @{ Name = 'set-presence without a value'; Args = @('--set-presence') },
        @{ Name = 'set-presence with a bad value'; Args = @('--set-presence', 'sideways') },
        @{ Name = 'login-audit page 0'; Args = @('--login-audit', '--page', '0') },
        @{ Name = 'people page 0'; Args = @('--people', '--page', '0') },
        @{ Name = 'notification-feed-read without an id'; Args = @('--notification-feed-read') },
        @{ Name = 'team-member-remove without a user id'; Args = @('--team-member-remove') }
    )) {
    $r = Invoke-ZeduCli $case.Args
    Assert-Exit "$($case.Name) is a usage error" $r 2
}

if (-not (Initialize-Session (Get-CredentialsFile $CredentialsFile))) {
    Skip-Test 'account' 'not signed in and no credentials file'
    Write-Summary 'account'
}

$me = (Invoke-ZeduCli @('--auth-status')).Json.user
$ws = Invoke-ZeduCli @('--workspaces')
Assert-Exit 'workspaces' $ws 0
$orgId = $ws.Json.selected
$selected = @($ws.Json.workspaces | Where-Object { $_.id -eq $orgId }) | Select-Object -First 1

# ── Reads ──────────────────────────────────────────────────────────────────

$account = Invoke-ZeduCli @('--profile')
Assert-Exit 'profile' $account 0
Assert-That 'the profile is the signed-in account' ($account.Json.email -eq $me.email -and $account.Json.username -eq $me.username) $account.Raw
# The test account has no name or timezone set, so only their presence is checked.
Assert-That 'the profile carries name and timezone fields' ($null -ne $account.Json.full_name -and $null -ne $account.Json.timezone) $account.Raw

$prefs = Invoke-ZeduCli @('--notification-prefs')
Assert-Exit 'notification preferences' $prefs 0
Assert-That 'the preferences are for the selected workspace' ($prefs.Json.org_id -eq $orgId) $prefs.Raw
Assert-That 'the notification mode is known' (@('all', 'mentions', 'none') -contains $prefs.Json.mode) $prefs.Raw
Assert-That 'email notifications is true or false' ($prefs.Json.email_notifications -is [bool]) $prefs.Raw

# The in-app notifications feed the Notifications page shows (#33700).
$feed = Invoke-ZeduCli @('--notification-feed')
Assert-Exit 'notifications feed' $feed 0
Assert-That 'the feed is for the selected workspace' ($feed.Json.org_id -eq $orgId) $feed.Raw
Assert-That 'the feed is a list' ($null -ne $feed.Json.notifications) $feed.Raw
Assert-That 'has_more is true or false' ($feed.Json.has_more -is [bool]) $feed.Raw
$unreadNotes = @($feed.Json.notifications | Where-Object { -not $_.read })
if ($unreadNotes.Count -gt 0) {
    # Marking read is what opening it on the page does; there is no unread call to undo it.
    $markRead = Invoke-ZeduCli @('--notification-feed-read', $unreadNotes[0].id)
    Assert-Exit 'mark a notification read' $markRead 0
    $again = Invoke-ZeduCli @('--notification-feed')
    $sameNote = @($again.Json.notifications | Where-Object { $_.id -eq $unreadNotes[0].id })[0]
    Assert-That 'the feed shows it read' ($null -eq $sameNote -or $sameNote.read) $again.Raw
} else {
    Skip-Test 'mark a notification read' 'no unread notification in the feed'
}

$sessions = Invoke-ZeduCli @('--security-sessions')
Assert-Exit 'security sessions' $sessions 0
Assert-That 'at least one session is live (this one)' (@($sessions.Json.sessions | Where-Object { $_.live }).Count -ge 1) $sessions.Raw

$audit = Invoke-ZeduCli @('--login-audit')
Assert-Exit 'login audit' $audit 0
Assert-That 'the login audit is page 1' ($audit.Json.page -eq 1) $audit.Raw
Assert-That 'the login audit has entries (this account has signed in)' (@($audit.Json.entries).Count -ge 1) $audit.Raw
Assert-That 'a page holds at most 10 entries' (@($audit.Json.entries).Count -le 10) $audit.Raw
$small = Invoke-ZeduCli @('--login-audit', '--limit', '2')
Assert-Exit 'login audit with --limit 2' $small 0
Assert-That '--limit 2 gives at most 2 entries' (@($small.Json.entries).Count -le 2) $small.Raw
if ($small.Json.has_more) {
    $next = Invoke-ZeduCli @('--login-audit', '--limit', '2', '--page', '2')
    Assert-Exit 'login audit page 2' $next 0
    Assert-That 'login audit page 2 is page 2' ($next.Json.page -eq 2) $next.Raw
    $overlap = @($next.Json.entries.id | Where-Object { @($small.Json.entries.id) -contains $_ })
    Assert-That 'login audit pages do not repeat entries' ($overlap.Count -eq 0) $next.Raw
} else {
    Skip-Test 'login audit page 2' 'only one page of sign-ins'
}

$org = Invoke-ZeduCli @('--org-profile')
Assert-Exit 'organisation profile' $org 0
Assert-That 'the organisation profile is the selected workspace' ($org.Json.id -eq $orgId) $org.Raw
Assert-That 'the organisation name matches the workspace list' ($org.Json.name -eq $selected.name) "profile '$($org.Json.name)', workspace list '$($selected.name)'"
$orgById = Invoke-ZeduCli @('--org-profile', $orgId)
Assert-Exit 'organisation profile by id' $orgById 0
Assert-That 'the id given is the profile read' ($orgById.Json.id -eq $orgId) $orgById.Raw

$team = Invoke-ZeduCli @('--team-members')
Assert-Exit 'team members' $team 0
$teamIds = @($team.Json.members.id)
Assert-That 'the signed-in user is a team member' ($teamIds -contains $me.id) "$($teamIds.Count) members listed"
Assert-That 'every team member has an id and a known status' (@($team.Json.members | Where-Object { -not $_.id -or @('active', 'pending', 'inactive') -notcontains $_.status }).Count -eq 0) $team.Raw

$roles = Invoke-ZeduCli @('--roles')
Assert-Exit 'roles' $roles 0
Assert-That 'the workspace has roles' (@($roles.Json.roles).Count -ge 1) $roles.Raw
Assert-That 'every role has a name' (@($roles.Json.roles | Where-Object { -not $_.name }).Count -eq 0) $roles.Raw

$billing = Invoke-ZeduCli @('--billing')
Assert-Exit 'billing' $billing 0
Assert-That 'billing names a plan' ([string]$billing.Json.plan -like 'Zedu *') $billing.Raw
Assert-That 'billing lists payments' ($null -ne $billing.Json.payments) $billing.Raw

$packages = Invoke-ZeduCli @('--credit-packages')
Assert-Exit 'credit packages' $packages 0
Assert-That 'there are credit packages' (@($packages.Json.packages).Count -ge 1) $packages.Raw
Assert-That 'every package has an id and a name' (@($packages.Json.packages | Where-Object { -not $_.id -or -not $_.name }).Count -eq 0) $packages.Raw

$usage = Invoke-ZeduCli @('--credit-usage')
Assert-Exit 'credit usage' $usage 0
Assert-That 'the balance is a number' ($usage.Json.balance -is [long] -or $usage.Json.balance -is [int]) $usage.Raw
$report = Invoke-ZeduCli @('--credit-report')
Assert-Exit 'credit usage report' $report 0
Assert-That 'the report and the usage agree on the balance' ($report.Json.balance -eq $usage.Json.balance) "usage $($usage.Json.balance), report $($report.Json.balance)"

$txns = Invoke-ZeduCli @('--credit-transactions')
Assert-Exit 'credit transactions' $txns 0
Assert-That 'the transactions are a list' ($null -ne $txns.Json.transactions) $txns.Raw

$people = Invoke-ZeduCli @('--people')
Assert-Exit 'people' $people 0
$page1 = @($people.Json.members)
Assert-That 'people page 1 has members' ($page1.Count -ge 1) $people.Raw
Assert-That 'the member count covers the page' ($people.Json.total_items -ge $page1.Count) $people.Raw
if (-not $people.Json.has_more) {
    Assert-That 'the signed-in user is among the people' (@($page1.id) -contains $me.id) "$($page1.Count) members listed"
}
if ($people.Json.has_more) {
    $people2 = Invoke-ZeduCli @('--people', '--page', '2')
    Assert-Exit 'people page 2' $people2 0
    Assert-That 'people page 2 has members' (@($people2.Json.members).Count -ge 1) $people2.Raw
    $overlap = @($people2.Json.members.id | Where-Object { @($page1.id) -contains $_ })
    Assert-That 'people pages do not repeat members' ($overlap.Count -eq 0) "$($overlap.Count) repeated"
} else {
    Skip-Test 'people page 2' "only $($page1.Count) members, one page"
}
if ($me.username) {
    $found = Invoke-ZeduCli @('--people', '--search', $me.username)
    Assert-Exit 'people search for the test user' $found 0
    Assert-That 'searching for the username finds the test user' (@($found.Json.members.id) -contains $me.id) $found.Raw
} else {
    Skip-Test 'people search' 'the test account has no username'
}
$nobody = Invoke-ZeduCli @('--people', '--search', "zz-no-such-person-$([guid]::NewGuid().ToString('N').Substring(0, 8))")
Assert-Exit 'people search with no match' $nobody 0
Assert-That 'a search with no match lists nobody' (@($nobody.Json.members).Count -eq 0) $nobody.Raw

# Ids the server doesn't know.
$bad = Invoke-ZeduCli @('--team-members', '00000000-0000-0000-0000-000000000000')
Assert-Exit '--team-members for an unknown organisation fails' $bad 1
# Removes nobody: zedu-be answers DELETE /organisations/{org}/users/{id} for
# an id that is not a uuid with its own 400 ("invalid user id format"), which
# shows the app calls that route. The old /profile/organization/members/{id}
# route doesn't exist and answered 404 (#581).
$remove = Invoke-ZeduCli @('--team-member-remove', 'not-a-user-id')
Assert-Exit '--team-member-remove with a malformed id fails' $remove 1
Assert-That 'member removal reaches the organisation users route' ($remove.Raw -match 'user id') $remove.Raw
# zedu-be answers GET /organisations/{id} and /organisations/{id}/roles for an
# unknown id with the caller's own workspace, so the app can't tell.
Skip-Test '--org-profile / --roles for an unknown organisation' 'zedu-be returns the caller''s workspace for an unknown id'
$badOrg = Invoke-ZeduCli @('--credit-usage', '--org', 'no-such-org')
Assert-Exit 'an unknown --org is a usage error' $badOrg 2

# ── Round trips, each restored in finally ──────────────────────────────────

# Profile title.
$origTitle = [string]$account.Json.title
$newTitle = "CLI e2e $([guid]::NewGuid().ToString('N').Substring(0, 8))"
if (-not $origTitle) {
    # zedu-be's PATCH /profile skips empty strings (a GORM struct update), so
    # a cleared title can't be saved and the original couldn't be put back.
    Skip-Test 'profile title round trip' 'the account has no title, and zedu-be cannot clear one'
} else {
try {
    $set = Invoke-ZeduCli @('--profile-update', 'title', $newTitle)
    Assert-Exit 'change the profile title' $set 0
    Assert-That 'the server holds the new title' ($set.Json.profile.title -eq $newTitle) $set.Raw
    Assert-That 'changing the title leaves the name alone' ($set.Json.profile.full_name -eq $account.Json.full_name) $set.Raw
} finally {
    $restoreArgs = if ($origTitle) { @('--profile-update', 'title', $origTitle) } else { @('--profile-update', 'title') }
    $restore = Invoke-ZeduCli $restoreArgs
    Assert-Exit 'restore the profile title' $restore 0
    Assert-That 'the title is back' ([string]$restore.Json.profile.title -eq $origTitle) "expected '$origTitle'. $($restore.Raw)"
}
}

# Email notifications.
$origEmail = [bool]$prefs.Json.email_notifications
$flipped = if ($origEmail) { 'false' } else { 'true' }
$back = if ($origEmail) { 'true' } else { 'false' }
try {
    $set = Invoke-ZeduCli @('--notification-prefs-set', '--email', $flipped)
    Assert-Exit 'flip email notifications' $set 0
    Assert-That 'the server holds the flipped setting' ($set.Json.email_notifications -eq (-not $origEmail)) $set.Raw
    Assert-That 'flipping email leaves the mode alone' ($set.Json.mode -eq $prefs.Json.mode) $set.Raw
} finally {
    $restore = Invoke-ZeduCli @('--notification-prefs-set', '--email', $back)
    Assert-Exit 'restore email notifications' $restore 0
    Assert-That 'email notifications is back' ($restore.Json.email_notifications -eq $origEmail) $restore.Raw
}

# Custom status: only when none is set, because a status's exact expiry
# can't be set again.
$status = Invoke-ZeduCli @('--my-status')
Assert-Exit 'my status' $status 0
Assert-That 'presence is true or false' ($status.Json.online -is [bool]) $status.Raw
if ($status.Exit -eq 0 -and -not $status.Json.has_custom_status) {
    $text = "CLI e2e status $([guid]::NewGuid().ToString('N').Substring(0, 8))"
    try {
        # Clears itself after 30 minutes should the restore below fail.
        $set = Invoke-ZeduCli @('--set-status', $text, '--clear-after', '30m')
        Assert-Exit 'set a custom status' $set 0
        Assert-That 'the server holds the status text' ($set.Json.status.text -eq $text) $set.Raw
        Assert-That 'the status has an expiry' ([bool]$set.Json.status.expires_at) $set.Raw
    } finally {
        $clear = Invoke-ZeduCli @('--clear-status')
        Assert-Exit 'clear the custom status' $clear 0
        Assert-That 'no custom status afterwards' (-not $clear.Json.status.has_custom_status) $clear.Raw
    }
} else {
    Skip-Test 'set and clear a custom status' 'the account already has a custom status, which could not be restored exactly'
}

# Presence. zedu-be accepts POST /profile/presence, but GET /profile and
# GET /profile/presence still say online on the next request, and the app picks
# the direction of its toggle from that. Toggling here could leave the account
# away with no way back, so only the read is checked (above).
Skip-Test 'presence round trip' 'zedu-be does not keep a presence change (reads back online)'

# ── Buzz ───────────────────────────────────────────────────────────────────

if ($CreateMeeting) {
    $meeting = Invoke-ZeduCli @('--buzz-meeting-create')
    Assert-Exit 'create a Buzz meeting' $meeting 0
    Assert-That 'the meeting has a code' ([bool]$meeting.Json.code) $meeting.Raw
    Assert-That 'the link ends with the code' ($meeting.Json.link -like "*/buzz/$($meeting.Json.code)") $meeting.Raw
} else {
    Skip-Test 'create a Buzz meeting' 'pass -CreateMeeting (the meeting stays on the server)'
}

Write-Summary 'account'
