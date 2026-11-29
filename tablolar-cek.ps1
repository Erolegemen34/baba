# İddaacı Baba - 15 ligin güncel puan durumu ve gol krallığını Wikipedia'dan çeker (veri\tablolar.json).
# Wikipedia içeriği CC BY-SA lisanslıdır; uygulamada "Kaynak: Wikipedia" yazılır.
# Kullanım: powershell -ExecutionPolicy Bypass -File .\tablolar-cek.ps1
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = $PSScriptRoot
$out = Join-Path $root 'veri'
if (-not (Test-Path $out)) { New-Item -ItemType Directory -Path $out | Out-Null }
$utf8 = New-Object Text.UTF8Encoding $false
$headers = @{ 'User-Agent' = 'MacTahminPrototip/0.2 (kisisel proje)' }

$now = Get-Date
$y = if ($now.Month -ge 7) { $now.Year } else { $now.Year - 1 }
$season = "$y" + [char]0x2013 + ("$($y + 1)").Substring(2)   # örn. 2026–27

$PAGES = [ordered]@{
  tr = 'Süper Lig'; en = 'Premier League'; es = 'La Liga'; it = 'Serie A'; de = 'Bundesliga'; fr = 'Ligue 1'
  nl = 'Eredivisie'; pt = 'Primeira Liga'; ec = 'EFL Championship'; be = 'Belgian Pro League'; sc = 'Scottish Premiership'
  at = 'Austrian Football Bundesliga'; ch = 'Swiss Super League'; gr = 'Super League Greece'; dk = 'Danish Superliga'
  tr2 = 'TFF 1. Lig'; e1 = 'EFL League One'; e2 = 'EFL League Two'; es2 = 'Segunda División'; it2 = 'Serie B'; de2 = '2. Bundesliga'; fr2 = 'Ligue 2'
  ucl = 'UEFA Champions League league phase'; uel = 'UEFA Europa League league phase'; uecl = 'UEFA Conference League league phase'
}

function Wiki([string]$query) {
  Start-Sleep -Seconds 3
  $uri = "https://en.wikipedia.org/w/api.php?format=json&redirects=1&maxlag=5&" + $query
  for ($i = 0; $i -lt 4; $i++) {
    try { return Invoke-RestMethod -Headers $headers -Uri $uri }
    catch { if ($i -eq 3) { throw }; Write-Host '  Wikipedia yavaşla dedi, 30 sn bekleniyor...'; Start-Sleep -Seconds 30 }
  }
}
# Sayfanın tamamı tek istekle alınır; istenen başlığın altındaki ilk tablo kesilip çıkarılır.
function PageHtml([string]$page) {
  $p = Wiki ("action=parse&prop=text&page=" + [uri]::EscapeDataString($page))
  if ($p.error) { return $null }
  return $p.parse.text.'*'
}
function Section([string]$html, [string]$idPattern) {
  $m = [regex]::Match($html, '<h[234][^>]*id="(' + $idPattern + ')"')
  if (-not $m.Success) { return $null }
  $rest = $html.Substring($m.Index + $m.Length)
  $next = [regex]::Match($rest, '<div class="mw-heading mw-heading[23]')
  if ($next.Success -and $rest.Substring(0, $next.Index) -notmatch 'wikitable') {
    $next = [regex]::Match($rest.Substring($next.Index + 10), '<div class="mw-heading mw-heading[23]')
  }
  return $rest
}
function Temizle([string]$s) {   # 'Clean' PowerShell 7'de ayrılmış kelime
  $s = [regex]::Replace($s, '(?s)<sup[^>]*>.*?</sup>', '')
  $s = [regex]::Replace($s, '(?s)<style[^>]*>.*?</style>', '')
  $s = [regex]::Replace($s, '<[^>]+>', ' ')
  $s = [System.Net.WebUtility]::HtmlDecode($s)
  return ([regex]::Replace($s, '\s+', ' ')).Trim()
}
function Num([string]$s) { $s = $s -replace [char]0x2212, '-' -replace '[^\d\-+]', ''; if ($s -match '^[+-]?\d+$') { [int]$s } else { $null } }
function TableRows([string]$html) {
  $tbl = [regex]::Match($html, '(?s)<table[^>]*class="[^"]*wikitable[^"]*"[^>]*>.*?</table>').Value
  $rows = @()
  foreach ($tr in [regex]::Matches($tbl, '(?s)<tr[^>]*>(.*?)</tr>')) {
    $cells = @([regex]::Matches($tr.Groups[1].Value, '(?s)<t[hd][^>]*>(.*?)</t[hd]>') | ForEach-Object { Temizle $_.Groups[1].Value })
    $rows += ,$cells
  }
  return ,$rows
}
function SectionHtml([string]$page, [string]$pattern) {
  $s = Wiki ("action=parse&prop=sections&page=" + [uri]::EscapeDataString($page))
  if ($s.error) { return $null }
  $sec = $s.parse.sections | Where-Object { $_.line -match $pattern } | Select-Object -First 1
  if (-not $sec) { return $null }
  $p = Wiki ("action=parse&prop=text&section=$($sec.index)&page=" + [uri]::EscapeDataString($page))
  return $p.parse.text.'*'
}

