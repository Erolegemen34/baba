# Sayfayı tam bir web sitesi olarak _site klasörüne hazırlar (GitHub Pages bunu yayınlar).
# iddaaci-baba.html sadece gövdeyi içerir; burada <html>, <head> ve mobil ayarları eklenir, veri dosyaları yanına kopyalanır.
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$site = Join-Path $root '_site'
if (-not (Test-Path $site)) { New-Item -ItemType Directory -Path $site | Out-Null }
$utf8 = New-Object Text.UTF8Encoding $false
$body = [IO.File]::ReadAllText((Join-Path $root 'iddaaci-baba.html'), $utf8)
$head = '<!doctype html><html lang="tr"><head><meta charset="utf-8">' +
  '<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">' +
  '<meta name="robots" content="noindex,nofollow">' +
  '<meta name="theme-color" content="#04342C">' +
  '<link rel="manifest" href="manifest.webmanifest">' +
  '<link rel="icon" type="image/png" href="pwa/icon-192.png">' +
  '<link rel="apple-touch-icon" href="pwa/apple-touch-icon.png">' +
  '<meta name="mobile-web-app-capable" content="yes">' +
  '<meta name="apple-mobile-web-app-capable" content="yes">' +
  '<meta name="apple-mobile-web-app-title" content="Baba">' +
  '<meta name="apple-mobile-web-app-status-bar-style" content="black">' +
  '<style>[hidden]{display:none!important}body{margin:0}</style></head><body>'
[IO.File]::WriteAllText((Join-Path $site 'index.html'), $head + $body + '</body></html>', $utf8)
foreach ($f in 'veri.json', 'tablolar.json', 'gecmis.json') {
  $src = Join-Path (Join-Path $root 'veri') $f
  if (Test-Path $src) { Copy-Item $src (Join-Path $site $f) -Force }
}
# telefona kurulum (PWA): manifest ve service worker sitenin köküne, ikonlar pwa/ klasörüne
$pwa = Join-Path $root 'pwa'; if (-not (Test-Path $pwa)) { $pwa = Join-Path (Split-Path $root) 'pwa' }
foreach ($k in 'detay', 'h2h') { $kd = Join-Path (Join-Path $root 'veri') $k; if (Test-Path $kd) { $hd = Join-Path $site $k; if (-not (Test-Path $hd)) { New-Item -ItemType Directory -Path $hd | Out-Null }; Copy-Item (Join-Path $kd '*.json') $hd -Force } }
if (Test-Path $pwa) {
  $pdst = Join-Path $site 'pwa'
  if (-not (Test-Path $pdst)) { New-Item -ItemType Directory -Path $pdst | Out-Null }
  Get-ChildItem $pwa -Filter *.png | ForEach-Object { Copy-Item $_.FullName (Join-Path $pdst $_.Name) -Force }
  Copy-Item (Join-Path $pwa 'manifest.webmanifest') (Join-Path $site 'manifest.webmanifest') -Force
  Copy-Item (Join-Path $pwa 'sw.js') (Join-Path $site 'sw.js') -Force
}
[IO.File]::WriteAllText((Join-Path $site '.nojekyll'), '', $utf8)
Write-Host "Site hazır: $site"
