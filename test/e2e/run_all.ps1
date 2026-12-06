# Runs every CLI end-to-end script in this folder and reports the total.
# Run: .\test\e2e\run_all.ps1 [-Exe <zedu.exe>] [-CredentialsFile <file>]
param([string]$Exe = '', [string]$CredentialsFile = '')
$failed = @()
$suites = Get-ChildItem $PSScriptRoot -Filter '*.ps1' |
    Where-Object { $_.Name -notin @('_helpers.ps1', 'run_all.ps1') } |
    Sort-Object { if ($_.Name -eq 'auth.ps1') { 0 } else { 1 } }, Name
foreach ($suite in $suites) {
    Write-Host "`n### $($suite.BaseName)" -ForegroundColor Cyan
    & pwsh -NoProfile -File $suite.FullName -Exe $Exe -CredentialsFile $CredentialsFile
    if ($LASTEXITCODE -ne 0) { $failed += $suite.BaseName }
}
if ($failed.Count -gt 0) {
    Write-Host "`nFAILED: $($failed -join ', ')" -ForegroundColor Red
    exit 1
}
Write-Host "`nAll CLI suites passed." -ForegroundColor Green
