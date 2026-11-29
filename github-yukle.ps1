# Projeyi GitHub'a yükler, ücretsiz siteyi (GitHub Pages) açar ve ilk güncellemeyi başlatır.
# Bilgisayarda git gerekmez; GitHub'ın web arayüzü (API) kullanılır.
# Gerekenler: .env dosyasında GITHUB_TOKEN=... satırı (repo + workflow yetkili anahtar).
# Kullanım: powershell -ExecutionPolicy Bypass -File .\github-yukle.ps1
# Anahtar hiçbir zaman ekrana yazdırılmaz. Tekrar çalıştırmak güvenlidir: dosyaları günceller.
# veri/ klasörü sadece ilk yüklemede (ya da -VeriDahil ile) gönderilir; sonrasında veriyi sunucu toplar, ezilmesin.
param([string]$Repo = 'baba', [switch]$VeriDahil)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = $PSScriptRoot

$line = Get-Content (Join-Path $root '.env') -Encoding UTF8 | Where-Object { $_ -match '^\s*GITHUB_TOKEN\s*=' } | Select-Object -First 1
$tok = ($line -replace '^\s*GITHUB_TOKEN\s*=\s*', '').Trim().Trim('"')
if (-not $tok) { Write-Host '.env dosyasında GITHUB_TOKEN boş. Önce GitHub anahtarını yapıştır.'; exit 1 }
$H = @{ Authorization = "Bearer $tok"; Accept = 'application/vnd.github+json'; 'X-GitHub-Api-Version' = '2022-11-28'; 'User-Agent' = 'baba-yukleyici' }
$api = 'https://api.github.com'
function Gh([string]$method, [string]$path, $body) {
  $p = @{ Method = $method; Uri = $api + $path; Headers = $H }
  if ($null -ne $body) { $p.Body = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $body -Depth 10 -Compress)); $p.ContentType = 'application/json; charset=utf-8' }
  Invoke-RestMethod @p
}
function Code($err) { try { [int]$err.Exception.Response.StatusCode } catch { 0 } }

$usr = Gh GET '/user' $null; $me = $usr.login
# commit kaydında gerçek e-posta görünmesin
$kim = @{ name = $me; email = "$($usr.id)+$me@users.noreply.github.com" }
Write-Host "GitHub hesabı: $me"

# 1) depo (herkese açık olmalı; ücretsiz site için şart. Anahtarlar depoya girmez.)
$exists = $true
try { Gh GET "/repos/$me/$Repo" $null | Out-Null } catch { if ((Code $_) -eq 404) { $exists = $false } else { throw } }
if (-not $exists) {
  Gh POST '/user/repos' @{ name = $Repo; private = $false; auto_init = $true; description = 'Maç tahmin uygulaması (deneme)' } | Out-Null
  Write-Host "Depo oluşturuldu: $me/$Repo"
  Start-Sleep -Seconds 4
}

# 2) site ayarı: GitHub Actions ile yayınla
try { Gh POST "/repos/$me/$Repo/pages" @{ build_type = 'workflow' } | Out-Null; Write-Host 'Site (Pages) açıldı.' }
catch { if ((Code $_) -eq 409) { Gh PUT "/repos/$me/$Repo/pages" @{ build_type = 'workflow' } | Out-Null } else { Write-Warning "Pages ayarı: $($_.Exception.Message)" } }

# 3) dosyaları tek seferde gönder
$skip = '\\(\.env|\.claude|_site|\.git|yeni)(\\|$)'
if ($exists -and -not $VeriDahil) { $skip = '\\(\.env|\.claude|_site|\.git|yeni|veri)(\\|$)' }
$files = @(Get-ChildItem $root -Recurse -File -Force | Where-Object { $_.FullName.Substring($root.Length) -notmatch $skip -and $_.Name -notin '.env', 'CLAUDE.md' })
$ref = Gh GET "/repos/$me/$Repo/git/ref/heads/main" $null
$baseCommit = Gh GET "/repos/$me/$Repo/git/commits/$($ref.object.sha)" $null
$tree = @()
foreach ($f in $files) {
  $rel = $f.FullName.Substring($root.Length + 1) -replace '\\', '/'
  $b = Gh POST "/repos/$me/$Repo/git/blobs" @{ content = [Convert]::ToBase64String([IO.File]::ReadAllBytes($f.FullName)); encoding = 'base64' }
  $tree += @{ path = $rel; mode = '100644'; type = 'blob'; sha = $b.sha }
}
Write-Host ("{0} dosya hazırlandı." -f $tree.Count)
$t = Gh POST "/repos/$me/$Repo/git/trees" @{ base_tree = $baseCommit.tree.sha; tree = $tree }
$c = Gh POST "/repos/$me/$Repo/git/commits" @{ message = "Uygulama ve veri yüklendi`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"; author = $kim; committer = $kim; tree = $t.sha; parents = @($ref.object.sha) }
Gh PATCH "/repos/$me/$Repo/git/refs/heads/main" @{ sha = $c.sha } | Out-Null
Write-Host 'Dosyalar yüklendi.'

# 4) API-Football anahtarı GitHub'a eklenmiş mi? (değeri okunamaz, sadece var/yok bakılır)
$hasSecret = $true
try { Gh GET "/repos/$me/$Repo/actions/secrets/API_FOOTBALL_KEY" $null | Out-Null } catch { $hasSecret = $false }
if ($hasSecret -and -not $exists) {
  Start-Sleep -Seconds 3
  Gh POST "/repos/$me/$Repo/actions/workflows/guncelle.yml/dispatches" @{ ref = 'main'; inputs = @{ mod = 'tam' } } | Out-Null
  Write-Host 'İlk tam güncelleme başlatıldı (3-5 dakika sürer).'
} elseif (-not $hasSecret) {
  Write-Host "EKSIK: API anahtarı henüz eklenmedi -> https://github.com/$me/$Repo/settings/secrets/actions/new (Ad: API_FOOTBALL_KEY)"
}
Write-Host "Site adresi: https://$me.github.io/$Repo/"
Write-Host "Çalışma kayıtları: https://github.com/$me/$Repo/actions"
