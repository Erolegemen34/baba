# Maç verisi (yeni sürüm) - API-Football ücretsiz plan: günde 100 istek, dakikada 10, sadece dün/bugün/yarın.
#   Tam çalışma  : bülten + sakatlar + tahminleri hesaplayıp kilitler + haftanın listesi + maç ayrıntıları
#   -Hafif       : sadece oynanan günün skorları + kalan hakka göre maç ayrıntısı
#   -Kuru        : hiç istek atmadan ne yapılacağını yazar
# Ayrıntı tek istekle gelir (/fixtures?id=): olaylar, ilk 11, istatistik, oyuncu puanı -> veri\detay\{id}.json
param([switch]$Hafif, [switch]$Kuru, [int]$DetayLimit = -1)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = $PSScriptRoot
$out = Join-Path $root 'veri'; $hist = Join-Path $out 'gecmis'; $detDir = Join-Path $out 'detay'; $hafDir = Join-Path $out 'hafta'; $h2hDir = Join-Path $out 'h2h'
foreach ($d in @($out, $hist, $detDir, $hafDir, $h2hDir)) { if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d | Out-Null } }
$utf8 = New-Object Text.UTF8Encoding $false
function WriteJson([string]$file, $obj) { [IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $obj -Depth 30 -Compress), $utf8) }
function ReadJson([string]$file) { $v = [IO.File]::ReadAllText($file, $utf8) | ConvertFrom-Json; $v }   # 5.1 dizi düzeltmesi: değişkene al, yeniden yayınla

# --- anahtar: sunucuda ortam değişkeni, bilgisayarda .env (bu klasörde ya da bir üstünde) ---
$key = $env:API_FOOTBALL_KEY
if (-not $key) {
  $envFile = @((Join-Path $root '.env'), (Join-Path (Split-Path $root) '.env')) | Where-Object { Test-Path $_ } | Select-Object -First 1
  if (-not $envFile) { Write-Host '.env dosyası bulunamadı.'; exit 1 }
  $line = Get-Content $envFile -Encoding UTF8 | Where-Object { $_ -match '^\s*API_FOOTBALL_KEY\s*=' } | Select-Object -First 1
  $key = ($line -replace '^\s*API_FOOTBALL_KEY\s*=\s*', '').Trim().Trim('"')
}
if (-not $key) { Write-Host 'API anahtarı yok.'; exit 1 }

# --- günlük sayaç (API günü UTC gece yarısı sıfırlanır) ---
$SINIR = 92
$cntFile = Join-Path $out 'sayac.json'
$cntDay = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd')
$script:dayUsed = 0; $script:used = 0; $script:problems = @(); $script:last = [DateTime]::MinValue
if (Test-Path $cntFile) { $c = ReadJson $cntFile; if ($c.d -eq $cntDay) { $script:dayUsed = [int]$c.n } }
$headers = @{ 'x-apisports-key' = $key }
# Yanıtı döndürür; hata varsa $null. Günlük sınıra gelindiyse hiç istek atmaz.
function Api([string]$path, [switch]$Ucretsiz) {
  for ($deneme = 0; $deneme -lt 2; $deneme++) {
    if (-not $Ucretsiz -and $script:dayUsed -ge $SINIR) { $script:problems += "$path -> günlük sınır korunuyor"; return $null }
    $wait = 6500 - ((Get-Date) - $script:last).TotalMilliseconds
    if ($wait -gt 0) { Start-Sleep -Milliseconds ([int]$wait) }
    if (-not $Ucretsiz) { $script:used++; $script:dayUsed++; WriteJson $cntFile ([pscustomobject]@{ d = $cntDay; n = $script:dayUsed }) }
    $script:last = Get-Date
    try { $r = Invoke-RestMethod -Uri ('https://v3.football.api-sports.io' + $path) -Headers $headers -Method Get }
    catch { if ($deneme -eq 0) { Start-Sleep -Seconds 60; continue }; $script:problems += "$path -> bağlantı hatası"; return $null }
    if ($r.errors -and -not ($r.errors -is [array])) {
      if ($r.errors.rateLimit -and $deneme -eq 0) { Start-Sleep -Seconds 65; continue }
      $script:problems += "$path -> $($r.errors | ConvertTo-Json -Compress)"; return $null
    }
    return $r
  }
  return $null
}

