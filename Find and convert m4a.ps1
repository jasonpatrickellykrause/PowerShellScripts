<#
.SYNOPSIS
Search for .m4a files and report whether the primary audio stream is AAC, ALAC, or Other.

.REQUIREMENTS
ffprobe (from ffmpeg) must be available in PATH.
#>

[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Path = '.',

    [switch]$Recurse,

    [switch]$CsvOutput,

    [string]$OutFile
    ,
    [switch]$Convert,
    [switch]$KeepOriginal,
    [string]$OutputDir,
    [ValidateSet('aac', 'alac', 'same')]
    [string]$Target = 'same',
    [switch]$Force,
    [switch]$DryRun
)



# --- Tag copying --------------------------------------------------------------------------
# ffmpeg can't carry M4A tags across fully: by default it drops iTunes freeform tags (all the
# MusicBrainz/AcoustID/label/ISRC tags), and with -movflags use_metadata_tags it rewrites every
# tag as a QuickTime "mdta" key, which Picard, foobar2000, iTunes and Plex don't read (not even
# title or artist), and drops the cover art. So after converting, the source's whole tag block
# (moov/udta: iTunes tags, freeform tags and cover art) is copied into the converted file.

$Latin1 = [System.Text.Encoding]::GetEncoding(28591)

# Lists the MP4 boxes between $Start and $End
function Read-BoxList([byte[]] $Data, [long] $Start, [long] $End) {
    $pos = $Start
    while ($pos + 8 -le $End) {
        $size = ([long]$Data[$pos] -shl 24) + ([long]$Data[$pos + 1] -shl 16) + ([long]$Data[$pos + 2] -shl 8) + [long]$Data[$pos + 3]
        $type = $Latin1.GetString($Data, [int]$pos + 4, 4)
        $header = 8
        if ($size -eq 1) {
            $size = 0
            for ($i = 0; $i -lt 8; $i++) { $size = ($size -shl 8) + $Data[$pos + 8 + $i] }
            $header = 16
        }
        elseif ($size -eq 0) { $size = $End - $pos }
        if ($size -lt $header -or $pos + $size -gt $End) { throw "Invalid MP4 box '$type' at offset $pos" }
        [pscustomobject]@{ Type = $type; Start = $pos; Size = $size; Header = $header }
        $pos += $size
    }
}

function Get-Bytes([byte[]] $Data, [long] $Start, [long] $Count) {
    $bytes = New-Object byte[] $Count
    [Array]::Copy($Data, $Start, $bytes, 0, $Count)
    , $bytes
}

# Builds a box from its type and a list of byte arrays for its contents
function New-Box([string] $Type, $Parts) {
    $size = 8
    foreach ($p in $Parts) { $size += $p.Length }
    $ms = New-Object System.IO.MemoryStream
    $sizeBytes = [BitConverter]::GetBytes([uint32]$size)
    [Array]::Reverse($sizeBytes)
    $ms.Write($sizeBytes, 0, 4)
    $ms.Write($Latin1.GetBytes($Type), 0, 4)
    foreach ($p in $Parts) { $ms.Write($p, 0, $p.Length) }
    , $ms.ToArray()
}

# Rebuilds udta > meta > ilst without the gapless-playback and volume-normalization tags,
# which describe the source encoding and would be wrong for the converted audio
function Get-FilteredUdta([byte[]] $Data, $Udta) {
    $parts = New-Object System.Collections.Generic.List[byte[]]
    foreach ($child in Read-BoxList $Data ($Udta.Start + $Udta.Header) ($Udta.Start + $Udta.Size)) {
        if ($child.Type -ne 'meta') { $parts.Add((Get-Bytes $Data $child.Start $child.Size)); continue }
        $metaBody = $child.Start + $child.Header
        $metaParts = New-Object System.Collections.Generic.List[byte[]]
        $metaParts.Add((Get-Bytes $Data $metaBody 4))   # meta is a full box: version and flags
        foreach ($m in Read-BoxList $Data ($metaBody + 4) ($child.Start + $child.Size)) {
            if ($m.Type -ne 'ilst') { $metaParts.Add((Get-Bytes $Data $m.Start $m.Size)); continue }
            $items = New-Object System.Collections.Generic.List[byte[]]
            foreach ($item in Read-BoxList $Data ($m.Start + $m.Header) ($m.Start + $m.Size)) {
                $raw = Get-Bytes $Data $item.Start $item.Size
                if ($item.Type -eq '----' -and $Latin1.GetString($raw) -match 'iTunSMPB|iTunNORM') { continue }
                $items.Add($raw)
            }
            $metaParts.Add((New-Box 'ilst' $items))
        }
        $parts.Add((New-Box 'meta' $metaParts))
    }
    New-Box 'udta' $parts
}