$eskiF = Join-Path $out 'tablolar.json'
$eskiT = if (Test-Path $eskiF) { try { [IO.File]::ReadAllText($eskiF, $utf8) | ConvertFrom-Json } catch { $null } } else { $null }
$result = [ordered]@{}
foreach ($code in $PAGES.Keys) {
  $page = "$season " + $PAGES[$code]
  $entry = [ordered]@{ page = $page; rows = @(); scorers = @() }
  try {
    $full = PageHtml $page
    $html = if ($full) { Section $full '(League_table|League_phase_table|Regular_season|Standings|Table)' } else { $null }
    if ($html) {
      foreach ($c in (TableRows $html)) {
        if ($c.Count -lt 10) { continue }
        $pos = Num $c[0]; $pld = Num $c[2]
        if ($pos -eq $null -or $pld -eq $null) { continue }
        $team = ($c[1] -replace '\s*\((C|R|Q|E|O|T|X|A|P|[A-Z](, ?[A-Z])*)\)\s*$', '').Trim()
        $entry.rows += [pscustomobject]@{ r = $pos; n = $team; o = $pld; g = (Num $c[3]); b = (Num $c[4]); m = (Num $c[5]); a = (Num $c[6]); y = (Num $c[7]); p = (Num $c[9]) }
      }
    }
    $html = if ($full) { Section $full '(Top_scorers|Top_goalscorers|Goalscorers|Top_goal_scorers)' } else { $null }
    if ($html) {
      $lastG = $null; $lastR = $null
      foreach ($c in (TableRows $html)) {
        if ($c.Count -lt 2) { continue }
        $g = Num $c[-1]
        if ($g -ne $null) { $lastG = $g; $player = $c[-3]; $club = $c[-2] } else { $g = $lastG; $player = $c[-2]; $club = $c[-1] }
        if ($c.Count -ge 4 -and (Num $c[0]) -ne $null) { $lastR = Num $c[0] }
        if ($g -eq $null -or -not $player -or $player -match '^(Player|Rank)$') { continue }
        $entry.scorers += [pscustomobject]@{ r = $lastR; n = $player; t = $club; g = $g }
        if ($entry.scorers.Count -ge 15) { break }
      }
    }
  } catch { Write-Warning "$page -> $($_.Exception.Message)" }
  Write-Host ("{0,-3} {1}: {2} takım, {3} golcü" -f $code, $page, $entry.rows.Count, $entry.scorers.Count)
  # alınamayan bölüm eskisini silmesin (aynı sezonsa)
  if ($eskiT -and $eskiT.season -eq $season -and $eskiT.leagues.$code) { if (-not @($entry.rows).Count) { $entry.rows = @($eskiT.leagues.$code.rows) }; if (-not @($entry.scorers).Count) { $entry.scorers = @($eskiT.leagues.$code.scorers) } }
  $result[$code] = [pscustomobject]$entry
}
$obj = [pscustomobject]@{ at = (Get-Date).ToString('s'); season = $season; leagues = [pscustomobject]$result }
[IO.File]::WriteAllText((Join-Path $out 'tablolar.json'), (ConvertTo-Json -InputObject $obj -Depth 10 -Compress), $utf8)
Write-Host 'Bitti: veri\tablolar.json'