# --- ligler: kod, gol ortalaması (ön bilgi), güç katsayısı, önem (haftanın listesi ve ayrıntı önceliği) ---
$L = @{}
function Lig($id, $kod, $gol, $guc, $onem, $kupa = $false) { $L[$kod] = [pscustomobject]@{ id = $id; kod = $kod; gol = $gol; guc = $guc; onem = $onem; kupa = $kupa } }
Lig 203 'tr' 2.80 .80 2.2;  Lig 204 'tr2' 2.60 .58 .75
Lig 39 'en' 2.85 1 2.0;     Lig 40 'ec' 2.55 .78 .75;  Lig 41 'e1' 2.60 .62 .4;  Lig 42 'e2' 2.60 .52 .3
Lig 140 'es' 2.60 .98 1.8;  Lig 141 'es2' 2.35 .70 .5
Lig 135 'it' 2.55 .96 1.7;  Lig 136 'it2' 2.40 .68 .5
Lig 78 'de' 3.10 .96 1.6;   Lig 79 'de2' 3.00 .72 .55
Lig 61 'fr' 2.75 .90 1.3;   Lig 62 'fr2' 2.50 .65 .4
Lig 88 'nl' 3.15 .85 .8; Lig 94 'pt' 2.60 .86 .8; Lig 144 'be' 2.85 .80 .5; Lig 179 'sc' 2.75 .75 .5
Lig 218 'at' 3.05 .75 .4; Lig 207 'ch' 3.00 .75 .4; Lig 197 'gr' 2.45 .76 .45; Lig 119 'dk' 2.90 .75 .4
Lig 2 'ucl' 3.00 1 2.6 $true; Lig 3 'uel' 2.80 1 1.6 $true; Lig 848 'uecl' 2.70 1 1.2 $true
$LIG = @{}; foreach ($x in $L.Values) { $LIG[[int]$x.id] = $x.kod }
$tz = 'Europe/Istanbul'
$now = Get-Date
$nowTs = [DateTimeOffset]::Now.ToUnixTimeSeconds()
$BITTI = @('FT', 'AET', 'PEN', 'PST', 'CANC', 'ABD', 'AWD', 'WO')
$CANLI = @('1H', 'HT', '2H', 'ET', 'BT', 'P', 'LIVE', 'INT')
function GunOf($f) { [DateTimeOffset]::FromUnixTimeSeconds([long]$f.ts).LocalDateTime.ToString('yyyy-MM-dd') }

function Compact($f) {
  [pscustomobject][ordered]@{
    id = $f.fixture.id; ts = $f.fixture.timestamp; st = $f.fixture.status.short; el = $f.fixture.status.elapsed; ex = $f.fixture.status.extra
    lg = $LIG[[int]$f.league.id]; rd = $f.league.round
    h = [pscustomobject]@{ id = $f.teams.home.id; n = $f.teams.home.name }; a = [pscustomobject]@{ id = $f.teams.away.id; n = $f.teams.away.name }
    gh = $f.goals.home; ga = $f.goals.away; hth = $f.score.halftime.home; hta = $f.score.halftime.away; fh = $f.score.fulltime.home; fa = $f.score.fulltime.away
    rf = $f.fixture.referee; vn = $f.fixture.venue.name
    lh = $null; la = $null; pt = $null
  }
}
# $null: alınamadı (eldeki veri korunur). Boş dizi: o gün gerçekten maç yok.
function DayFixtures([string]$ds) {
  $r = Api "/fixtures?date=$ds&timezone=$tz"
  if ($null -eq $r) { return $null }
  return , @($r.response | Where-Object { $LIG.ContainsKey([int]$_.league.id) } | ForEach-Object { Compact $_ })
}

