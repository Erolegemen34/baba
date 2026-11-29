# İddaacı Baba - API-Football'dan gerçek veri çeker ve veri\veri.json dosyasına yazar.
# Kullanım (PowerShell, bu klasörde):
#   powershell -ExecutionPolicy Bypass -File .\veri-cek.ps1
# Ücretsiz plan günde 100 istek verir. İlk çalıştırma ~20, sonrakiler ~6-20 istek harcar.
# Ücretsiz planda: tarihe göre bülten, sakat/cezalı listesi, maç başına ilk 11 ve istatistik VAR;
# puan durumu, gol krallığı ve toplu maç ayrıntısı YOK.
# Ücretsiz plan sadece dün/bugün/yarın tarihlerini verir; geçmiş, her gün dünün sonuçları saklanarak birikir.
# Ayrıca dakikada istek sınırı var; betik istekler arasında birkaç saniye bekler (tamamı 2-4 dakika sürer).
# Hafif mod (-Hafif): sadece canlı ya da 15 dk içinde başlayacak maç varsa o günün skorlarını yeniler (çoğu zaman 0-2 istek).
# -Kuru: hafif modda hiçbir API isteği yapmadan sadece ne yapılacağını yazar (test için).
param([int]$Ileri = 1, [int]$DetayLimit = 14, [switch]$Hafif, [switch]$Kuru)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = $PSScriptRoot
$out = Join-Path $root 'veri'
$hist = Join-Path $out 'gecmis'
$detDir = Join-Path $out 'detay'
foreach ($d in @($out, $hist, $detDir)) { if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d | Out-Null } }
$utf8 = New-Object Text.UTF8Encoding $false

# --- anahtar: sunucuda ortam değişkeninden (GitHub Secrets), bilgisayarda .env dosyasından ---
$key = $env:API_FOOTBALL_KEY
if (-not $key) {
  $envFile = Join-Path $root '.env'
  if (-not (Test-Path $envFile)) { Write-Host '.env dosyası bulunamadı.'; exit 1 }
  $line = Get-Content $envFile -Encoding UTF8 | Where-Object { $_ -match '^\s*API_FOOTBALL_KEY\s*=' } | Select-Object -First 1
  $key = ($line -replace '^\s*API_FOOTBALL_KEY\s*=\s*', '').Trim().Trim('"')
}
if (-not $key -or $key -eq 'BURAYA_YAPISTIR') { Write-Host 'Önce .env dosyasına API anahtarını yapıştır.'; exit 1 }

$base = 'https://v3.football.api-sports.io'
$headers = @{ 'x-apisports-key' = $key }
$script:used = 0
$script:problems = @()
$script:last = [DateTime]::MinValue
function Api([string]$path) {
  $wait = 6500 - ((Get-Date) - $script:last).TotalMilliseconds
  if ($wait -gt 0) { Start-Sleep -Milliseconds ([int]$wait) }
  $script:used++
  $script:dayUsed++
  WriteJson $cntFile ([pscustomobject]@{ d = $cntDay; n = $script:dayUsed })
  try { $r = Invoke-RestMethod -Uri ($base + $path) -Headers $headers -Method Get }
  catch { Write-Host 'Dakika sınırına takıldı, 60 sn bekleniyor...'; Start-Sleep -Seconds 60; $r = Invoke-RestMethod -Uri ($base + $path) -Headers $headers -Method Get }
  $script:last = Get-Date
  if ($r.errors -and -not ($r.errors -is [array])) {
    $msg = ($r.errors | ConvertTo-Json -Compress)
    $script:problems += "$path -> $msg"
  }
  return $r
}
function WriteJson([string]$file, $obj) { [IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $obj -Depth 30 -Compress), $utf8) }
# PowerShell 5.1'de ConvertFrom-Json diziyi tek nesne olarak verir; değişkene alıp tekrar yayınlıyoruz.
function ReadJson([string]$file) { $v = [IO.File]::ReadAllText($file, $utf8) | ConvertFrom-Json; $v }

