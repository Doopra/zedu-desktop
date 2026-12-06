# CLI end-to-end: the Files page (files, folders, pins, trash).
# Run: .\test\e2e\files.ps1 [-Exe <zedu.exe>] [-CredentialsFile <file>] [-Share]
# Works only on what it creates: a small text file uploaded from $env:TEMP and
# a folder named cli-e2e-<8 hex>. Both are deleted at the end, also when a
# check fails. -Share also shares the file with the test account itself, which
# puts a message in its note-to-self DM; it never messages anyone else.
#
# A missing local file for --file-upload is a wrong command line: exit 2,
# before any request is sent.
param([string]$Exe = '', [string]$CredentialsFile = '', [switch]$Share)
. "$PSScriptRoot\_helpers.ps1"
$script:Exe = Get-ZeduExe $Exe
if (-not (Initialize-Session (Get-CredentialsFile $CredentialsFile))) {
    Skip-Test 'files' 'not signed in and no credentials file'
    Write-Summary 'files'
}

# The rows of a --files or --folders result with id $Id.
function Find-Row {
    param($Rows, [string]$Id)
    return @(@($Rows) | Where-Object { $_ -and $_.id -eq $Id })
}

# Looks through every page of --folders (up to 20) for folder $Id. Returns the
# row, or $null.
function Find-Folder {
    param([string]$Id)
    for ($page = 1; $page -le 20; $page++) {
        $r = Invoke-ZeduCli @('--folders', '--page', "$page")
        if ($r.Exit -ne 0) { return $null }
        $row = Find-Row $r.Json.folders $Id
        if ($row.Count -gt 0) { return $row[0] }
        if ($page -ge $r.Json.total_pages) { return $null }
    }
    return $null
}

$tag = [guid]::NewGuid().ToString('N').Substring(0, 8)
$fileName = "cli-e2e-$tag.txt"
$renamedFile = "cli-e2e-$tag-renamed.txt"
$folderName = "cli-e2e-$tag"
$renamedFolder = "cli-e2e-$tag-renamed"
$localPath = Join-Path $env:TEMP $fileName
$downloadPath = Join-Path $env:TEMP "cli-e2e-$tag-download.txt"
$content = "Zedu CLI files check $tag`nWritten $(Get-Date -Format o)`n"
[IO.File]::WriteAllText($localPath, $content)  # UTF-8, no BOM
$localBytes = [IO.File]::ReadAllBytes($localPath)
$unknownId = [guid]::NewGuid().ToString()

$fileId = $null
$folderId = $null
$fileGone = $false
$folderGone = $false