# --- önceki veri ---
$vf = Join-Path $out 'veri.json'
$V = if (Test-Path $vf) { ReadJson $vf } else { $null }
$eski = @{}; if ($V) { foreach ($f in @($V.fixtures) + @($V.hist)) { if ($f -and $f.id) { $eski["$($f.id)"] = $f } } }
$gunler = [ordered]@{}
if ($V) { foreach ($f in @($V.fixtures)) { $g = GunOf $f; if (-not $gunler.Contains($g)) { $gunler[$g] = @() }; $gunler[$g] += $f } }

# --- kayıtlı geçmiş (son 35 gün) ---
$past0 = @(); foreach ($d in 35..1) { $file = Join-Path $hist ($now.AddDays(-$d).ToString('yyyy-MM-dd') + '.json'); if (Test-Path $file) { $past0 += @(ReadJson $file | Where-Object { $_.id }) } }

$tam = -not $Hafif
if ($Hafif) {
  if (-not $V) { Write-Host 'Önce tam çalıştırma gerekli.'; exit 0 }
  $act = @($V.fixtures | Where-Object { ($BITTI -notcontains $_.st) -and (($CANLI -contains $_.st) -or (($_.ts -le $nowTs + 900) -and ($_.ts -ge $nowTs - 14400))) })
  if (-not $act.Count) { Write-Host 'Canlı ya da yaklaşan maç yok; istek harcanmadı.'; exit 0 }
  $cek = @($act | ForEach-Object { GunOf $_ } | Sort-Object -Unique)
} else { $cek = @(-1, 0, 1 | ForEach-Object { $now.AddDays($_).ToString('yyyy-MM-dd') }) }

# --- bütçe: kalan istek, API günü bitene kadar saatte ~1 çalışmaya yayılır; her çalışmaya skor için 2 istek ayrılır ---
$utcEnd = [DateTimeOffset]::new((Get-Date).ToUniversalTime().Date.AddDays(1), [TimeSpan]::Zero).ToUnixTimeSeconds()
$kalanTur = [Math]::Max(1, [Math]::Ceiling(($utcEnd - $nowTs) / 3600))
function DetayHakki {
  $bos = $SINIR - $script:dayUsed - 2 * $kalanTur
  if ($bos -le 0) { return 0 }
  return [Math]::Min(14, [Math]::Max(1, [Math]::Ceiling($bos / $kalanTur)))
}
if ($Kuru) { Write-Host ("KURU: tam={0} günler={1} kullanılan={2}/{3} kalan tur={4} ayrıntı hakkı={5}" -f $tam, ($cek -join ','), $script:dayUsed, $SINIR, $kalanTur, (DetayHakki)); exit 0 }

if ($tam) {
  $st = Api '/status' -Ucretsiz
  if ($st) { $script:dayUsed = [Math]::Max($script:dayUsed, [int]$st.response.requests.current); Write-Host ("Plan: {0} | Bugün kullanılan: {1}/{2}" -f $st.response.subscription.plan, $st.response.requests.current, $st.response.requests.limit_day) }
}
$alinan = 0
foreach ($ds in $cek) {
  $fx = DayFixtures $ds
  if ($null -eq $fx) { Write-Host "${ds}: alınamadı, eldeki veri korunuyor"; continue }
  foreach ($f in $fx) { $o = $eski["$($f.id)"]; if ($o -and $o.lh) { $f.lh = $o.lh; $f.la = $o.la; $f.pt = $o.pt } }   # kilitli tahmin taşınır
  $gunler[$ds] = $fx; $alinan++
  Write-Host ("{0}: {1} maç" -f $ds, $fx.Count)
}
if (-not $alinan) { Write-Host 'Hiçbir gün alınamadı; dosya değiştirilmedi.'; $script:problems | ForEach-Object { Write-Host " - $_" }; exit 0 }
$pencere = @(-1, 0, 1 | ForEach-Object { $now.AddDays($_).ToString('yyyy-MM-dd') })
if ($Hafif) { $pencere = @($gunler.Keys | Sort-Object | Select-Object -Last 3) }
$cur = @(); foreach ($g in $pencere) { if ($gunler.Contains($g)) { $cur += @($gunler[$g]) } }

