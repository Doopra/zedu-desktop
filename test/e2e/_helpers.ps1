# Shared helpers for the CLI end-to-end scripts in this folder.
# Dot-source it: . "$PSScriptRoot\_helpers.ps1"
#
# Each script runs `zedu.exe --cli <command> --out <file>` against the backend
# in .env (staging for debug builds) and checks the JSON it writes.

$ErrorActionPreference = 'Stop'
$script:ProjectRoot = Resolve-Path "$PSScriptRoot\..\.."
$script:Passed = 0
$script:Failed = 0
$script:Skipped = 0
# Added to every command, e.g. @('--org', $id) to run in one workspace.
$script:ExtraCliArgs = @()

function Get-ZeduExe {
    param([string]$Override)
    if ($Override) { return $Override }
    $candidate = Join-Path $script:ProjectRoot 'build\windows\x64\runner\Debug\zedu.exe'
    if (-not (Test-Path $candidate)) {
        Write-Host "ERROR: $candidate not found. Run 'flutter build windows --debug' first, or pass -Exe." -ForegroundColor Red
        exit 2
    }
    return $candidate
}

# The staging test account's credentials file (EMAIL=, PASSWORD=). Its values
# are never printed.
function Get-CredentialsFile {
    param([string]$Override)
    if ($Override) { return $Override }
    if ($env:ZEDU_TEST_CREDENTIALS) { return $env:ZEDU_TEST_CREDENTIALS }
    return 'D:/Code/zedu-scratch/staging-test-account.env'
}

# Runs one CLI command. Returns @{ Exit; Json; Raw; Stderr; Seconds }.
function Invoke-ZeduCli {
    param([Parameter(Mandatory)][string[]]$CliArgs)
    $outFile = Join-Path $env:TEMP "zedu-cli-$PID.json"
    $stdout = Join-Path $env:TEMP "zedu-cli-$PID.out.txt"
    $stderr = Join-Path $env:TEMP "zedu-cli-$PID.err.txt"
    Remove-Item $outFile -ErrorAction SilentlyContinue
    $all = @('--cli') + $CliArgs + $script:ExtraCliArgs + @('--out', $outFile)
    # Start-Process joins arguments with spaces, so quote any that hold one.
    $quoted = $all | ForEach-Object { if ($_ -match '\s') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $proc = Start-Process -FilePath $script:Exe -ArgumentList $quoted -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    $raw = if (Test-Path $outFile) { Get-Content $outFile -Raw } else { '' }
    $json = $null
    if ($raw) { $json = $raw | ConvertFrom-Json }
    return @{
        Exit = $proc.ExitCode
        Json = $json
        Raw = $raw
        Stderr = (Get-Content $stderr -Raw -ErrorAction SilentlyContinue)
        Seconds = [math]::Round($watch.Elapsed.TotalSeconds, 1)
    }
}

function Write-Result {
    param([string]$Status, [string]$Name, [string]$Detail = '')
    $color = @{ PASS = 'Green'; FAIL = 'Red'; SKIP = 'Yellow' }[$Status]
    $line = "[$Status] $Name"
    if ($Detail) { $line += " -- $Detail" }
    Write-Host $line -ForegroundColor $color
}

# Records one check. $Condition is the result of the check.
function Assert-That {
    param([string]$Name, [bool]$Condition, [string]$Detail = '')
    if ($Condition) {
        $script:Passed++
        Write-Result PASS $Name
    } else {
        $script:Failed++
        Write-Result FAIL $Name $Detail
    }
}

function Assert-Exit {
    param([string]$Name, $Result, [int]$Expected = 0)
    $detail = "exit $($Result.Exit), expected $Expected. Output: $($Result.Raw)"
    Assert-That "$Name (exit $Expected, $($Result.Seconds)s)" ($Result.Exit -eq $Expected) $detail
}

function Skip-Test {
    param([string]$Name, [string]$Reason)
    $script:Skipped++
    Write-Result SKIP $Name $Reason
}

# Signs in with the test account unless a session is stored. Returns $true
# when signed in.
function Initialize-Session {
    param([string]$CredentialsFile)
    $status = Invoke-ZeduCli @('--auth-status')
    if ($status.Exit -eq 0 -and $status.Json.signed_in) { return $true }
    if (-not (Test-Path $CredentialsFile)) { return $false }
    $login = Invoke-ZeduCli @('--login', '--credentials-file', $CredentialsFile)
    Assert-Exit 'sign in with the test account' $login 0
    return ($login.Exit -eq 0)
}

function Write-Summary {
    param([string]$Suite)
    $color = if ($script:Failed -eq 0) { 'Green' } else { 'Red' }
    Write-Host "== $Suite`: $($script:Passed) passed, $($script:Failed) failed, $($script:Skipped) skipped" -ForegroundColor $color
    if ($script:Failed -gt 0) { exit 1 }
    exit 0
}
