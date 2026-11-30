#Requires -Version 4

function Get-Images {
    <# 
 .SYNOPSIS
  Script to get image file information like 'DateTaken'

 .DESCRIPTION
  Script to get image file information like 'DateTaken'
  Script returns a PS object containing image file(s) information

 .PARAMETER Source
  Path to one or more folders where image files are located

 .PARAMETER Extension
  One or more image file extensions, such as .jpg and .gif
  If no extensions are specified, the script looks for .jpg and .gif 
  image files by default.

 .EXAMPLE
  Get-Images -Source E:\Pictures\001 -Extension .jpg
  This example will return information on image files with .jpg extension in the given folder and its subfolders

 .EXAMPLE
  Get-Images e:\pictures\001,e:\pictures\005 -Verbose
  This example gets image information on images files in the 2 specified folders, showing verbose messages during processing

 .EXAMPLE
  $Images = Get-Images e:\pictures\001,e:\pictures\005 | 
    Select Name,@{N='Size(KB)';E={[Math]::Round($_.Size/1KB,0)}},DateTaken,CameraMaker,Width,Height | Sort DateTaken -Descending
  $Images | Format-Table -AutoSize # Display on console
  $Images | Out-GridView # Disply on PowerShell_ISE gridview
  $Images | Export-CSV .\myimages.csv -NoType # Save to CSV

 .EXAMPLE
    # Move image files from $SourceFolders to year based folders under $RootFolder based on DateTaken
    $SourceFolders = @('e:\pictures\001','e:\pictures\005')
    $RootFolder    = 'd:\sandbox\pics'
    Get-Images $SourceFolders | % {
        if (-not $_.DateTaken) { return } # skip images without a date taken
        $YearTaken = $_.DateTaken.Year
        if (-not (Test-Path -Path "$RootFolder\$YearTaken")) { 
            "Creating folder '$RootFolder\$YearTaken'"
            New-Item -Path "$RootFolder\$YearTaken" -ItemType Directory -Force -Confirm:$false
        }
        "Moving image '$($_.Name)' from '$(Split-Path -Path $_.FullName )' to '$RootFolder\$YearTaken'"
        Move-Item -Path $_.FullName -Destination "$RootFolder\$YearTaken" -Force -Confirm:$false
    }

 .OUTPUTS
  Script will return an array of PS Objects, each has the following properties:
    Name         
    FullName      
    Size         
    Type         
    Extension     
    DateModified 
    DateCreated   
    DateAccessed  
    DateTaken   
    CameraModel  
    CameraMaker  
    BitDepth      
    HorizontalRes 
    VerticalRes 
    Width       
    Height        

 .LINK
  http://superwidgets.wordpress.com/category/powershell/
  http://superwidgets.wordpress.com/2014/08/15/powershell-script-to-get-detailed-image-file-information-such-as-datetaken/
  
 .NOTES
  Script by Sam Boutros
  v1.0 - 1/11/2015

#>

    [CmdletBinding()] 
    Param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateScript({ (Test-Path -LiteralPath $_ -PathType Container) })]
        [String[]]$Source, 
        [Parameter(Mandatory = $false, Position = 1)]
        [String[]]$Extension = @('.jpg', '.gif')
    )

     
    # Normalize extensions to start with a dot
    $Extension = @($Extension | % { if ($_.StartsWith('.')) { $_ } else { ".$_" } })

    # Get folder list (full paths: Shell.Application can't open relative paths)
    $Folders = @()
    $Duration = Measure-Command {
        foreach ($Folder in $Source) {
            $Root = (Resolve-Path -LiteralPath $Folder).ProviderPath
            $Folders += $Root
            $Folders += @(Get-ChildItem -LiteralPath $Root -Recurse -Directory -Force | % { $_.FullName })
        }
    }
    Write-Verbose "Got '$($Folders.Count)' folder(s) in $($Duration.Minutes):$($Duration.Seconds) mm:ss"

    # Read properties by canonical name: the numeric getDetailsOf column indexes differ
    # between Windows versions (on Windows 11, 156 is "Document ID", not the extension).
    # Dates come back in UTC.
    function Get-LocalDate($Value) { if ($Value) { ([datetime]$Value).ToLocalTime() } }

    $objShell = New-Object -ComObject Shell.Application
    foreach ($FolderPath in $Folders) {

        $objFolder = $objShell.namespace($FolderPath)
        if (-not $objFolder) { Write-Warning "Could not open folder '$FolderPath'"; continue }

        foreach ($File in $objFolder.items()) {

            $FileExtension = $File.ExtendedProperty('System.FileExtension')
            if ($File.IsFolder -or $FileExtension -notin $Extension) { continue }

            Write-Verbose "Processing file '$($File.Path)'"
            [pscustomobject][ordered]@{
                Name          = $File.Name
                FullName      = $File.Path
                Size          = $File.Size
                Type          = $File.Type
                Extension     = $FileExtension
                DateModified  = Get-LocalDate $File.ExtendedProperty('System.DateModified')
                DateCreated   = Get-LocalDate $File.ExtendedProperty('System.DateCreated')
                DateAccessed  = Get-LocalDate $File.ExtendedProperty('System.DateAccessed')
                DateTaken     = Get-LocalDate $File.ExtendedProperty('System.Photo.DateTaken')
                CameraModel   = $File.ExtendedProperty('System.Photo.CameraModel')
                CameraMaker   = $File.ExtendedProperty('System.Photo.CameraManufacturer')
                BitDepth      = $File.ExtendedProperty('System.Image.BitDepth')
                HorizontalRes = $File.ExtendedProperty('System.Image.HorizontalResolution')
                VerticalRes   = $File.ExtendedProperty('System.Image.VerticalResolution')
                Width         = $File.ExtendedProperty('System.Image.HorizontalSize')
                Height        = $File.ExtendedProperty('System.Image.VerticalSize')
            }

        } # foreach $File

    } # foreach $Folder

} # function