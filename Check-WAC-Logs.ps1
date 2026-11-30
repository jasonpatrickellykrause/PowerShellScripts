# Helper: list most recent WAC uninstall logs
$logs = @(Get-ChildItem -Path $env:TEMP -Filter 'WAC-uninstall-*.log' -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 5)

if ($logs.Count -eq 0) {
    Write-Host "No WAC uninstall logs found in $env:TEMP"
}

$logs | ForEach-Object {
    Write-Host $_.FullName
    Write-Host $_.LastWriteTime
    Write-Host ('-' * 40)
}