# --- günlük istek sayacı (API-Football günü UTC gece yarısı sıfırlar) ---
$cntFile = Join-Path $out 'sayac.json'
$cntDay = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd')
$script:dayUsed = 0
if (Test-Path $cntFile) { $c = ReadJson $cntFile; if ($c.d -eq $cntDay) { $script:dayUsed = [int]$c.n } }

# 15 lig + 3 Avrupa kupası (API-Football lig numaraları)
$LIG = @{ 203='tr'; 39='en'; 140='es'; 135='it'; 78='de'; 61='fr'; 88='nl'; 94='pt'; 40='ec'; 144='be'; 179='sc'; 218='at'; 207='ch'; 197='gr'; 119='dk'; 2='ucl'; 3='uel'; 848='uecl' }
$tz = 'Europe/Istanbul'
$now = Get-Date

function Compact($f) {
  [pscustomobject]@{
    id = $f.fixture.id; ts = $f.fixture.timestamp
    st = $f.fixture.status.short; el = $f.fixture.status.elapsed
    lg = $LIG[[int]$f.league.id]; rd = $f.league.round
    h = [pscustomobject]@{ id = $f.teams.home.id; n = $f.teams.home.name }
    a = [pscustomobject]@{ id = $f.teams.away.id; n = $f.teams.away.name }
    gh = $f.goals.home; ga = $f.goals.away; hth = $f.score.halftime.home; hta = $f.score.halftime.away
  }
}
function DayFixtures([string]$ds) {
  $r = Api "/fixtures?date=$ds&timezone=$tz"
  return @($r.response | Where-Object { $LIG.ContainsKey([int]$_.league.id) } | ForEach-Object { Compact $_ })
}