# Replaces the tags of $Destination with those of $Source. Returns $false if the source has none.
function Copy-Mp4Tags([string] $Source, [string] $Destination) {
    $srcData = [System.IO.File]::ReadAllBytes($Source)
    $srcMoov = Read-BoxList $srcData 0 $srcData.Length | Where-Object { $_.Type -eq 'moov' } | Select-Object -First 1
    if (-not $srcMoov) { throw "No moov box in the source file" }
    $srcUdta = Read-BoxList $srcData ($srcMoov.Start + $srcMoov.Header) ($srcMoov.Start + $srcMoov.Size) |
        Where-Object { $_.Type -eq 'udta' } | Select-Object -First 1
    if (-not $srcUdta) { return $false }
    $newUdta = Get-FilteredUdta $srcData $srcUdta

    $dstData = [System.IO.File]::ReadAllBytes($Destination)
    $dstMoov = Read-BoxList $dstData 0 $dstData.Length | Where-Object { $_.Type -eq 'moov' } | Select-Object -First 1
    # Only safe when moov is the last box: resizing it then doesn't move the audio data that its
    # chunk offset tables point to. ffmpeg writes moov last unless -movflags faststart is used.
    if (-not $dstMoov -or $dstMoov.Start + $dstMoov.Size -ne $dstData.Length) { throw "moov is not the last box in the converted file" }

    $children = New-Object System.Collections.Generic.List[byte[]]
    foreach ($c in Read-BoxList $dstData ($dstMoov.Start + $dstMoov.Header) ($dstMoov.Start + $dstMoov.Size)) {
        if ($c.Type -ne 'udta') { $children.Add((Get-Bytes $dstData $c.Start $c.Size)) }
    }
    $children.Add($newUdta)
    $newMoov = New-Box 'moov' $children

    $fs = [System.IO.File]::Open($Destination, 'Open', 'ReadWrite')
    try {
        $fs.SetLength($dstMoov.Start)
        $fs.Position = $dstMoov.Start
        $fs.Write($newMoov, 0, $newMoov.Length)
    }
    finally { $fs.Dispose() }
    return $true
}

# Ensure ffprobe is available
if (-not (Get-Command ffprobe -ErrorAction SilentlyContinue)) {
    Write-Error "ffprobe not found. Install ffmpeg and ensure ffprobe is in PATH."
    exit 2
}
if ($Convert -and -not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
    Write-Error "ffmpeg not found. Install ffmpeg and ensure it is in PATH."
    exit 2
}

# Resolve to a full path so output paths can be compared with source paths
$Path = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath

# Collect files
$searchParams = @{
    LiteralPath = $Path
    Filter = '*.m4a'
    File   = $true
}
if ($Recurse) { $searchParams.Recurse = $true }

$files = Get-ChildItem @searchParams

if (-not $files) {
    Write-Output "No .m4a files found in '$Path'."
    exit 0
}

$results = foreach ($f in $files) {
    # Get codec of the first audio stream
    $codec = (& ffprobe -v error -select_streams a:0 -show_entries stream=codec_name -of default=noprint_wrappers=1:nokey=1 -- "$($f.FullName)" ) 2>$null

    if ($null -eq $codec -or $codec -eq '') {
        $codec = 'Unknown'
        $type = 'No audio / Unknown'
    }
    else {
        $codec = $codec.Trim()
        if ($codec -match 'alac') { $type = 'ALAC' }
        elseif ($codec -match 'aac') { $type = 'AAC' }
        else { $type = 'Other' }
    }

    [PSCustomObject]@{
        File  = $f.FullName
        Codec = $codec
        Type  = $type
    }
}

