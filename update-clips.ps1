# Reads the REC Drive folder and rewrites the CLIPS list in index.html.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$folders = @(
  @{ Name = 'Rec';  Id = '1AWneIw43GasU8HpbgDAj1GsgK7EJIkHn' }
)
$path = Join-Path $PSScriptRoot 'index.html'
$page = [IO.File]::ReadAllText($path)
# Sizes already in the page are reused, so only new clips are looked up.
$sizes = @{}
foreach ($m in [regex]::Matches($page, 'id: "([\w-]+)".*?size: "([^"]+)"')) { $sizes[$m.Groups[1].Value] = $m.Groups[2].Value }
$lines = @()
foreach ($f in $folders) {
  $client = Invoke-WebRequest -UseBasicParsing -TimeoutSec 25 -Uri "https://drive.google.com/embeddedfolderview?id=$($f.Id)"
  $html = [Text.Encoding]::UTF8.GetString($client.RawContentStream.ToArray())
  if ($html -notmatch "<title>$($f.Name)</title>") { throw "Cannot read folder $($f.Name). Check that it is still shared." }
  $found = [regex]::Matches($html, '(?s)id="entry-([\w-]+)".*?flip-entry-title">([^<]*)<')
  $n = 0
  foreach ($m in $found) {
    $name = [Net.WebUtility]::HtmlDecode($m.Groups[2].Value)
    if ($name -notmatch '\.(mp4|mov|mkv|webm|avi|m4v)$') { continue }
    $title = ConvertTo-Json ($name -replace '\.\w+$', '')
    $id = $m.Groups[1].Value
    if (-not $sizes[$id]) {
      # Large files answer with a small notice page that states the size. HEAD-check first so a small file is not downloaded.
      try {
        $url = "https://drive.usercontent.google.com/download?id=$id&export=download"
        $head = Invoke-WebRequest -UseBasicParsing -TimeoutSec 15 -Method Head -Uri $url
        if ("$($head.Headers['Content-Type'])" -like 'text/html*') {
          $info = (Invoke-WebRequest -UseBasicParsing -TimeoutSec 15 -Uri $url).Content
          if ($info -match '\(([\d.]+)([KMG])\)</span>') { $sizes[$id] = "$($Matches[1]) $($Matches[2])B" }
        } elseif ($head.Headers['Content-Length']) {
          $sizes[$id] = "$([math]::Max(1, [math]::Round([long]$head.Headers['Content-Length'] / 1MB))) MB"
        }
      } catch { Write-Host "Size unknown: $name" }
    }
    $lines += '  { id: "' + $id + '", title: ' + $title + ', size: "' + $sizes[$id] + '" },'
    $n++
  }
  Write-Host "$($f.Name): $n clips"
}
if (-not $lines.Count) { throw 'No clips found. index.html was not changed.' }
$rx = [regex]'(?s)let CLIPS = \[.*?\r?\n\];'
if (-not $rx.IsMatch($page)) { throw 'CLIPS list not found in index.html.' }
$block = "let CLIPS = [`n" + ($lines -join "`n") + "`n];"
$page = $rx.Replace($page, [Text.RegularExpressions.MatchEvaluator]{ param($m) $block }, 1)
[IO.File]::WriteAllText($path, $page, (New-Object Text.UTF8Encoding $false))
Write-Host 'index.html updated.'