if ($Hafif) {
  # --- hafif mod: önceki veri.json üzerinden sadece aktif günlerin skorlarını yenile ---
  $vf = Join-Path $out 'veri.json'
  if (-not (Test-Path $vf)) { Write-Host 'Önce tam çalıştırma gerekli.'; exit 0 }
  $V = ReadJson $vf
  $nowTs = [DateTimeOffset]::Now.ToUnixTimeSeconds()
  $bitti = @('FT','AET','PEN','PST','CANC','ABD','AWD','WO')
  $canliSt = @('1H','HT','2H','ET','BT','P','LIVE','INT')
  # aktif: canlı görünen ya da 15 dk içinde başlayacak / son 4 saatte başlamış ve bitmemiş maçlar
  $act = @($V.fixtures | Where-Object { ($bitti -notcontains $_.st) -and (($canliSt -contains $_.st) -or (($_.ts -le $nowTs + 900) -and ($_.ts -ge $nowTs - 14400))) })
  if ($act.Count -eq 0) { Write-Host 'Canlı ya da yaklaşan maç yok; istek harcanmadı.'; exit 0 }
  # --- bütçe: API günü (UTC) bitene ya da son maç bitene kadar kalan 15 dk'lık turlara kalan isteği yay ---
  $left = 92 - $script:dayUsed
  if ($left -le 0) { Write-Host "Günlük sınır korunuyor ($($script:dayUsed)/100); istek harcanmadı."; exit 0 }
  $utcEnd = [DateTimeOffset]::new((Get-Date).ToUniversalTime().Date.AddDays(1), [TimeSpan]::Zero).ToUnixTimeSeconds()
  $son = @($V.fixtures | Where-Object { ($bitti -notcontains $_.st) -and ([long]$_.ts -lt $utcEnd) } | ForEach-Object { [long]$_.ts } | Measure-Object -Maximum).Maximum
  $lastEnd = if ($son) { [Math]::Min([long]$son + 7200, $utcEnd) } else { [Math]::Min($nowTs + 7200, $utcEnd) }
  $slots = [Math]::Max(1, [Math]::Ceiling(($lastEnd - $nowTs) / 900))
  $step = [Math]::Max(1, [Math]::Ceiling($slots / $left))
  $slot = [Math]::Floor($nowTs / 900)
  if ($step -gt 1 -and ($slot % $step) -ne 0) { Write-Host "Bütçe korunuyor: bu tur atlandı (kalan $left istek, ~$slots tur, her $step turda bir)."; exit 0 }
  $DetayLimit = if ($left -gt ($slots * 2 + 5)) { 1 } else { 0 }
  $dates = @($act | ForEach-Object { [DateTimeOffset]::FromUnixTimeSeconds([long]$_.ts).ToLocalTime().ToString('yyyy-MM-dd') } | Sort-Object -Unique)
  if ($Kuru) { Write-Host ("KURU ÇALIŞMA: {0} aktif maç, günler={1}, kalan={2}, tur={3}, adım={4}, detay={5}" -f $act.Count, ($dates -join ','), $left, $slots, $step, $DetayLimit); exit 0 }
  $new = @{}
  foreach ($ds in $dates) { foreach ($f in (DayFixtures $ds)) { $new["$($f.id)"] = $f } }
  $cur = @($V.fixtures | ForEach-Object { if ($new.ContainsKey("$($_.id)")) { $new["$($_.id)"] } else { $_ } })
  $inj = @($V.inj); $prevData = $V.prev; $histOnly = @($V.hist)
  Write-Host ("Hafif güncelleme: {0} aktif maç, {1} gün yenilendi." -f $act.Count, $dates.Count)
} else {
$st = Api '/status'
Write-Host ("Plan: {0} | Bugün kullanılan istek (başlangıç): {1}/{2}" -f $st.response.subscription.plan, $st.response.requests.current, $st.response.requests.limit_day)
$script:dayUsed = [Math]::Max($script:dayUsed, [int]$st.response.requests.current + 1)

# --- geçmiş günler: daha önceki çalıştırmalarda saklanan sonuçlar (son 21 gün) ---
$past = @()
foreach ($d in 21..2) {
  $file = Join-Path $hist ($now.AddDays(-$d).ToString('yyyy-MM-dd') + '.json')
  if (Test-Path $file) { $past += @(ReadJson $file) }
}
Write-Host ("Saklanan geçmiş maç: {0}" -f $past.Count)

# --- takım güçleri için 2024-25 sezonu gol istatistikleri (ücretsiz planın izin verdiği son sezon; bir kez çekilir) ---
$prevFile = Join-Path $out 'sezon-2024.json'
if (-not (Test-Path $prevFile)) {
  $prev = [ordered]@{}
  foreach ($lid in $LIG.Keys) {
    $code = $LIG[$lid]
    if ($code -in @('ucl','uel','uecl')) { continue }
    $r = Api "/standings?league=$lid&season=2024"
    $rows = @()
    foreach ($grp in @($r.response | ForEach-Object { $_.league.standings })) {
      foreach ($t in @($grp)) { $rows += [pscustomobject]@{ id = $t.team.id; n = $t.team.name; o = $t.all.played; a = $t.all.goals.for; y = $t.all.goals.against } }
    }
    $prev[$code] = $rows
    Write-Host ("2024-25 {0}: {1} takım" -f $code, $rows.Count)
  }
  WriteJson $prevFile ([pscustomobject]$prev)
}
$prevData = ReadJson $prevFile

# --- bilgisayar kapalı kaldıysa önceki günün sonuçları kaçmış olabilir: izin veriliyorsa bir kez tamamla ---
$d2 = $now.AddDays(-2).ToString('yyyy-MM-dd')
$f2 = Join-Path $hist "$d2.json"
if (-not (Test-Path $f2)) {
  $fx2 = DayFixtures $d2
  if ($fx2.Count -gt 0) { WriteJson $f2 $fx2; $past += $fx2; Write-Host ("{0}: {1} maç (kaçan gün tamamlandı)" -f $d2, $fx2.Count) }
  else { WriteJson $f2 @() }   # boş ya da erişilemeyen gün: bir daha istek harcamasın
}

# --- güncel günler: her çalıştırmada yenilenir ---
$cur = @()
foreach ($d in (-1..$Ileri)) {
  $ds = $now.AddDays($d).ToString('yyyy-MM-dd')
  $fx = DayFixtures $ds
  if ($d -eq -1) { WriteJson (Join-Path $hist "$ds.json") $fx }
  $cur += $fx
  Write-Host ("{0}: {1} maç" -f $ds, $fx.Count)
}

# --- sakat / cezalı (bugün ve yarın) ---
$inj = @()
foreach ($d in 0..1) {
  $ds = $now.AddDays($d).ToString('yyyy-MM-dd')
  $r = Api "/injuries?date=$ds&timezone=$tz"
  foreach ($x in @($r.response | Where-Object { $LIG.ContainsKey([int]$_.league.id) })) {
    $inj += [pscustomobject]@{ fx = $x.fixture.id; team = $x.team.id; p = $x.player.name; t = $x.player.type; r = $x.player.reason }
  }
}
Write-Host ("Eksik oyuncu kaydı: {0}" -f $inj.Count)
}

