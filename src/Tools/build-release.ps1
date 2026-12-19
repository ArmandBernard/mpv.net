<#

Builds a Release build of mpv.net and adds the files needed to run it:
    libmpv-2.dll    latest from https://github.com/shinchiro/mpv-winbuild-cmake/releases
    MediaInfo.dll   pinned version, x64 only (no ARM64 build is published at this location)
    mpvnet.com      console launcher

The result is written to:
    MpvNet.Windows\bin\Release\<runtime>\publish\

Requires 7zip being installed at 'C:\Program Files\7-Zip\7z.exe'.

Usage:
    .\build-release.ps1 [-Runtime win-x64|win-arm64] [-SkipDownload]

    -SkipDownload  Reuse the files cached from a previous run (in %TEMP%\mpvnet-build-cache).

Note: localization (.mo files) is not included, see lang\create-mo-files.ps1.

#>

param(
    [ValidateSet('win-x64', 'win-arm64')]
    [string]$Runtime = 'win-x64',
    [switch]$SkipDownload
)

$ErrorActionPreference = 'Stop'

$7ZipPath = 'C:\Program Files\7-Zip\7z.exe'
$MediaInfoUrl = 'https://mediaarea.net/download/binary/libmediainfo0/24.03/MediaInfo_DLL_24.03_Windows_x64_WithoutInstaller.7z'
$MpvNetComUrl = 'https://github.com/mpvnet-player/file-host/releases/download/tag/mpvnet.com.txt'
$MpvApiUrl = 'https://api.github.com/repos/shinchiro/mpv-winbuild-cmake/releases/latest'

$SourceDir = Split-Path $PSScriptRoot -Parent
$ProjectFile = Join-Path $SourceDir 'MpvNet.Windows\MpvNet.Windows.csproj'
$PublishDir = Join-Path $SourceDir "MpvNet.Windows\bin\Release\$Runtime\publish"
$CacheDir = Join-Path $env:TEMP 'mpvnet-build-cache'

if (-not (Test-Path $7ZipPath)) { throw "7-Zip not found: $7ZipPath" }
New-Item -ItemType Directory -Force $CacheDir | Out-Null

function Invoke-Download($url, $path) {
    Invoke-WebRequest -Uri $url -UserAgent 'mpvnet-build' -OutFile $path
}

function Expand-Archive7z($archive, $outputDir) {
    if (Test-Path $outputDir) { Remove-Item $outputDir -Recurse -Force }
    & $7ZipPath x -y $archive "-o$outputDir" | Out-Null
    if ($LastExitCode) { throw "7z failed with exit code $LastExitCode" }
}

# Build
dotnet publish $ProjectFile --self-contained false --configuration Release --runtime $Runtime
if ($LastExitCode) { throw "dotnet publish failed with exit code $LastExitCode" }
if (-not (Test-Path (Join-Path $PublishDir 'mpvnet.exe'))) { throw "mpvnet.exe not found in $PublishDir" }

# libmpv (latest)
$mpvArch = if ($Runtime -eq 'win-arm64') { 'aarch64' } else { 'x86_64' }
$libmpvDll = Join-Path $CacheDir "libmpv-$mpvArch\libmpv-2.dll"

if (-not $SkipDownload -or -not (Test-Path $libmpvDll)) {
    $release = Invoke-RestMethod $MpvApiUrl -UserAgent 'mpvnet-build'
    $asset = $release.assets | Where-Object { $_.name -match "^mpv-dev-$mpvArch-[0-9]{8}-git-[0-9a-f]+\.7z$" } | Select-Object -First 1
    if (-not $asset) { throw "No mpv-dev-$mpvArch asset found in release $($release.tag_name)" }
    $archive = Join-Path $CacheDir $asset.name
    Invoke-Download $asset.browser_download_url $archive
    Expand-Archive7z $archive (Join-Path $CacheDir "libmpv-$mpvArch")
    Remove-Item $archive
    "libmpv: $($asset.name)"
}

# MediaInfo (x64 only)
if ($Runtime -eq 'win-x64') {
    $mediaInfoDll = Join-Path $CacheDir 'MediaInfo\MediaInfo.dll'
    if (-not $SkipDownload -or -not (Test-Path $mediaInfoDll)) {
        $archive = Join-Path $CacheDir 'MediaInfo.7z'
        Invoke-Download $MediaInfoUrl $archive
        Expand-Archive7z $archive (Join-Path $CacheDir 'MediaInfo')
        Remove-Item $archive
    }
    Copy-Item $mediaInfoDll $PublishDir -Force
} else {
    Write-Warning 'No ARM64 MediaInfo.dll is downloaded; supply one manually, otherwise "mpvnet --version" fails.'
}

# mpvnet.com
$comFile = Join-Path $CacheDir 'mpvnet.com'
if (-not $SkipDownload -or -not (Test-Path $comFile)) {
    Invoke-Download $MpvNetComUrl $comFile
}

Copy-Item $libmpvDll $PublishDir -Force
Copy-Item $comFile $PublishDir -Force

''
"Release build ($Runtime) ready: $PublishDir"
Get-Item (Join-Path $PublishDir 'mpvnet.exe'), (Join-Path $PublishDir 'libmpv-2.dll')
