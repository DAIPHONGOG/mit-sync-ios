<#
  Day file MitSync-iOS.ipa (tai tu GitHub Actions Cach 1) len trang chu https://khanhhuyen.store
  - Mac dinh tu dong tim file *.ipa moi nhat trong F:\MitSyncIOS hoac thu muc Downloads (hoac truyen -IpaPath "...")
  - Tu dong giai nen neu truyen file .zip artifact (MitSync-iOS-IPA.zip)
  - Dong bo ban luu tai F:\Web cho Mit\uploads\_app\MitSync-iOS.ipa + ios-meta.json
  - SCP atomic len Intel NUC (192.168.5.200) va xac minh live HTTP 200 tren https://khanhhuyen.store/download/mit-sync.ipa
#>
param(
  [string]$IpaPath = '',
  [switch]$Signed,
  [switch]$SkipUpload,
  [string]$NucTarget = 'mit@192.168.5.200',
  [string]$SiteUrl = 'https://khanhhuyen.store'
)

$ErrorActionPreference = 'Stop'
$ProjectDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$LocalWebAppDir = 'F:\Web cho Mít\uploads\_app'
$RemoteAppDir = '/srv/web-cho-mit/uploads/_app'

# Doc MARKETING_VERSION & CURRENT_PROJECT_VERSION tu project.yml
$projYml = Get-Content (Join-Path $ProjectDir 'project.yml') -Raw -Encoding UTF8
$verName = if ($projYml -match 'MARKETING_VERSION:\s*"([^"]+)"') { $Matches[1] } else { '1.1.0' }
$buildNum = if ($projYml -match 'CURRENT_PROJECT_VERSION:\s*"([^"]+)"') { $Matches[1] } else { '1' }

function Resolve-IpaFile([string]$InputPath) {
  if ($InputPath -and (Test-Path $InputPath)) {
    $item = Get-Item $InputPath
    if ($item.Extension -ieq '.zip') {
      $tmpDir = Join-Path $env:TEMP ("mitsync-ipa-unzip-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
      Expand-Archive -Path $item.FullName -DestinationPath $tmpDir -Force
      $found = Get-ChildItem -Path $tmpDir -Filter '*.ipa' -Recurse | Select-Object -First 1
      if (-not $found) { throw "Khong tim thay file .ipa ben trong file zip: $InputPath" }
      return $found.FullName
    }
    return $item.FullName
  }

  $searchDirs = @($ProjectDir, (Join-Path $env:USERPROFILE 'Downloads')) | Where-Object { Test-Path $_ }
  $ipaCandidates = foreach ($d in $searchDirs) {
    Get-ChildItem -Path $d -Filter '*MitSync*.ipa' -File -ErrorAction SilentlyContinue
  }
  $latestIpa = $ipaCandidates | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if ($latestIpa) { return $latestIpa.FullName }

  $zipCandidates = foreach ($d in $searchDirs) {
    Get-ChildItem -Path $d -Filter '*MitSync*iOS*.zip' -File -ErrorAction SilentlyContinue
  }
  $latestZip = $zipCandidates | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if ($latestZip) {
    Write-Host "  Phat hien goi artifact zip: $($latestZip.FullName)" -ForegroundColor Cyan
    return (Resolve-IpaFile $latestZip.FullName)
  }

  throw "Chua tim thay file .ipa! Hay tai artifact MitSync-iOS-IPA tu GitHub Actions vao Downloads hoac F:\MitSyncIOS, hoac truyen -IpaPath 'duong\dan\file.ipa'."
}

$resolvedIpa = Resolve-IpaFile $IpaPath
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "  [1/3] Chuan bi goi MitSync iOS v$verName (build $buildNum)" -ForegroundColor Cyan
Write-Host "        Nguon: $resolvedIpa" -ForegroundColor Cyan
Write-Host "========================================================" -ForegroundColor Cyan

$localCopy = Join-Path $ProjectDir 'MitSync-iOS.ipa'
if ($resolvedIpa -ne $localCopy) {
  Copy-Item -Force $resolvedIpa $localCopy
}

$sizeBytes = (Get-Item $localCopy).Length
$sizeMB = [math]::Round($sizeBytes / 1MB, 2)
$sha256 = (Get-FileHash $localCopy -Algorithm SHA256).Hash
Write-Host "  [OK] MitSync-iOS.ipa: $sizeMB MB ($sizeBytes bytes)" -ForegroundColor Green

New-Item -ItemType Directory -Force -Path $LocalWebAppDir | Out-Null
Copy-Item -Force $localCopy (Join-Path $LocalWebAppDir 'MitSync-iOS.ipa')

$metaObj = [ordered]@{
  versionName = $verName
  buildNumber = $buildNum
  fileName    = 'MitSync-iOS.ipa'
  sizeBytes   = $sizeBytes
  sizeMB      = $sizeMB
  signed      = [bool]$Signed
  sha256      = $sha256
  updatedAt   = (Get-Date).ToUniversalTime().ToString('o')
}
$metaPath = Join-Path $LocalWebAppDir 'ios-meta.json'
$metaJson = $metaObj | ConvertTo-Json -Depth 3
[IO.File]::WriteAllText($metaPath, $metaJson, (New-Object System.Text.UTF8Encoding($false)))

if ($SkipUpload) {
  Write-Host "  [BO QUA UP WEB] Da chay voi -SkipUpload." -ForegroundColor Yellow
  return
}

Write-Host "[2/3] Dang day tu dong MitSync-iOS.ipa len Intel NUC ($NucTarget)..." -ForegroundColor Cyan
& ssh -o BatchMode=yes $NucTarget "mkdir -p '$RemoteAppDir'"
if ($LASTEXITCODE -ne 0) { throw "Khong ket noi SSH duoc toi $NucTarget!" }

& scp -o BatchMode=yes $localCopy "${NucTarget}:${RemoteAppDir}/MitSync-iOS.ipa.tmp"
if ($LASTEXITCODE -ne 0) { throw "SCP file IPA that bai!" }

& scp -o BatchMode=yes $metaPath "${NucTarget}:${RemoteAppDir}/ios-meta.json"
if ($LASTEXITCODE -ne 0) { throw "SCP ios-meta.json that bai!" }

& ssh -o BatchMode=yes $NucTarget "mv -f '$RemoteAppDir/MitSync-iOS.ipa.tmp' '$RemoteAppDir/MitSync-iOS.ipa'"
if ($LASTEXITCODE -ne 0) { throw "Khong hoan tat ghi de IPA tren NUC!" }

Write-Host "[3/3] Xac minh live tai $SiteUrl/download/mit-sync.ipa va altstore-source.json ..." -ForegroundColor Cyan
$headers = & curl.exe -sS -I -m 10 "$SiteUrl/download/mit-sync.ipa"
$httpOk = ($headers | Select-String -Pattern '^HTTP/.* 200') -ne $null
$lenMatch = ($headers | Select-String -Pattern "Content-Length:\s*$sizeBytes") -ne $null
if ($httpOk -and $lenMatch) {
  Write-Host "  [LIVE OK] $SiteUrl/download/mit-sync.ipa (v$verName · $sizeMB MB) da san sang tren trang chu!" -ForegroundColor Green
  Write-Host "  [AltStore/SideStore] $SiteUrl/download/altstore-source.json" -ForegroundColor Green
} else {
  Write-Warning "Da up len NUC nhung header kiem tra lech:"
  $headers | ForEach-Object { Write-Host "  $_" }
}
