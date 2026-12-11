param(
    [switch]$Package
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$buildDir = Join-Path $root "build"

function Invoke-Checked {
    param(
        [Parameter(Mandatory = $true)][string]$Executable,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable failed with exit code $LASTEXITCODE"
    }
}

$configureArgs = @("-S", $root, "-B", $buildDir, "-DCMAKE_BUILD_TYPE=Release")
if ($env:QT_ROOT_DIR) {
    $configureArgs += "-DCMAKE_PREFIX_PATH=$env:QT_ROOT_DIR"
}
Invoke-Checked "cmake" $configureArgs
Invoke-Checked "cmake" @("--build", $buildDir, "--config", "Release", "--parallel")
Invoke-Checked "ctest" @("--test-dir", $buildDir, "-C", "Release", "--output-on-failure", "--no-tests=error")

if (-not $Package) {
    exit 0
}

if (-not (Get-Command makensis.exe -ErrorAction SilentlyContinue)) {
    throw "NSIS is required to create the Windows setup installer. Install NSIS and retry."
}

$toolsDir = Join-Path $buildDir "windows-tools"
$ffmpegExtractDir = Join-Path $toolsDir "ffmpeg"
$licenseDir = Join-Path $toolsDir "licenses"
New-Item -ItemType Directory -Force -Path $toolsDir, $licenseDir | Out-Null

$ytDlpPath = Join-Path $toolsDir "yt-dlp.exe"
$ytDlpLicense = Join-Path $licenseDir "yt-dlp-LICENSE"
$ytDlpChecksums = Join-Path $toolsDir "yt-dlp-SHA2-256SUMS"
$ytDlpUrl = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe"
$ytDlpChecksumsUrl = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/SHA2-256SUMS"
$ytDlpLicenseUrl = "https://raw.githubusercontent.com/yt-dlp/yt-dlp/master/LICENSE"
Invoke-WebRequest -Uri $ytDlpUrl -OutFile $ytDlpPath
Invoke-WebRequest -Uri $ytDlpChecksumsUrl -OutFile $ytDlpChecksums
Invoke-WebRequest -Uri $ytDlpLicenseUrl -OutFile $ytDlpLicense
$ytDlpChecksumLine = Get-Content $ytDlpChecksums |
    Where-Object { $_ -match "^[0-9a-fA-F]{64}\s+yt-dlp\.exe$" } |
    Select-Object -First 1
if (-not $ytDlpChecksumLine) {
    throw "The yt-dlp checksum manifest did not contain yt-dlp.exe."
}
$expectedYtDlpHash = ($ytDlpChecksumLine -split "\s+")[0]
$actualYtDlpHash = (Get-FileHash -Path $ytDlpPath -Algorithm SHA256).Hash
if ($actualYtDlpHash -ine $expectedYtDlpHash) {
    throw "The downloaded yt-dlp executable failed its SHA-256 check."
}

$ffmpegArchive = Join-Path $toolsDir "ffmpeg.zip"
$ffmpegChecksums = Join-Path $toolsDir "ffmpeg-checksums.sha256"
$ffmpegUrl = "https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases/latest/download/ffmpeg-master-latest-win64-gpl.zip"
$ffmpegChecksumsUrl = "https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases/latest/download/checksums.sha256"
Invoke-WebRequest -Uri $ffmpegUrl -OutFile $ffmpegArchive
Invoke-WebRequest -Uri $ffmpegChecksumsUrl -OutFile $ffmpegChecksums
$ffmpegChecksumLine = Get-Content $ffmpegChecksums |
    Where-Object { $_ -match "^[0-9a-fA-F]{64}\s+ffmpeg-master-latest-win64-gpl\.zip$" } |
    Select-Object -First 1
if (-not $ffmpegChecksumLine) {
    throw "The FFmpeg checksum manifest did not contain the Windows GPL archive."
}
$expectedFfmpegHash = ($ffmpegChecksumLine -split "\s+")[0]
$actualFfmpegHash = (Get-FileHash -Path $ffmpegArchive -Algorithm SHA256).Hash
if ($actualFfmpegHash -ine $expectedFfmpegHash) {
    throw "The downloaded FFmpeg archive failed its SHA-256 check."
}
if (Test-Path $ffmpegExtractDir) {
    Remove-Item -LiteralPath $ffmpegExtractDir -Recurse -Force
}
Expand-Archive -Path $ffmpegArchive -DestinationPath $ffmpegExtractDir -Force
$ffmpegExecutable = Get-ChildItem -Path $ffmpegExtractDir -Filter "ffmpeg.exe" -File -Recurse |
    Select-Object -First 1
if (-not $ffmpegExecutable) {
    throw "The FFmpeg archive did not contain ffmpeg.exe."
}

$ffmpegLicenses = Get-ChildItem -Path $ffmpegExtractDir -File -Recurse |
    Where-Object { $_.Name -match "^(LICENSE|COPYING|GPL|LGPL)" }
if (-not $ffmpegLicenses) {
    throw "The FFmpeg archive did not contain its license files."
}
$ffmpegLicenseDir = Join-Path $licenseDir "ffmpeg"
foreach ($license in $ffmpegLicenses) {
    $relativePath = $license.FullName.Substring($ffmpegExtractDir.Length).TrimStart("\", "/")
    $destination = Join-Path $ffmpegLicenseDir $relativePath
    New-Item -ItemType Directory -Force -Path (Split-Path $destination) | Out-Null
    Copy-Item -LiteralPath $license.FullName -Destination $destination -Force
}

$appExecutable = Join-Path $buildDir "Release/video-downloader.exe"
if (-not (Test-Path $appExecutable)) {
    $appExecutable = Join-Path $buildDir "video-downloader.exe"
}
if (-not (Test-Path $appExecutable)) {
    throw "Could not find the built video-downloader.exe."
}

$runtimeDir = Join-Path $buildDir "windows-runtime"
if (Test-Path $runtimeDir) {
    Remove-Item -LiteralPath $runtimeDir -Recurse -Force
}
$windeployqt = (Get-Command windeployqt.exe -ErrorAction Stop).Source
Invoke-Checked $windeployqt @("--compiler-runtime", "--qmldir", (Join-Path $root "src"), "--dir", $runtimeDir, $appExecutable)

$packageArgs = @("-S", $root, "-B", $buildDir, "-DCMAKE_BUILD_TYPE=Release")
if ($env:QT_ROOT_DIR) {
    $packageArgs += "-DCMAKE_PREFIX_PATH=$env:QT_ROOT_DIR"
}
$packageArgs += "-DVIDEO_DOWNLOADER_WINDOWS_RUNTIME_DIR=$runtimeDir"
$packageArgs += "-DVIDEO_DOWNLOADER_YTDLP_EXECUTABLE=$ytDlpPath"
$packageArgs += "-DVIDEO_DOWNLOADER_FFMPEG_EXECUTABLE=$($ffmpegExecutable.FullName)"
$packageArgs += "-DVIDEO_DOWNLOADER_THIRD_PARTY_LICENSE_DIR=$licenseDir"
Invoke-Checked "cmake" $packageArgs

$packagesDir = Join-Path $buildDir "packages"
New-Item -ItemType Directory -Force -Path $packagesDir | Out-Null
Invoke-Checked "cpack" @("--config", (Join-Path $buildDir "CPackConfig.cmake"), "-C", "Release", "-G", "NSIS", "-B", $packagesDir)
Write-Host "Windows installer created in $packagesDir"