# --- sakat / cezalı ---
if ($tam) {
  $inj = @(); $injOk = $false
  foreach ($ds in @($pencere | Where-Object { $_ -ge $now.ToString('yyyy-MM-dd') })) {
    $r = Api "/injuries?date=$ds&timezone=$tz"
    if ($null -eq $r) { continue }
    $injOk = $true
    foreach ($x in @($r.response | Where-Object { $LIG.ContainsKey([int]$_.league.id) })) { $inj += [pscustomobject]@{ fx = $x.fixture.id; team = $x.team.id; p = $x.player.name; t = $x.player.type; r = $x.player.reason } }
  }
  if (-not $injOk -and $V) { $inj = @($V.inj) }
  Write-Host ("Eksik oyuncu kaydı: {0}" -f $inj.Count)
} else { $inj = @($V.inj) }

# --- 2024-25 sezonu gol ortalamaları: lig başına bir kez çekilir ---
$prevFile = Join-Path $out 'sezon-2024.json'
$prev = [ordered]@{}; if (Test-Path $prevFile) { $p0 = ReadJson $prevFile; foreach ($p in $p0.PSObject.Properties) { $prev[$p.Name] = @($p.Value) } }
if ($tam) {
  foreach ($x in $L.Values) {
    if ($x.kupa -or $prev.Contains($x.kod)) { continue }
    $r = Api "/standings?league=$($x.id)&season=2024"
    if ($null -eq $r) { continue }
    $rows = @(); foreach ($grp in @($r.response | ForEach-Object { $_.league.standings })) { foreach ($t in @($grp)) { $rows += [pscustomobject]@{ id = $t.team.id; n = $t.team.name; o = $t.all.played; a = $t.all.goals.for; y = $t.all.goals.against } } }
    $prev[$x.kod] = $rows; Write-Host ("2024-25 {0}: {1} takım" -f $x.kod, $rows.Count)
    WriteJson $prevFile ([pscustomobject]$prev)
  }
}

