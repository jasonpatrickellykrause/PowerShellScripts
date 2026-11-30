# This script deletes all empty folders in the specified directory and its subdirectories.
# A folder counts as empty when it (and its subfolders) contain no files other than
# Windows/macOS junk files such as desktop.ini and Thumbs.db.
#
# Usage:
#   .\Delete-EmptyFolders.ps1 -WhatIf                 # preview
#   .\Delete-EmptyFolders.ps1 -Path "D:\data\media\music"

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Container })]
    [string] $Path = "D:\data\media\music\",

    # Files that don't stop a folder from counting as empty
    [string[]] $IgnoreFile = @("desktop.ini", "Thumbs.db", ".DS_Store")
)

# Get all directories recursively, parents before children
$directories = Get-ChildItem -LiteralPath $Path -Directory -Recurse -Force | Sort-Object FullName

foreach ($directory in $directories) {

    # Already removed along with an empty parent
    if (-not (Test-Path -LiteralPath $directory.FullName)) { continue }

    # -LiteralPath: with -Path, a name like "Album [1]" is a wildcard, so the folder looked
    # empty and Remove-Item could match and delete a different folder such as "Album 1".
    # -Force so hidden files count. Any read error means the folder is not treated as empty.
    $readErrors = $null
    $files = @(Get-ChildItem -LiteralPath $directory.FullName -File -Recurse -Force -ErrorAction SilentlyContinue -ErrorVariable readErrors |
        Where-Object { $IgnoreFile -notcontains $_.Name })

    if ($readErrors) {
        Write-Warning "Skipping '$($directory.FullName)': $($readErrors[0].Exception.Message)"
        continue
    }

    # Check if the directory is empty
    if ($files.Count -eq 0) {
        if ($PSCmdlet.ShouldProcess($directory.FullName, "Delete empty folder")) {
            Remove-Item -LiteralPath $directory.FullName -Force -Recurse
            Write-Output "Deleted empty folder: $($directory.FullName)"
        }
    }
}
