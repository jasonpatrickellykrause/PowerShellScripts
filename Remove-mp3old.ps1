# For each folder that has .mp3old files: delete them if the folder also has .flac files
# (the FLAC replaced them), otherwise rename them back to .mp3.
#
# Usage:
#   .\Remove-mp3old.ps1 -WhatIf          # preview
#   .\Remove-mp3old.ps1 -Path "D:\Music"

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Container })]
    [string] $Path = "D:\Music"
)

# Get the Music folder and all Directory objects in it
$folders = @(Get-Item -LiteralPath $Path) + @(Get-ChildItem -LiteralPath $Path -Directory -Recurse)

foreach ($folder in $folders) {

    # Use FullName with -LiteralPath: in Windows PowerShell 5.1 a DirectoryInfo passed to -Path
    # becomes just the folder name (resolved against the current directory), and names with
    # [ ] are wildcards. No -Recurse: each folder is decided by its own files only.
    $mp3OldFiles = @(Get-ChildItem -LiteralPath $folder.FullName -File -Filter "*.mp3old")

    # If mp3old count is greater than zero, proceed to check for flac files
    if ($mp3OldFiles.Count -gt 0) {

        # Count flac files in folder
        $flacCount = @(Get-ChildItem -LiteralPath $folder.FullName -File -Filter "*.flac").Count

        # If flac count is greater than zero, remove mp3old files
        if ($flacCount -gt 0) {
            $mp3OldFiles | Remove-Item
        }
        # If no flac files found, rename mp3old back to mp3
        else {
            $mp3OldFiles | Rename-Item -NewName { [io.path]::ChangeExtension($_.Name, "mp3") }
        }
    }
}