# --- takım gücü: bu sezonun puan tablosu (Wikipedia) + 2024-25; tahmin SADECE başlamamış maça, günde bir kez yazılır ve kilitlenir ---
$tabF = Join-Path $out 'tablolar.json'
$TAB = if (Test-Path $tabF) { ReadJson $tabF } else { $null }
function Nrm([string]$s) { $s = $s.ToLowerInvariant().Replace([string][char]0x131, 'i').Replace([string][char]0xF8, 'o').Replace([string][char]0xE6, 'ae').Replace([string][char]0xDF, 'ss').Normalize([Text.NormalizationForm]::FormD); return ($s -replace '[^a-z0-9]', '') }
$ALIAS = @{ wsgwattens = 'wsgtirol'; rapidvienna = 'skrapid'; austriavienna = 'austriawien'; sttruiden = 'sinttruiden'; unionstgilloise = 'unionsg'; '1899hoffenheim' = 'tsghoffenheim'; odense = 'ob'; qpr = 'queensparkrangers'; sheffieldutd = 'sheffieldunited'; wolves = 'wolverhamptonwanderers'; deportivolacoruna = 'deportivoacoruna'; olympiakospiraeus = 'olympiacos'; necnijmegen = 'nec'; azalkmaar = 'az'; bayernmunich = 'bayernmunich'; mkdons = 'miltonkeynesdons'; celtadevigoii = 'celtafortuna' }
$tabKey = @{}; $tabAvg = @{}
if ($TAB) { foreach ($p in $TAB.leagues.PSObject.Properties) { $rs = @($p.Value.rows); $tabKey[$p.Name] = @($rs | ForEach-Object { [pscustomobject]@{ k = (Nrm $_.n); r = $_ } }); $o = 0; $g = 0; foreach ($r in $rs) { $o += [int]$r.o; $g += [int]$r.a }; $tabAvg[$p.Name] = [pscustomobject]@{ o = $o; g = $g } } }
function TabRow([string]$kod, [string]$ad) {
  if (-not $tabKey.ContainsKey($kod)) { return $null }
  $k = Nrm $ad; if ($ALIAS.ContainsKey($k)) { $k = $ALIAS[$k] }
  $x = $tabKey[$kod] | Where-Object { $_.k -eq $k } | Select-Object -First 1
  if (-not $x -and $k.Length -gt 3) { $x = $tabKey[$kod] | Where-Object { $_.k.Length -gt 3 -and ($_.k.Contains($k) -or $k.Contains($_.k)) } | Select-Object -First 1 }
  if ($x) { return $x.r } else { return $null }
}
$prevBy = @{}
foreach ($kod in $prev.Keys) { $o = 0; $g = 0; foreach ($r in $prev[$kod]) { $o += [int]$r.o; $g += [int]$r.a }; $avg = if ($o) { $g / $o } else { 1.35 }; foreach ($r in $prev[$kod]) { if ([int]$r.o) { $prevBy["$($r.id)"] = [pscustomobject]@{ kod = $kod; att = 1 + .75 * (($r.a / $r.o) / $avg - 1); def = 1 + .75 * (($r.y / $r.o) / $avg - 1) } } } }
$dom = @{}; foreach ($f in @($past0) + $cur) { if ($f -and $L[$f.lg] -and -not $L[$f.lg].kupa) { $dom["$($f.h.id)"] = $f.lg; $dom["$($f.a.id)"] = $f.lg } }
$gucC = @{}; $script:eslesmeyen = @{}
function Guc($t) {
  $k = "$($t.id)"; if ($gucC.ContainsKey($k)) { return $gucC[$k] }
  $p = $prevBy[$k]; $kod = if ($dom.ContainsKey($k)) { $dom[$k] } elseif ($p) { $p.kod } else { $null }
  if ($p -and $kod -and $p.kod -ne $kod) { $o = $L[$p.kod].guc / $L[$kod].guc; $att = $p.att * $o; $def = $p.def / $o } elseif ($p) { $att = $p.att; $def = $p.def } elseif ($kod) { $att = .9; $def = 1.1 } else { $att = .95; $def = 1.05 }
  $row = if ($kod) { TabRow $kod $t.n } else { $null }
  if ($kod -and -not $row -and $tabKey.ContainsKey($kod) -and $tabKey[$kod].Count) { $script:eslesmeyen["$kod|$($t.n)"] = 1 }
  if ($row -and [int]$row.o -ge 3 -and $tabAvg[$kod].o) { $avg = $tabAvg[$kod].g / $tabAvg[$kod].o; $n = [int]$row.o; $att = ($att * 8 + (1 + .75 * (($row.a / $n) / $avg - 1)) * $n) / (8 + $n); $def = ($def * 8 + (1 + .75 * (($row.y / $n) / $avg - 1)) * $n) / (8 + $n) }
  $g = [pscustomobject]@{ att = [Math]::Min(1.95, [Math]::Max(.5, $att)); def = [Math]::Min(1.65, [Math]::Max(.5, $def)); kod = $kod }
  $gucC[$k] = $g; return $g
}
$injBy = @{}; foreach ($x in $inj) { $k = "$($x.fx)|$($x.team)"; if (-not $injBy.ContainsKey($k)) { $injBy[$k] = @{} }; $injBy[$k]["$($x.p)"] = if ("$($x.t)" -match 'questionable|doubt') { .5 } else { 1 } }
function Eksik($f, $tid) { $am = 1.0; $dm = 1.0; $h = $injBy["$($f.id)|$tid"]; if ($h) { foreach ($w in $h.Values) { $am *= 1 - .03 * $w; $dm *= 1 + .02 * $w } }; return [Math]::Max(.85, $am), [Math]::Min(1.12, $dm) }
function Tahmin($f) {
  $lg = $L[$f.lg]; $h = Guc $f.h; $a = Guc $f.a
  $ort = $lg.gol / 2; if (-not $lg.kupa -and $tabAvg[$f.lg] -and $tabAvg[$f.lg].o) { $ort = ($ort * 60 + $tabAvg[$f.lg].g) / (60 + $tabAvg[$f.lg].o) }
  $kh = 1.0; $ka = 1.0; if ($lg.kupa) { $kh = if ($h.kod) { $L[$h.kod].guc } else { .72 }; $ka = if ($a.kod) { $L[$a.kod].guc } else { .72 } }
  $eh = Eksik $f $f.h.id; $ea = Eksik $f $f.a.id
  $f.lh = [Math]::Round([Math]::Min([double]5, [Math]::Max([double].15, $ort * $h.att * $kh * $eh[0] * ($a.def / $ka) * $ea[1] * 1.10)), 3)
  $f.la = [Math]::Round([Math]::Min([double]5, [Math]::Max([double].15, $ort * $a.att * $ka * $ea[0] * ($h.def / $kh) * $eh[1] * .90)), 3)
  $f.pt = $nowTs
}
$yeniT = 0
foreach ($f in $cur) { if ($f.st -in 'NS', 'TBD' -and $f.ts -gt $nowTs + 120 -and ($tam -or -not $f.lh)) { Tahmin $f; $yeniT++ } }
Write-Host ("Kilitlenen tahmin: {0}" -f $yeniT)
if ($script:eslesmeyen.Count) { Write-Host ("Tabloda bulunamayan takım: " + (($script:eslesmeyen.Keys | Sort-Object) -join ', ')) }

