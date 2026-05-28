#requires -version 5.1
param(
    [Parameter(Mandatory = $true)]
    [string]$VsdxPath
)

$ErrorActionPreference = "Stop"

$full = [System.IO.Path]::GetFullPath($VsdxPath)
if (-not (Test-Path $full)) {
    Write-Error "VSDX not found: $full"
    exit 1
}

$entries = tar -tf $full
$media = $entries | Select-String -Pattern '(^|/)visio/media/|\.(png|jpg|jpeg|gif|bmp|tif|tiff)$'

if ($media) {
    Write-Host "Embedded page media found:" -ForegroundColor Red
    $media | ForEach-Object { Write-Host $_.Line }
    exit 2
}

Write-Host "Pure-vector check passed: no visio/media image entries found." -ForegroundColor Green
Write-Host "Note: Office may include docProps/thumbnail.emf; that is a package thumbnail, not page content." -ForegroundColor DarkGray


