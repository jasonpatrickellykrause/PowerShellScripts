$musicFolder = "D:\Videos\Movies"

# Get all directories in Music folder
# Consider adding the -Filter option to perform the rename in small batches.
# -Filter a* would return all folders that start with the letter A.
$folders = Get-Childitem -LiteralPath $musicFolder -Directory

# Renames with -WhatIf (preview only): remove -WhatIf to actually rename.
# $folder.FullName with -LiteralPath: in Windows PowerShell 5.1 a DirectoryInfo passed to -Path
# becomes just the folder name, and names with [ ] are wildcards. -File so folders whose names
# contain "remux" aren't renamed too.
foreach ($folder in $folders) {
    Get-ChildItem -LiteralPath $folder.FullName -Recurse -File -Filter "*remux*" | Rename-Item -NewName { [io.path]::ChangeExtension($_.name, "remux") } -WhatIf
}