# --- geçmiş: her çalışmada dün ve bugün yazılır (bir çalışma kaçsa da gün kaybolmaz); boş veri dolu dosyayı ezmez ---
$bugun = $now.ToString('yyyy-MM-dd')
foreach ($g in @($gunler.Keys)) { if ($g -le $bugun -and @($gunler[$g]).Count) { WriteJson (Join-Path $hist "$g.json") @($gunler[$g]) } }
$ids = @{}; foreach ($f in $cur) { $ids["$($f.id)"] = 1 }
$histOnly = @($past0 | Where-Object { -not $ids.ContainsKey("$($_.id)") })

# --- haftanın listesi: her gün için en büyük maçlar, bir gün önceden seçilir; seçilen maç listeden çıkmaz ---
$KOTA = @{ Monday = 1; Tuesday = 2; Wednesday = 2; Thursday = 1; Friday = 1; Saturday = 4; Sunday = 4 }
function HaftaKey([DateTime]$d) { $pzt = $d.Date.AddDays(-((([int]$d.DayOfWeek) + 6) % 7)); return $pzt.ToString('yyyy-MM-dd') }
function Buyukluk($f) { $h = Guc $f.h; $a = Guc $f.a; $sh = $h.att / $h.def; $sa = $a.att / $a.def; return $L[$f.lg].onem * (.55 + .45 * ($sh + $sa) / 2) * (.8 + .2 * [Math]::Exp(-[Math]::Abs([Math]::Log($sh / $sa)))) }
$haftalar = @{}
foreach ($file in @(Get-ChildItem $hafDir -Filter *.json | Sort-Object Name | Select-Object -Last 10)) { $x = ReadJson $file.FullName; $haftalar[$x.w] = [pscustomobject]@{ w = $x.w; m = @($x.m) } }
foreach ($g in @($pencere | Where-Object { $_ -and $_ -ge $bugun })) {
  $gd = [DateTime]::ParseExact($g, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture); $w = HaftaKey $gd
  if (-not $haftalar.ContainsKey($w)) { $haftalar[$w] = [pscustomobject]@{ w = $w; m = @() } }
  $var = @($haftalar[$w].m | Where-Object { (GunOf $_) -eq $g }); $bosYer = $KOTA["$($gd.DayOfWeek)"] - $var.Count
  if ($bosYer -le 0 -or -not $gunler.Contains($g)) { continue }
  $aday = @($gunler[$g] | Where-Object { $_.st -eq 'NS' -and $_.ts -gt $nowTs + 1800 -and @($var | ForEach-Object { $_.id }) -notcontains $_.id } | ForEach-Object { [pscustomobject]@{ f = $_; b = (Buyukluk $_) } } | Where-Object { $_.b -ge .9 } | Sort-Object b -Descending)
  foreach ($x in @($aday | Select-Object -First $bosYer)) { $haftalar[$w].m += [pscustomobject][ordered]@{ id = $x.f.id; ts = $x.f.ts; lg = $x.f.lg; h = $x.f.h; a = $x.f.a; st = 'NS'; r = $null; lh = $x.f.lh; la = $x.f.la } }
}
$byId = @{}; foreach ($f in @($histOnly) + $cur) { $byId["$($f.id)"] = $f }
foreach ($w in @($haftalar.Keys)) {
  foreach ($m in $haftalar[$w].m) {
    $f = $byId["$($m.id)"]; if (-not $f) { continue }
    $m.st = $f.st; $m.ts = $f.ts; if ($f.lh -and $f.st -in 'NS', 'TBD') { $m.lh = $f.lh; $m.la = $f.la }
    if ($f.st -in 'FT', 'AET', 'PEN' -and $null -ne $f.fh) { $m.r = if ($f.fh -gt $f.fa) { '1' } elseif ($f.fh -lt $f.fa) { '2' } else { 'X' } }   # 90 dakika sonucu
  }
  if ($haftalar[$w].m.Count) { WriteJson (Join-Path $hafDir "$w.json") $haftalar[$w] }
}
$hafta = @($haftalar.Values | Where-Object { $_.m.Count } | Sort-Object w | Select-Object -Last 10)
$listeId = @{}; foreach ($x in $hafta) { foreach ($m in $x.m) { $listeId["$($m.id)"] = 1 } }

