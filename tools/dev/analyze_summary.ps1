# Ringkasan flutter analyze: jumlah per jenis + daftar error/warning (abaikan info material.dart).
# Pemakaian (dari folder repo): & .\tools\dev\analyze_summary.ps1
$app = Join-Path $PSScriptRoot '..\..\app'
Push-Location $app
try {
  $out = & 'D:\flutter\bin\flutter.bat' analyze --no-fatal-infos 2>&1 | Out-String
  $lines = $out -split "`n"
  $issues = $lines | Where-Object { $_ -match '^\s*(error|warning|info) - ' }
  "error   : " + ($issues | Where-Object { $_ -match '^\s*error' }).Count
  "warning : " + ($issues | Where-Object { $_ -match '^\s*warning' }).Count
  "info    : " + ($issues | Where-Object { $_ -match '^\s*info' }).Count
  $joined = ($out -replace "`r?`n\s{6,}", ' ') -split "`n"
  $joined | Where-Object { $_ -match '^\s*(error|warning) - ' -or ($_ -match '^\s*info - ' -and $_ -notmatch 'material_ui') } | ForEach-Object { $_.Trim() }
} finally { Pop-Location }
