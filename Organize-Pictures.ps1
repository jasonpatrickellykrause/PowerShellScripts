<#
    .SYNOPSIS
       Organize pictures in your OneDrive camera roll folder

    .DESCRIPTION
       Moves picture and video files into Year\Month subfolders (for example 2016\09).
       The date comes from the EXIF "Date taken" value when the file has one
       (JPEG, TIFF and PNG), and from the file's last write time otherwise.
       Defaults to your OneDrive camera roll.

       Supports -WhatIf to preview the changes without moving anything.

    .PARAMETER Path
       Folder to organize. Defaults to <user profile>\OneDrive\Pictures\Camera Roll.

    .PARAMETER Extension
       File extensions to organize. Other files are left where they are.

    .PARAMETER SkipExisting
       Skip a file when a file with the same name already exists at the destination.
       By default the file is moved and renamed with a GUID suffix instead.

    .PARAMETER KeepEmptyFolders
       Do not remove folders that are empty after the files are moved.

    .PARAMETER UseFileDate
       Always use the file's last write time, ignoring the EXIF "Date taken" value.

    .PARAMETER Force
       Do not ask for confirmation before starting. -Confirm:$false does the same.

    .NOTES
        File Name : Organize-Pictures.PS1
        Authors   : Jose Barreto
        Version   : 2.0

    .LINK
        To provide feedback visit https://blogs.technet.microsoft.com/josebda/

    .EXAMPLE
       .\Organize-Pictures.ps1

       Organizes the OneDrive camera roll for the current user.
       Uses folder C:\Users\<user>\OneDrive\Pictures\Camera Roll

    .EXAMPLE
       .\Organize-Pictures.ps1 -Path "C:\Pictures\Camera Roll" -WhatIf

       Shows what would be moved and removed, without changing anything.

    .EXAMPLE
       .\Organize-Pictures.ps1 -Path "D:\Camera Roll" -Force -KeepEmptyFolders

       Organizes the specified folder without prompting and keeps empty folders.
#>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
param(
    [Parameter(Position = 0)]
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Container })]
    [string] $Path = (Join-Path $env:USERPROFILE "OneDrive\Pictures\Camera Roll"),

    [ValidateNotNullOrEmpty()]
    [string[]] $Extension = @(".jpg", ".jpeg", ".png", ".gif", ".bmp", ".tif", ".tiff",
        ".heic", ".heif", ".webp", ".dng", ".raw", ".cr2", ".nef", ".arw",
        ".mp4", ".mov", ".m4v", ".avi", ".3gp", ".mts", ".wmv"),

    [switch] $SkipExisting,

    [switch] $KeepEmptyFolders,

    [switch] $UseFileDate,

    [switch] $Force
)

# Set strict mode to check typos on variable and property names

Set-StrictMode -Version Latest

# Reads the EXIF "Date taken" (DateTimeOriginal) value. Returns $null when there is none.

$ExifExtensions = @(".jpg", ".jpeg", ".tif", ".tiff", ".png")
$ExifAvailable = $true
try { Add-Type -AssemblyName System.Drawing -ErrorAction Stop } catch { $ExifAvailable = $false }

function Get-DateTaken {
    param ([System.IO.FileInfo] $File)

    if (-not $ExifAvailable -or $ExifExtensions -notcontains $File.Extension) { return $null }

    $stream = $null
    $image = $null
    try {
        $stream = [System.IO.File]::OpenRead($File.FullName)
        # Do not validate or decode the image data; only the metadata is needed
        $image = [System.Drawing.Image]::FromStream($stream, $false, $false)
        if ($image.PropertyIdList -contains 0x9003) {
            $raw = [System.Text.Encoding]::ASCII.GetString($image.GetPropertyItem(0x9003).Value).Trim([char]0, " ")
            $date = [datetime]::MinValue
            if ([datetime]::TryParseExact($raw, "yyyy:MM:dd HH:mm:ss",
                    [System.Globalization.CultureInfo]::InvariantCulture,
                    [System.Globalization.DateTimeStyles]::None, [ref] $date)) {
                return $date
            }
        }
    }
    catch {
        Write-Verbose "Could not read EXIF data from <$($File.FullName)>: $_"
    }
    finally {
        if ($image) { $image.Dispose() }
        if ($stream) { $stream.Dispose() }
    }
    return $null
}

# Resolve to a full path so the comparisons and .NET calls below see the same path

$Path = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath

# Normalize extensions to start with a dot

$Extension = @($Extension | ForEach-Object { if ($_.StartsWith(".")) { $_ } else { "." + $_ } })

# Asks for confirmation, unless -Force, -WhatIf or -Confirm was given

