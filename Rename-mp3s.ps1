# Renames every .mp3old file in the music folder (and its subfolders) back to .mp3.
# Unlike Remove-mp3old.ps1, this does not check for FLAC files: every .mp3old is restored.
#
# Usage:
#   .\Rename-mp3s.ps1 -WhatIf            # preview
#   .\Rename-mp3s.ps1 -Path "D:\Music"

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Container })]
    [string] $Path = "D:\Music"
)

$renamed = 0
$skipped = 0

Get-ChildItem -LiteralPath $Path -Recurse -File -Filter "*.mp3old" | ForEach-Object {
    $newName = [io.path]::ChangeExtension($_.Name, "mp3")
    $target = Join-Path $_.DirectoryName $newName

    # Don't overwrite an .mp3 that already exists
    if (Test-Path -LiteralPath $target) {
        Write-Warning "Skipping '$($_.FullName)': '$newName' already exists."
        $skipped++
        return
    }

    if ($PSCmdlet.ShouldProcess($_.FullName, "Rename to $newName")) {
        Rename-Item -LiteralPath $_.FullName -NewName $newName
        $renamed++
    }
}

Write-Output "$renamed files renamed to .mp3, $skipped skipped."
