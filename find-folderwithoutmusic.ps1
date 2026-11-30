# Deletes bottom-level folders (folders with no subfolders) that contain no audio files.
#
# Usage:
#   .\find-folderwithoutmusic.ps1 -WhatIf          # list the folders that would be deleted
#   .\find-folderwithoutmusic.ps1 -Path "D:\data\media\music"

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    # Define the root directory to scan
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Container })]
    [string] $Path = "D:\data\media\music",

    # Define audio file extensions
    [string[]] $AudioExtension = @(".mp3", ".wav", ".flac", ".aac", ".ogg", ".oga", ".opus", ".m4a", ".m4b",
        ".alac", ".aif", ".aiff", ".wma", ".ape", ".wv", ".mpc", ".dsf", ".dff", ".mka")
)

# Get all bottom-level subfolders (folders with no subdirectories).
# -LiteralPath throughout: with -Path, a folder named "Album [1]" is a wildcard pattern, so it
# looked like it had no audio, and Remove-Item could match and delete "Album 1" instead.
$bottomFolders = Get-ChildItem -LiteralPath $Path -Directory -Recurse -Force | Where-Object {
    @(Get-ChildItem -LiteralPath $_.FullName -Directory -Force -ErrorAction SilentlyContinue).Count -eq 0
}

foreach ($folder in $bottomFolders) {
    $readErrors = $null
    $audioFiles = @(Get-ChildItem -LiteralPath $folder.FullName -File -Force -ErrorAction SilentlyContinue -ErrorVariable readErrors | Where-Object {
        $AudioExtension -contains $_.Extension.ToLower()
    })

    # A folder that can't be read is not known to be free of audio: leave it alone
    if ($readErrors) {
        Write-Warning "Skipping '$($folder.FullName)': $($readErrors[0].Exception.Message)"
        continue
    }

    if ($audioFiles.Count -eq 0) {
        if ($PSCmdlet.ShouldProcess($folder.FullName, "Delete folder with no audio files")) {
            Write-Output "Deleting folder '$($folder.FullName)' because it contains no audio files."
            Remove-Item -LiteralPath $folder.FullName -Recurse -Force -Confirm:$false
        }
    }
}
