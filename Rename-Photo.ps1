# see https://til.secretgeek.net/powershell/rename_photos.html
# usage example:
# dir *.jpg | % { Rename-Photo $_.FullName "iPhoneLB" "Martinique" }

function rename-photo(
	[string]$fileName,
	[String]$device,
	[String]$location,
	[int]$AddHours) {

	if ($fileName -eq "") {
		write-host "Please provide a filename!" -foregroundcolor "red"
		write-host 'Full example: dir *.jpg | % { Rename-Photo $_.FullName "iPhoneLB" "Martinique" }'
		return;
	}

	# -LiteralPath so names containing [ ] are not treated as wildcards
	if ((Test-Path -LiteralPath $fileName -PathType Leaf) -eq $false) {
		write-host "File not found $fileName!" -foregroundcolor "red"
		write-host 'Full example: dir *.jpg | % { Rename-Photo $_.FullName "iPhoneLB" "Martinique" }'
		return;
	}

	if ($device -eq "") {
		write-host "Please provide a device name, e.g. iPhoneLB!" -foregroundcolor "red"
		write-host 'Full example: dir *.jpg | % { Rename-Photo $_.FullName "iPhoneLB" "Martinique" }'
		return;
	}

	if ($location -eq "") {
		write-host "Please provide a location, e.g. Martinique!" -foregroundcolor "red"
		write-host 'Full example: dir *.jpg | % { Rename-Photo $_.FullName "iPhoneLB" "Martinique" }'
		return;
	}

	$file = Get-Item -LiteralPath $fileName
	$exactDate = $null

	# via http://stackoverflow.com/questions/6834259/how-can-i-get-programmatic-access-to-the-date-taken-field-of-an-image-or-video
	# GetPropertyItem throws when the photo has no "Date taken", and the image must be disposed
	# even then, or the file stays locked and the rename below fails.
	Add-Type -AssemblyName System.Drawing
	$stream = $null
	$pic = $null
	try {
		$stream = [System.IO.File]::OpenRead($file.FullName)
		$pic = [System.Drawing.Image]::FromStream($stream, $false, $false)
		if ($pic.PropertyIdList -contains 36867) {
			$string = [System.Text.Encoding]::ASCII.GetString($pic.GetPropertyItem(36867).Value).Trim([char]0, " ") # Date Taken
			$parsed = [datetime]::MinValue
			if ([datetime]::TryParseExact($string, "yyyy:MM:dd HH:mm:ss", [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsed)) {
				$exactDate = $parsed
			}
		}
	}
	catch {
		# Not an image System.Drawing can read; fall back to the file date below
	}
	finally {
		if ($pic) { $pic.Dispose() }
		if ($stream) { $stream.Dispose() }
	}

	if ($null -eq $exactDate) {
		# we could not extract an EXIF "Date Taken", so use the time the file was last written
		write-host "No date taken in $($file.Name); using its last write time." -foregroundcolor "yellow"
		$exactDate = $file.LastWriteTime
	}

	if ($AddHours -ne 0) {
		$exactDate = $exactDate.AddHours($AddHours)
	}

	$newName = ("{0:yyyy-MM-dd-HH-mm-ss}_{1}_{2}_{3}{4}" -f $exactDate, $device, $location, $file.Length, $file.Extension)

	write-host "Creating: $newName"
	Rename-Item -LiteralPath $file.FullName -NewName $newName
}