# --- maç ayrıntısı: öncelik haftanın listesi, sonra ligin önemi ---
function DetF($id) { Join-Path $detDir "$id.json" }
function DetAl($f) {
  $r = Api "/fixtures?id=$($f.id)"; if ($null -eq $r -or -not @($r.response).Count) { return }
  $x = $r.response[0]; $puan = @{}
  foreach ($t in @($x.players)) { foreach ($p in @($t.players)) { $q = $p.statistics[0].games.rating; if ($q) { $puan["$($p.player.id)"] = [double]::Parse("$q", [Globalization.CultureInfo]::InvariantCulture) } } }
  function Oyuncu($p) { [pscustomobject][ordered]@{ n = $p.player.name; no = $p.player.number; pos = $p.player.pos; g = $p.player.grid; r = $puan["$($p.player.id)"] } }
  $d = [pscustomobject][ordered]@{
    id = $f.id; at = $nowTs; stAt = $x.fixture.status.short
    ev = @($x.events | ForEach-Object { [pscustomobject][ordered]@{ m = $_.time.elapsed; x = $_.time.extra; t = $_.team.id; k = $_.type; d = $_.detail; p = $_.player.name; a = $_.assist.name; c = $_.comments } })
    xi = @($x.lineups | ForEach-Object { [pscustomobject][ordered]@{ team = $_.team.id; form = $_.formation; tk = $_.coach.name; p = @($_.startXI | ForEach-Object { Oyuncu $_ }); y = @($_.substitutes | ForEach-Object { Oyuncu $_ }) } })
    st = @($x.statistics | ForEach-Object { $o = [ordered]@{ team = $_.team.id }; foreach ($s in $_.statistics) { $o[$s.type] = $s.value }; [pscustomobject]$o })
  }
  WriteJson (DetF $f.id) $d
}
$kuyruk = @()
foreach ($f in $cur) {
  $file = DetF $f.id; $d = if (Test-Path $file) { ReadJson $file } else { $null }
  $neden = $null
  if ($f.st -in 'FT', 'AET', 'PEN') { if (-not $d -or $BITTI -notcontains $d.stAt -or $null -eq $d.ev) { $neden = 'bitti' } }
  elseif ($CANLI -contains $f.st) { if (-not $d -or -not @($d.xi).Count -or $listeId.ContainsKey("$($f.id)")) { $neden = 'canli' } }
  elseif ($f.st -eq 'NS' -and $f.ts -gt $nowTs - 600 -and $f.ts -lt $nowTs + 3900 -and (-not $d -or -not @($d.xi).Count)) { $neden = 'kadro' }
  if (-not $neden) { continue }
  $o = $L[$f.lg].onem; if ($listeId.ContainsKey("$($f.id)")) { $o += 10 }
  if ($neden -eq 'kadro') { $o -= 1.1; if ($o -lt .6) { continue } } elseif ($neden -eq 'canli') { $o -= .7; if ($o -lt .8) { continue } }
  $kuyruk += [pscustomobject]@{ f = $f; o = $o; n = $neden }
}
$hak = if ($DetayLimit -ge 0) { $DetayLimit } else { DetayHakki }
$yapilan = 0
# karşılıklı geçmiş: sadece haftanın listesi için, maç çifti başına bir kez
$h2hN = 0
if ($tam) {
  foreach ($x in $hafta) { foreach ($m in $x.m) {
      if ($m.st -ne 'NS' -or $h2hN -ge [Math]::Min(4, $hak)) { continue }
      $file = Join-Path $h2hDir "$([Math]::Min([int]$m.h.id,[int]$m.a.id))-$([Math]::Max([int]$m.h.id,[int]$m.a.id)).json"
      if (Test-Path $file) { continue }
      $r = Api "/fixtures/headtohead?h2h=$($m.h.id)-$($m.a.id)"; $h2hN++; $yapilan++
      if ($null -eq $r) { continue }
      WriteJson $file @($r.response | Where-Object { $_.fixture.status.short -in 'FT', 'AET', 'PEN' } | Sort-Object { $_.fixture.timestamp } -Descending | Select-Object -First 10 | ForEach-Object { [pscustomobject][ordered]@{ ts = $_.fixture.timestamp; lg = $_.league.name; h = $_.teams.home.name; hi = $_.teams.home.id; a = $_.teams.away.name; ai = $_.teams.away.id; gh = $_.goals.home; ga = $_.goals.away } })
    } }
}
foreach ($x in @($kuyruk | Sort-Object o -Descending)) { if ($yapilan -ge $hak) { break }; DetAl $x.f; $yapilan++ }
Write-Host ("Ayrıntı kuyruğu: {0}, alınan: {1} (hak {2})" -f $kuyruk.Count, $yapilan, $hak)