try {
    # -- Wrong command lines: exit 2, nothing sent.
    Assert-Exit 'file info without an id fails' (Invoke-ZeduCli @('--file-info')) 2
    Assert-Exit 'file rename without a name fails' (Invoke-ZeduCli @('--file-rename', $unknownId)) 2
    Assert-Exit 'file restore without an id fails' (Invoke-ZeduCli @('--file-restore')) 2
    Assert-Exit 'file move without a folder fails' (Invoke-ZeduCli @('--file-move', $unknownId)) 2
    Assert-Exit 'file download without a save path fails' (Invoke-ZeduCli @('--file-download', $unknownId)) 2
    Assert-Exit 'folder create without a name fails' (Invoke-ZeduCli @('--folder-create')) 2
    Assert-Exit 'files with an unknown --view fails' (Invoke-ZeduCli @('--files', '--view', 'nowhere')) 2
    Assert-Exit 'upload of a missing local file fails' (Invoke-ZeduCli @('--file-upload', (Join-Path $env:TEMP "cli-e2e-$tag-missing.txt"))) 2

    # -- Unknown ids: exit 1.
    Assert-Exit 'details of an unknown file fail' (Invoke-ZeduCli @('--file-details', $unknownId)) 1
    Assert-Exit 'info of an unknown file fails' (Invoke-ZeduCli @('--file-info', $unknownId)) 1
    Assert-Exit 'download of an unknown file fails' (Invoke-ZeduCli @('--file-download', $unknownId, $downloadPath)) 1

    # -- Lists that need nothing created.
    Assert-Exit 'files list' (Invoke-ZeduCli @('--files')) 0
    Assert-Exit 'files list filtered by type' (Invoke-ZeduCli @('--files', '--type', 'documents')) 0
    Assert-Exit 'folders list' (Invoke-ZeduCli @('--folders')) 0
    Assert-Exit 'pinned files' (Invoke-ZeduCli @('--files-pinned')) 0

    # -- Create a folder.
    $created = Invoke-ZeduCli @('--folder-create', $folderName)
    Assert-Exit "create folder $folderName" $created 0
    $folderId = $created.Json.id
    Assert-That 'the new folder has an id' ([bool]$folderId) $created.Raw
    if ($folderId) {
        $row = Find-Folder $folderId
        Assert-That 'the folder is in the folder list' ($null -ne $row -and $row.name -eq $folderName) "folder $folderId"
    }

    # -- Upload the file.
    $upload = Invoke-ZeduCli @('--file-upload', $localPath)
    Assert-Exit "upload $fileName" $upload 0
    $fileId = $upload.Json.file.id
    Assert-That 'the upload has an id' ([bool]$fileId) $upload.Raw
    if (-not $fileId) { throw 'upload failed; the remaining checks need the file' }
    Assert-That 'the upload keeps the name' ($upload.Json.file.name -eq $fileName) $upload.Raw
    Assert-That 'the upload reports the size' ($upload.Json.file.size -eq $localBytes.Length) "size $($upload.Json.file.size), local $($localBytes.Length)"

    $list = Invoke-ZeduCli @('--files')
    Assert-Exit 'files list after the upload' $list 0
    Assert-That 'the file is on page 1, newest first' ((Find-Row $list.Json.files $fileId).Count -eq 1) $list.Raw
    $search = Invoke-ZeduCli @('--files', '--search', $tag)
    Assert-Exit 'search for the file' $search 0
    Assert-That 'the search finds the file' ((Find-Row $search.Json.files $fileId).Count -eq 1) $search.Raw

    # -- Details, info, preview, download.
    $details = Invoke-ZeduCli @('--file-details', $fileId)
    Assert-Exit 'file details' $details 0
    Assert-That 'details name the file' ($details.Json.id -eq $fileId -and $details.Json.name -eq $fileName) $details.Raw
    Assert-That 'details carry a download link' ([bool]$details.Json.has_link) $details.Raw
    $info = Invoke-ZeduCli @('--file-info', $fileId)
    Assert-Exit 'file info' $info 0
    Assert-That 'info lists shared-in channels' ($null -ne $info.Json -and $info.Json.PSObject.Properties.Name -contains 'shared_in') $info.Raw

    $preview = Invoke-ZeduCli @('--file-preview', $fileId)
    Assert-Exit 'file preview' $preview 0
    Assert-That 'the preview is text' ($preview.Json.kind -eq 'text') $preview.Raw
    Assert-That 'the preview has every byte' ($preview.Json.bytes -eq $localBytes.Length) $preview.Raw
    Assert-That 'the preview text matches the file' ($preview.Json.text -ceq $content) $preview.Raw

    $download = Invoke-ZeduCli @('--file-download', $fileId, $downloadPath)
    Assert-Exit 'file download' $download 0
    $same = (Test-Path $downloadPath) -and
        ([Convert]::ToBase64String([IO.File]::ReadAllBytes($downloadPath)) -ceq [Convert]::ToBase64String($localBytes))
    Assert-That 'the download matches the upload byte for byte' $same $download.Raw

    # -- Rename.
    $rename = Invoke-ZeduCli @('--file-rename', $fileId, $renamedFile)
    Assert-Exit "rename the file to $renamedFile" $rename 0
    $details = Invoke-ZeduCli @('--file-details', $fileId)
    Assert-That 'details show the new name' ($details.Json.name -eq $renamedFile) $details.Raw
    $search = Invoke-ZeduCli @('--files', '--search', $tag)
    $row = Find-Row $search.Json.files $fileId
    Assert-That 'the list shows the new name' ($row.Count -eq 1 -and $row[0].name -eq $renamedFile) $search.Raw

    # -- Move into the folder.
    if ($folderId) {
        $move = Invoke-ZeduCli @('--file-move', $fileId, $folderId)
        Assert-Exit 'move the file into the folder' $move 0
        $inFolder = Invoke-ZeduCli @('--files', '--folder', $folderId)
        Assert-Exit 'files in the folder' $inFolder 0
        Assert-That 'the folder lists the file' ((Find-Row $inFolder.Json.files $fileId).Count -eq 1) $inFolder.Raw
        $details = Invoke-ZeduCli @('--file-details', $fileId)
        Assert-That 'details name the folder' ($details.Json.folder_id -eq $folderId) $details.Raw
    } else {
        Skip-Test 'move the file into the folder' 'the folder was not created'
    }

    # -- Pin and unpin.
    $pin = Invoke-ZeduCli @('--file-pin', $fileId)
    Assert-Exit 'pin the file' $pin 0
    Assert-That 'pinning changed it' ($pin.Json.changed -eq $true) $pin.Raw
    $pinned = Invoke-ZeduCli @('--files-pinned')
    Assert-That 'the file is pinned' (@($pinned.Json.file_ids) -contains $fileId) $pinned.Raw
    $again = Invoke-ZeduCli @('--file-pin', $fileId)
    Assert-Exit 'pin it again' $again 0
    Assert-That 'pinning again changes nothing' ($again.Json.changed -eq $false) $again.Raw
    $unpin = Invoke-ZeduCli @('--file-unpin', $fileId)
    Assert-Exit 'unpin the file' $unpin 0
    $pinned = Invoke-ZeduCli @('--files-pinned')
    Assert-That 'the file is no longer pinned' (-not (@($pinned.Json.file_ids) -contains $fileId)) $pinned.Raw

    # -- Share with yourself only.
    if ($Share) {
        $shared = Invoke-ZeduCli @('--file-share', $fileId)
        Assert-Exit 'share the file with yourself' $shared 0
    } else {
        Skip-Test 'share the file' 'pass -Share to share it with the test account itself'
    }

    # -- Rename the folder.
    if ($folderId) {
        $renameFolder = Invoke-ZeduCli @('--folder-rename', $folderId, $renamedFolder)
        Assert-Exit "rename the folder to $renamedFolder" $renameFolder 0
        $row = Find-Folder $folderId
        Assert-That 'the folder list shows the new name' ($null -ne $row -and $row.name -eq $renamedFolder) "folder $folderId"
    }

    # -- Delete the file: to Deleted files, then for good.
    $trash = Invoke-ZeduCli @('--file-delete', $fileId)
    Assert-Exit 'delete the file to Deleted files' $trash 0
    $search = Invoke-ZeduCli @('--files', '--search', $tag)
    Assert-That 'the file left the files list' ((Find-Row $search.Json.files $fileId).Count -eq 0) $search.Raw
    if ($folderId) {
        $inFolder = Invoke-ZeduCli @('--files', '--folder', $folderId)
        Assert-That 'the file left the folder' ((Find-Row $inFolder.Json.files $fileId).Count -eq 0) $inFolder.Raw
    }
    $deleted = Invoke-ZeduCli @('--files', '--view', 'trash', '--search', $tag)
    Assert-Exit 'Deleted files list' $deleted 0
    $inTrash = (Find-Row $deleted.Json.files $fileId).Count -eq 1
    if (-not $inTrash) {
        # In case the trash ignores the search: newest first, so page 1.
        $deleted = Invoke-ZeduCli @('--files', '--view', 'trash')
        $inTrash = (Find-Row $deleted.Json.files $fileId).Count -eq 1
    }
    Assert-That 'the file is in Deleted files' $inTrash $deleted.Raw

    # -- Restore it from Deleted files, then delete it again.
    $restore = Invoke-ZeduCli @('--file-restore', $fileId)
    Assert-Exit 'restore the file from Deleted files' $restore 0
    $search = Invoke-ZeduCli @('--files', '--search', $tag)
    Assert-That 'the restored file is back in the files list' ((Find-Row $search.Json.files $fileId).Count -eq 1) $search.Raw
    $deleted = Invoke-ZeduCli @('--files', '--view', 'trash')
    Assert-That 'the restored file left Deleted files' ((Find-Row $deleted.Json.files $fileId).Count -eq 0) $deleted.Raw
    $trash = Invoke-ZeduCli @('--file-delete', $fileId)
    Assert-Exit 'delete the restored file to Deleted files' $trash 0

    $gone = Invoke-ZeduCli @('--file-delete', $fileId, '--permanent')
    Assert-Exit 'delete the file for good' $gone 0
    Assert-That 'the delete was permanent' ($gone.Json.permanent -eq $true) $gone.Raw
    if ($gone.Exit -eq 0) { $fileGone = $true }
    $deleted = Invoke-ZeduCli @('--files', '--view', 'trash', '--search', $tag)
    $stillThere = (Find-Row $deleted.Json.files $fileId).Count -gt 0
    $deleted = Invoke-ZeduCli @('--files', '--view', 'trash')
    $stillThere = $stillThere -or (Find-Row $deleted.Json.files $fileId).Count -gt 0
    Assert-That 'the file left Deleted files' (-not $stillThere) $deleted.Raw

    # -- Delete the folder.
    if ($folderId) {
        $dropFolder = Invoke-ZeduCli @('--folder-delete', $folderId)
        Assert-Exit 'delete the folder' $dropFolder 0
        if ($dropFolder.Exit -eq 0) { $folderGone = $true }
        Assert-That 'the folder left the folder list' ($null -eq (Find-Folder $folderId)) "folder $folderId"
    }
} catch {
    $script:Failed++
    Write-Result FAIL 'files suite stopped' $_.Exception.Message
} finally {
    # Remove whatever is left of what this run created.
    if ($fileId -and -not $fileGone) {
        Invoke-ZeduCli @('--file-unpin', $fileId) | Out-Null
        Invoke-ZeduCli @('--file-delete', $fileId) | Out-Null
        $last = Invoke-ZeduCli @('--file-delete', $fileId, '--permanent')
        if ($last.Exit -ne 0) { Write-Host "Cleanup: could not delete file $fileId for good: $($last.Raw)" -ForegroundColor Yellow }
    }
    if ($folderId -and -not $folderGone) {
        $last = Invoke-ZeduCli @('--folder-delete', $folderId)
        if ($last.Exit -ne 0) { Write-Host "Cleanup: could not delete folder $folderId`: $($last.Raw)" -ForegroundColor Yellow }
    }
    Remove-Item $localPath, $downloadPath -ErrorAction SilentlyContinue
}

Write-Summary 'files'
