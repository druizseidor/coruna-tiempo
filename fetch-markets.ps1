# Descarga cotizaciones de Yahoo Finance y genera markets.json para la web.
param([string]$OutFile = "markets.json")

$ErrorActionPreference = "Stop"

$symbols = @(
  @{ id = "sp500";  name = "S&P 500";    symbol = "^GSPC" },
  @{ id = "msci";   name = "MSCI World"; symbol = "^990100-USD-STRD" },
  @{ id = "eurusd"; name = "EUR/USD";    symbol = "EURUSD=X" }
)
$periods = @(7, 30, 365)

function Get-RefClose($series, [datetime]$date) {
  $ref = $null
  foreach ($p in $series) { if ($p.date -le $date) { $ref = $p } else { break } }
  $ref
}

function Get-Change($price, $ref) {
  if (-not $ref) { return $null }
  [ordered]@{
    date  = $ref.date.ToString("yyyy-MM-dd")
    value = [math]::Round($ref.close, 4)
    pct   = [math]::Round(($price / $ref.close - 1) * 100, 2)
  }
}

$items = foreach ($s in $symbols) {
  $url = "https://query1.finance.yahoo.com/v8/finance/chart/$([uri]::EscapeDataString($s.symbol))?range=2y&interval=1d"
  $res = (Invoke-RestMethod $url -Headers @{ "User-Agent" = "Mozilla/5.0" }).chart.result[0]
  $meta = $res.meta
  $offset = [int]$meta.gmtoffset
  $closes = $res.indicators.quote[0].close

  $series = for ($i = 0; $i -lt $res.timestamp.Count; $i++) {
    if ($null -eq $closes[$i]) { continue }
    [pscustomobject]@{
      date  = [DateTimeOffset]::FromUnixTimeSeconds([long]$res.timestamp[$i] + $offset).UtcDateTime.Date
      close = [double]$closes[$i]
    }
  }
  $series = @($series | Sort-Object date)

  $price = [double]$meta.regularMarketPrice
  $marketTime = [DateTimeOffset]::FromUnixTimeSeconds([long]$meta.regularMarketTime)
  $marketDate = $marketTime.AddSeconds($offset).UtcDateTime.Date

  $changes = [ordered]@{ d1 = Get-Change $price (Get-RefClose $series $marketDate.AddDays(-1)) }
  foreach ($n in $periods) { $changes["d$n"] = Get-Change $price (Get-RefClose $series $marketDate.AddDays(-$n)) }

  [ordered]@{
    id       = $s.id
    name     = $s.name
    price    = [math]::Round($price, 4)
    currency = if ($meta.currency) { $meta.currency } else { "USD" }
    time     = $marketTime.UtcDateTime.ToString("yyyy-MM-ddTHH:mm:ssZ")
    changes  = $changes
  }
}

$data = [ordered]@{
  updated = [DateTime]::UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ")
  items   = @($items)
}
$json = $data | ConvertTo-Json -Depth 6
[IO.File]::WriteAllText((Join-Path (Get-Location) $OutFile), $json, (New-Object Text.UTF8Encoding $false))
Write-Output $json