# --- uygulamanın okuduğu dosya (ayrıntılar ayrı dosyada, maç açılınca yüklenir) ---
# Geçmiş ayrı dosyada (sayfa açılırken bir kez okunur), ana dosya küçük kalır.
$histOut = @($histOnly | Where-Object { $_.ts -gt $nowTs - 28 * 86400 } | ForEach-Object { [pscustomobject][ordered]@{ id = $_.id; ts = $_.ts; st = $_.st; lg = $_.lg; h = $_.h; a = $_.a; gh = $_.gh; ga = $_.ga; hth = $_.hth; hta = $_.hta; fh = $_.fh; fa = $_.fa; lh = $_.lh; la = $_.la; pt = $_.pt } })
WriteJson (Join-Path $out 'gecmis.json') ([pscustomobject][ordered]@{ at = (Get-Date).ToString('s'); hist = $histOut })
$gor = @{}; foreach ($f in @($histOut) + $cur) { $gor["$($f.id)"] = 1 }
$dv = @(Get-ChildItem $detDir -Filter *.json | ForEach-Object { $_.BaseName } | Where-Object { $gor.ContainsKey($_) })
$cikti = [pscustomobject][ordered]@{ at = (Get-Date).ToString('s'); v = 2; fixtures = $cur; inj = $inj; hafta = $hafta; dv = $dv }
WriteJson $vf $cikti
Write-Host ("Bitti: veri.json {0} KB. Bu çalışmada {1} istek; bugün ~{2}/100." -f [Math]::Round((Get-Item $vf).Length / 1KB), $script:used, $script:dayUsed)
if ($script:problems.Count) { Write-Host 'Uyarılar:'; $script:problems | ForEach-Object { Write-Host " - $_" } }
