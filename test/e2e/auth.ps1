# CLI end-to-end: help, errors, sign-in and sign-out.
# Run: .\test\e2e\auth.ps1 [-Exe <zedu.exe>] [-CredentialsFile <file>]
# Leaves the test account signed in, as the other scripts expect.
param([string]$Exe = '', [string]$CredentialsFile = '')
. "$PSScriptRoot\_helpers.ps1"
$script:Exe = Get-ZeduExe $Exe
$creds = Get-CredentialsFile $CredentialsFile

$help = Invoke-ZeduCli @('--help')
Assert-Exit 'help' $help 0
Assert-That 'help lists the commands' ($help.Json.commands.Count -ge 10)

$unknown = Invoke-ZeduCli @('--no-such-command')
Assert-Exit 'an unknown command is a usage error' $unknown 2
Assert-That 'the error names the command' ($unknown.Json.error -like '*--no-such-command*') $unknown.Raw

$missing = Invoke-ZeduCli @('--dm-messages')
Assert-Exit 'a missing value is a usage error' $missing 2

$logout = Invoke-ZeduCli @('--logout')
Assert-Exit 'sign out' $logout 0
$status = Invoke-ZeduCli @('--auth-status')
Assert-That 'signed out afterwards' ($status.Exit -eq 0 -and -not $status.Json.signed_in) $status.Raw

$signedOut = Invoke-ZeduCli @('--dms')
Assert-Exit 'a signed-in command while signed out' $signedOut 3

$noFile = Invoke-ZeduCli @('--login')
Assert-Exit 'sign in without a credentials file' $noFile 2

if (-not (Test-Path $creds)) {
    Skip-Test 'sign in' "no credentials file at $creds"
    Write-Summary 'auth'
}

# A wrong password, from a temporary file holding the real email.
$email = (Get-Content $creds | Where-Object { $_ -match '^\s*EMAIL\s*=' } | Select-Object -First 1) -replace '^\s*EMAIL\s*=\s*', ''
$wrong = Join-Path $env:TEMP "zedu-cli-wrong-$PID.env"
Set-Content $wrong "EMAIL=$email`nPASSWORD=not-the-password-$PID"
$rejected = Invoke-ZeduCli @('--login', '--credentials-file', $wrong)
Remove-Item $wrong
Assert-Exit 'sign in with a wrong password fails' $rejected 1
Assert-That 'the error says the credentials are wrong' ($rejected.Json.error -like '*Invalid email or password*') $rejected.Raw

$login = Invoke-ZeduCli @('--login', '--credentials-file', $creds)
Assert-Exit 'sign in' $login 0
Assert-That 'sign-in returns the account' ($login.Json.user.email -eq $email) 'email differs from the credentials file'

$status = Invoke-ZeduCli @('--auth-status')
Assert-That 'the session is kept for the next run' ($status.Exit -eq 0 -and $status.Json.signed_in -and $status.Json.user.email -eq $email) $status.Raw

Write-Summary 'auth'