# --- maç ayrıntısı: canlı maçlarda istatistik + ilk 11, 75 dk içinde başlayacaklarda ilk 11 ---
$live = @('1H','HT','2H','ET','BT','P','LIVE','INT')
$nowTs = [DateTimeOffset]::Now.ToUnixTimeSeconds()
$budget = $DetayLimit
$todayStart = [DateTimeOffset]::new($now.Date).ToUnixTimeSeconds()
foreach ($f in ($cur | Sort-Object ts)) {
  if ($budget -le 0) { break }
  $file = Join-Path $detDir "$($f.id).json"
  $det = if (Test-Path $file) { ReadJson $file } else { [pscustomobject]@{ xi = @(); st = @(); stAt = '' } }
  $isLive = $live -contains $f.st
  $soon = ($f.st -eq 'NS') -and (($f.ts - $nowTs) -lt 4500) -and (($f.ts - $nowTs) -gt -1800)
  $justDone = ($f.st -eq 'FT') -and ($f.ts -ge $todayStart) -and ($det.stAt -ne 'FT') -and (@($det.st).Count -gt 0)
  $changed = $false
  if (($isLive -or $soon) -and @($det.xi).Count -eq 0) {
    $r = Api "/fixtures/lineups?fixture=$($f.id)"; $budget--
    $det.xi = @($r.response | ForEach-Object { [pscustomobject]@{ team = $_.team.id; form = $_.formation; p = @($_.startXI | ForEach-Object { [pscustomobject]@{ n = $_.player.name; no = $_.player.number; pos = $_.player.pos } }) } })
    $changed = $true
  }
  if (($isLive -or $justDone) -and $budget -gt 0) {
    $r = Api "/fixtures/statistics?fixture=$($f.id)"; $budget--
    $det.st = @($r.response | ForEach-Object { $o = [ordered]@{ team = $_.team.id }; foreach ($s in $_.statistics) { $o[$s.type] = $s.value }; [pscustomobject]$o })
    $det.stAt = $f.st
    $changed = $true
  }
  if ($changed) { WriteJson $file $det }
}

# --- uygulamanın okuyacağı tek dosya ---
if (-not $Hafif) {
  $ids = @{}; $cur | ForEach-Object { $ids[$_.id] = $true }
  $histOnly = @($past | Where-Object { -not $ids.ContainsKey($_.id) })
}
$det = @{}
foreach ($f in $cur) { $file = Join-Path $detDir "$($f.id).json"; if (Test-Path $file) { $det["$($f.id)"] = ReadJson $file } }
WriteJson (Join-Path $out 'veri.json') ([pscustomobject]@{ at = (Get-Date).ToString('s'); fixtures = $cur; hist = $histOnly; inj = $inj; det = $det; prev = $prevData })

$size = [Math]::Round((Get-Item (Join-Path $out 'veri.json')).Length / 1KB)
Write-Host ("Bitti: veri\veri.json ({0} KB). Bu çalıştırmada {1} istek kullanıldı; bugün toplam ~{2}/100." -f $size, $script:used, $script:dayUsed)
if ($script:problems.Count) { Write-Host 'Uyarılar:'; $script:problems | ForEach-Object { Write-Host " - $_" } }