# If conversion requested, perform re-encoding based on detected codec
if ($Convert) {
    if ($OutputDir) {
        if (-not (Test-Path -Path $OutputDir)) {
            New-Item -ItemType Directory -Path $OutputDir | Out-Null
        }
        $outRoot = (Get-Item -LiteralPath $OutputDir).FullName
    }
    else {
        $outRoot = $null
    }

    # Pick the AAC encoder once: prefer libfdk_aac if this ffmpeg build has it
    $ffmpegEnc = 'aac'
    $encList = (& ffmpeg -hide_banner -encoders 2>&1) -join "`n"
    if ($encList -match 'libfdk_aac') { $ffmpegEnc = 'libfdk_aac' }

    foreach ($row in $results) {
        $src = $row.File
        $detected = ($row.Codec -as [string])
        if ($detected) { $detected = $detected.ToLower() } else { $detected = 'unknown' }

        # Decide effective target (either explicit or same-as-detected)
        switch ($Target) {
            'aac' { $effective = 'aac' }
            'alac' { $effective = 'alac' }
            'same' {
                if ($detected -match 'alac') { $effective = 'alac' }
                elseif ($detected -match 'aac') { $effective = 'aac' }
                else { $effective = 'aac' }
            }
        }

        # Skip conversion if same as detected and not forced
        if (-not $Force -and ($detected -ne 'unknown') -and (($effective -eq 'aac' -and $detected -match 'aac') -or ($effective -eq 'alac' -and $detected -match 'alac'))) {
            Write-Verbose "Skipping $src because detected codec '$detected' matches target '$effective' (use -Force to override)"
            continue
        }

        $srcFile = Get-Item -LiteralPath $src
        $baseName = [System.IO.Path]::GetFileNameWithoutExtension($srcFile.Name)
        # Write next to the source, or under -OutputDir keeping the folder structure
        # below -Path, so files with the same name in different folders don't collide
        if ($outRoot) {
            $relativeDir = $srcFile.DirectoryName.Substring($Path.TrimEnd('\').Length).TrimStart('\')
            $outDir = Join-Path $outRoot $relativeDir
        }
        else {
            $outDir = $srcFile.DirectoryName
        }
        $outFile = Join-Path $outDir ($baseName + '.m4a')

        # Manage collisions / in-place overwrite
        $useTemp = $false
        if ($srcFile.FullName -eq $outFile) {
            if ($KeepOriginal) {
                $outFile = Join-Path $outDir ($baseName + '_converted.m4a')
            }
            else {
                # ffmpeg cannot write over its own input: convert to a temp file, then replace the original
                $useTemp = $true
                $outFile = Join-Path $outDir ([System.IO.Path]::GetRandomFileName() + '.m4a')
            }
        }

        # Build ffmpeg args
        if ($effective -eq 'aac') {
            $audioArgs = @('-c:a', $ffmpegEnc, '-b:a', '256k')
        }
        else {
            $audioArgs = @('-c:a', 'alac')
        }

        # Tags and cover art are copied from the source afterwards (see Copy-Mp4Tags)
        $ffmpegArgs = @('-hide_banner', '-loglevel', 'error', '-y', '-i', $src, '-vn') + $audioArgs + @($outFile)

        Write-Output "Converting:`n  Source: $src`n  Detected codec: $detected -> target: $effective`n  Output: $outFile"

        if ($DryRun) {
            $quotedArgs = $ffmpegArgs | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }
            Write-Output ("DRY RUN: ffmpeg " + ($quotedArgs -join ' '))
            continue
        }
        else {
            if (-not (Test-Path -LiteralPath $outDir)) {
                New-Item -ItemType Directory -Path $outDir -Force | Out-Null
            }
            try {
                & ffmpeg @ffmpegArgs
                $code = $LASTEXITCODE
            }
            catch {
                Write-Warning "ffmpeg invocation failed for $($src): $($_)"
                continue
            }

            if ($code -ne 0) {
                Write-Warning "ffmpeg failed for $src (exit $code). Skipping."
                if ($useTemp) { Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue }
                continue
            }

            try {
                [void](Copy-Mp4Tags -Source $src -Destination $outFile)
            }
            catch {
                # Don't replace the original with a file that lost its tags
                Write-Warning "Converted $src but could not copy its tags ($($_.Exception.Message)). Skipping."
                Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue
                continue
            }
        }

        if ($useTemp) {
            try {
                Move-Item -LiteralPath $outFile -Destination $src -Force
            }
            catch {
                Write-Warning "Failed to replace original file for $($src): $($_)"
            }
        }
    }
}

# Output
if ($CsvOutput) {
    if ($OutFile) {
        $results | Export-Csv -Path $OutFile -NoTypeInformation -Encoding UTF8
        Write-Output "CSV written to $OutFile"
    }
    else {
        $results | ConvertTo-Csv -NoTypeInformation | ForEach-Object { $_ }
    }
}
else {
    $results | Format-List
}