$SkipPrompt = $Force -or $WhatIfPreference -or $PSBoundParameters.ContainsKey("Confirm")

if (-not $SkipPrompt) {

    Write-Host "This script will organize files at <$Path> and all subfolders."
    if ($UseFileDate) {
        Write-Host "Files will be moved to a folder named after the year and month the file was last written."
    }
    else {
        Write-Host "Files will be moved to a folder named after the year and month the photo was taken,"
        Write-Host "or the file was last written when the photo has no date taken."
    }
    Write-Host "Only these file types are moved: $($Extension -join ', ')"
    Write-Host "This operation cannot be easily undone. Use -WhatIf to preview it."
    Write-Host ""
    if ($SkipExisting) { $action = "skipped" } else { $action = "renamed" }
    Write-Host "Files whose name already exists at the destination will be $action."
    if (-not $KeepEmptyFolders) { Write-Host "Empty folders after the operation will be removed automatically." }
    Write-Host ""
    Write-Host -ForegroundColor Yellow -NoNewline "Are you sure you want to proceed (Y/N)? "

    $Answer = Read-Host
    if ($Answer.Trim().ToUpper() -ne "Y") {
        Write-Host "Cancelled. No files were changed."
        return
    }
}

# Moves pictures to the new location

$FilesMoved = 0
$FilesSkipped = 0
$FilesFailed = 0
$FilesUsingFileDate = 0
$FoldersRemoved = 0

# Collect the list first, so the folders created below are not enumerated while files are moved

$Files = @(Get-ChildItem -LiteralPath $Path -Recurse -File | Where-Object { $Extension -contains $_.Extension })

foreach ($File in $Files) {

    # Work out the destination folder and name

    $Date = $null
    if (-not $UseFileDate) { $Date = Get-DateTaken -File $File }
    $UsedFileDate = $null -eq $Date
    if ($UsedFileDate) { $Date = $File.LastWriteTime }

    $Culture = [System.Globalization.CultureInfo]::InvariantCulture
    $NewFolder = Join-Path (Join-Path $Path $Date.ToString("yyyy", $Culture)) $Date.ToString("MM", $Culture)
    $NewName = Join-Path $NewFolder $File.Name

    # Already in the right place

    if ($NewName -eq $File.FullName) { continue }

    # File already exists at the destination

    if (Test-Path -LiteralPath $NewName) {

        if ($SkipExisting) {
            Write-Host "File <$NewName> already exists at destination. Skipping."
            $FilesSkipped++
            continue
        }

        Write-Host "File <$NewName> already exists at destination. Renaming to avoid conflict."
        $NewName = Join-Path $NewFolder ("{0}-{1}{2}" -f $File.BaseName, (New-Guid).Guid, $File.Extension)
    }

    # Move the file

    if ($PSCmdlet.ShouldProcess($File.FullName, "Move to $NewName")) {
        try {
            [void] [System.IO.Directory]::CreateDirectory($NewFolder)
            $File.MoveTo($NewName)
            Write-Host "Moved <$($File.Name)> to <$NewName>"
            $FilesMoved++
            if ($UsedFileDate) { $FilesUsingFileDate++ }
        }
        catch {
            Write-Warning "Could not move <$($File.FullName)>: $($_.Exception.Message)"
            $FilesFailed++
        }
    }
}

# Removes empty folders, deepest first so a parent left empty is removed too.
# Hidden files such as desktop.ini and Thumbs.db count as content, so those folders are kept.

if (-not $KeepEmptyFolders) {

    Get-ChildItem -LiteralPath $Path -Recurse -Directory | Sort-Object FullName -Descending | ForEach-Object {

        $DirName = $_.FullName
        if ($null -eq (Get-ChildItem -LiteralPath $DirName -Force | Select-Object -First 1)) {

            if ($PSCmdlet.ShouldProcess($DirName, "Remove empty folder")) {
                try {
                    $_.Delete()
                    Write-Host "Directory <$DirName> is empty - removed"
                    $FoldersRemoved++
                }
                catch {
                    Write-Warning "Could not remove <$DirName>: $($_.Exception.Message)"
                }
            }
        }
    }
}

# Final summary

Write-Host ""
Write-Host "$FilesMoved files moved."
if (-not $UseFileDate) { Write-Host "$FilesUsingFileDate of the moved files had no date taken and were sorted by last write time." }
if ($SkipExisting) { Write-Host "$FilesSkipped files skipped." }
if ($FilesFailed -gt 0) { Write-Host -ForegroundColor Red "$FilesFailed files could not be moved." }
if (-not $KeepEmptyFolders) { Write-Host "$FoldersRemoved empty folders removed." }
