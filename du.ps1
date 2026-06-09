<#
.SYNOPSIS
  Prints a recursive disk-usage report for the current folder by default.

.DESCRIPTION
  Scans the folders under Root up to $MaxDepth, prints a human-readable report,
  and optionally writes a machine-readable JSON report beside it.

  If Root is omitted, the script scans the directory where the command is run.
  This is independent from where the .ps1 file is stored.

  Folder sizes are recursive. A parent folder size includes all files inside
  its child folders, so child sizes are not meant to be summed manually.

.PARAMETER Root
  Optional root folder to scan. Defaults to the current working directory.

.PARAMETER OutFile
  Text report path. Defaults to target\du-report.txt. Pass an empty string to
  print to the console only and suppress all file output.

.PARAMETER JsonOutFile
  JSON report path. Defaults to the same path as OutFile with a .json extension.

.EXAMPLE
  .\du.ps1

  Scans the current working directory; writes target\du-report.txt and
  target\du-report.json (target\ is created automatically).

.EXAMPLE
  .\du.ps1 -OutFile ""

  Scans the current working directory and prints to the console only.

.EXAMPLE
  .\du.ps1 -Root C:\Temp

  Scans C:\Temp and writes the report files relative to the current directory.

.EXAMPLE
  .\du.ps1 -Root C:\Temp -OutFile .\reports\temp.txt

  Writes the report to an explicit path; JSON goes to .\reports\temp.json.

.NOTES
  Edit $MaxDepth and $Top below to change how much detail gets shown.
#>

param(
  [string]$Root = (Get-Location).ProviderPath,
  [int]$MaxDepth = 2,
  [int]$Top = 10,
  [string]$OutFile = "target\du-report.txt",
  [string]$JsonOutFile,
  [string]$HtmlOutFile = "target\du-report.html"
)

$script:OutFile = $OutFile
if (-not $JsonOutFile -and $OutFile) {
  $JsonOutFile = [System.IO.Path]::ChangeExtension($OutFile, ".json")
}

$TreePipe = [char]0x2502
$TreeBranch = [char]0x251C
$TreeDash = [char]0x2500
$TreeLast = [char]0x2514

function Write-Line {
  param([string]$Line)

  $Line

  if ($script:OutFile) {
    $Line | Out-File -LiteralPath $script:OutFile -Append -Encoding utf8
  }
}

function Format-Size {
  param([long]$Bytes)

  if ($Bytes -ge 1GB) { "{0:N1} GB" -f ($Bytes / 1GB) }
  elseif ($Bytes -ge 1MB) { "{0:N0} MB" -f ($Bytes / 1MB) }
  elseif ($Bytes -ge 1KB) { "{0:N0} KB" -f ($Bytes / 1KB) }
  else { "$Bytes B" }
}

function Format-Duration {
  param([timespan]$Duration)

  if ($Duration.TotalHours -ge 1) {
    "{0}h {1:mm\:ss}" -f [int]$Duration.TotalHours, $Duration
  }
  else {
    "{0:mm\:ss}" -f $Duration
  }
}

function Get-ChildDirs {
  param([string]$Path)

  @(
    Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.PSIsContainer }
  )
}

function Get-AllDirs {
  param([string]$Path, [int]$Depth, [int]$MaxDepth)

  if ($Depth -gt $MaxDepth) { return }

  $dirs = Get-ChildDirs $Path
  foreach ($dir in $dirs) {
    $dir.FullName
    Get-AllDirs -Path $dir.FullName -Depth ($Depth + 1) -MaxDepth $MaxDepth
  }
}

function Get-DirSize {
  param([string]$Path)

  $sum = 0
  Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue |
  Where-Object { -not $_.PSIsContainer } |
  ForEach-Object { $sum += $_.Length }

  $sum
}

function Get-RelativePath {
  param(
    [string]$Path,
    [string]$BasePath
  )

  $base = $BasePath.TrimEnd('\')
  if ($Path.StartsWith($base, [System.StringComparison]::OrdinalIgnoreCase)) {
    return $Path.Substring($base.Length).TrimStart('\')
  }

  $Path
}

function Write-ScanProgress {
  param(
    [string]$CurrentDir,
    [int]$Scanned,
    [int]$Total,
    [timespan]$Elapsed
  )

  $barWidth = 22
  $pct = if ($Total -gt 0) { [int]($Scanned / $Total * 100) } else { 0 }
  $filled = [int]($pct / 100 * $barWidth)
  $bar = ([string][char]0x2588 * $filled) + ([string][char]0x2591 * ($barWidth - $filled))

  $elapsedStr = Format-Duration $Elapsed
  $etaStr = if ($Scanned -gt 0 -and $Total -gt $Scanned) {
    $remaining = [timespan]::FromSeconds($Elapsed.TotalSeconds / $Scanned * ($Total - $Scanned))
    "~" + (Format-Duration $remaining)
  }
  else { "      " }

  $nameMaxLen = 50
  $shortDir = if ($CurrentDir.Length -gt $nameMaxLen) {
    "..." + $CurrentDir.Substring($CurrentDir.Length - ($nameMaxLen - 3))
  }
  else { $CurrentDir }

  $line = "[{0}] {1,3}%  {2}/{3}  {4} elapsed  ETA {5}  {6}" -f `
    $bar, $pct, $Scanned, $Total, $elapsedStr, $etaStr, $shortDir

  Write-Host ("`r" + $line.PadRight(130)) -NoNewline -ForegroundColor Cyan
}

function Add-DirSizeTree {
  param(
    [string]$Path,
    [int]$Depth,
    [int]$MaxDepth
  )

  if ($Depth -gt $MaxDepth) {
    return
  }

  $dirs = Get-ChildDirs $Path

  foreach ($dir in $dirs) {
    $script:ScannedCount++
    Write-ScanProgress `
      -CurrentDir $dir.FullName `
      -Scanned    $script:ScannedCount `
      -Total      $script:TotalDirs `
      -Elapsed    $script:Stopwatch.Elapsed

    $size = Get-DirSize $dir.FullName

    $script:Results += [PSCustomObject]@{
      SizeBytes = $size
      Size      = Format-Size $size
      Depth     = $Depth
      Name      = $dir.Name
      Path      = $dir.FullName
      Parent    = $Path
      Relative  = Get-RelativePath -Path $dir.FullName -BasePath $script:RootPath
    }

    Add-DirSizeTree -Path $dir.FullName -Depth ($Depth + 1) -MaxDepth $MaxDepth
  }
}

function Show-Tree {
  param(
    [string]$ParentPath,
    [string]$Prefix
  )

  $children = @(
    $script:Results |
    Where-Object { $_.Parent -eq $ParentPath } |
    Sort-Object SizeBytes -Descending
  )

  for ($i = 0; $i -lt $children.Count; $i++) {
    $child = $children[$i]
    $isLast = ($i -eq ($children.Count - 1))
    $branch = if ($isLast) { $script:TreeLast } else { $script:TreeBranch }
    $nextPrefix = if ($isLast) { "$Prefix   " } else { "$Prefix$($script:TreePipe)  " }

    Write-Line ("{0}{1}{2} {3,10}  {4}" -f $Prefix, $branch, $script:TreeDash, $child.Size, $child.Name)
    Show-Tree -ParentPath $child.Path -Prefix $nextPrefix
  }
}

function New-ReportPayload {
  param(
    [object[]]$Folders,
    [long]$RootSize,
    [object]$Largest,
    [long]$ScanDurationMs
  )

  $largestFolder = $null
  if ($Largest) {
    $largestFolder = [ordered]@{
      path         = $Largest.Path
      relativePath = $Largest.Relative
      depth        = $Largest.Depth
      sizeBytes    = $Largest.SizeBytes
      size         = $Largest.Size
    }
  }

  [ordered]@{
    schema         = "win-du-report.v1"
    generatedAt    = (Get-Date).ToString("o")
    root           = $script:RootPath
    maxDepth       = $script:MaxDepth
    scanDurationMs = $ScanDurationMs
    summary        = [ordered]@{
      folderCount   = $Folders.Count
      rootSizeBytes = $RootSize
      rootSize      = Format-Size $RootSize
      largestFolder = $largestFolder
    }
    folders        = @(
      $Folders |
      Sort-Object SizeBytes -Descending |
      ForEach-Object {
        [ordered]@{
          path         = $_.Path
          relativePath = $_.Relative
          name         = $_.Name
          depth        = $_.Depth
          parentPath   = $_.Parent
          sizeBytes    = $_.SizeBytes
          size         = $_.Size
        }
      }
    )
  }
}

function Write-JsonFile {
  param([string]$Json, [string]$Path)

  if (-not $Path) { return }

  $resolvedPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
  $encoding = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($resolvedPath, $Json, $encoding)
}

function Write-HtmlFile {
  param([string]$Json, [string]$Path)

  if (-not $Path) { return }

  $templatePath = Join-Path $PSScriptRoot "index.html"
  if (-not (Test-Path $templatePath)) {
    Write-Warning "index.html not found next to du.ps1 - skipping HTML output."
    return
  }

  $encoding = New-Object System.Text.UTF8Encoding($false)
  $html     = [System.IO.File]::ReadAllText($templatePath)
  $html     = [regex]::new('(?s)// @win-du:autoload-start.*?// @win-du:autoload-end').Replace($html, "render($Json);")

  $resolvedPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
  $dir = Split-Path -Parent $resolvedPath
  if ($dir -and -not (Test-Path $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
  }
  [System.IO.File]::WriteAllText($resolvedPath, $html, $encoding)
}

# ---------------------------------------------------------------------------

$script:Results = @()
$script:ScannedCount = 0
$script:TotalDirs = 0
$script:RootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$script:MaxDepth = $MaxDepth

if ($OutFile) {
  $outDir = Split-Path -Parent $OutFile
  if ($outDir -and -not (Test-Path $outDir)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
  }
  "" | Out-File -LiteralPath $OutFile -Encoding utf8
}

# Phase 1 - fast directory enumeration (no size calc)
Write-Host "Enumerating folders..." -ForegroundColor DarkCyan -NoNewline
$script:TotalDirs = @(Get-AllDirs -Path $script:RootPath -Depth 1 -MaxDepth $MaxDepth).Count
Write-Host ("  {0} folders found" -f $script:TotalDirs) -ForegroundColor Cyan

# Phase 2 - scan sizes with live progress
$script:Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
Add-DirSizeTree -Path $script:RootPath -Depth 1 -MaxDepth $MaxDepth
$script:Stopwatch.Stop()
$scanDuration = $script:Stopwatch.Elapsed

# Clear progress line
Write-Host ("`r" + (' ' * 130) + "`r") -NoNewline
Write-Host ("  Scanned {0} folders in {1}" -f $script:ScannedCount, (Format-Duration $scanDuration)) -ForegroundColor Green
Write-Host ""

$rootSize = Get-DirSize $script:RootPath
$largest = $Results | Sort-Object SizeBytes -Descending | Select-Object -First 1
$generatedAt = Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"

Write-Line "Disk Usage Report"
Write-Line "================="
Write-Line "Generated      : $generatedAt"
Write-Line "Root           : $($script:RootPath)"
Write-Line "Max depth      : $MaxDepth"
Write-Line "Folders listed : $($Results.Count)"
Write-Line "Root size      : $(Format-Size $rootSize)"
Write-Line "Scan duration  : $(Format-Duration $scanDuration)"
if ($JsonOutFile) {
  Write-Line "JSON output    : $JsonOutFile"
}
if ($HtmlOutFile) {
  Write-Line "HTML output    : $HtmlOutFile"
}
Write-Line "Note           : Folder sizes are recursive; child folders are included in parent sizes."

if ($Results.Count -eq 0) {
  Write-Line ""
  Write-Line "No folders found."
}
else {
  Write-Line ""
  Write-Line "Tree"
  Write-Line "----"
  Write-Line ("{0,10}  {1}" -f (Format-Size $rootSize), $script:RootPath)
  Show-Tree -ParentPath $script:RootPath -Prefix ""

  Write-Line ""
  Write-Line "Top $Top Largest Folders"
  Write-Line "-----------------------"
  Write-Line ("{0,4}  {1,10}  {2,5}  {3}" -f "Rank", "Size", "Depth", "Relative path")
  Write-Line ("{0,4}  {1,10}  {2,5}  {3}" -f "----", "----------", "-----", "-------------")

  $rank = 1
  $Results |
  Sort-Object SizeBytes -Descending |
  Select-Object -First $Top |
  ForEach-Object {
    Write-Line ("{0,4}  {1,10}  {2,5}  {3}" -f $rank, $_.Size, $_.Depth, $_.Relative)
    $rank++
  }
}

$payload = New-ReportPayload `
  -Folders        $Results `
  -RootSize       $rootSize `
  -Largest        $largest `
  -ScanDurationMs $script:Stopwatch.ElapsedMilliseconds

$jsonStr = $payload | ConvertTo-Json -Depth 8

Write-JsonFile -Json $jsonStr -Path $JsonOutFile
Write-HtmlFile -Json $jsonStr -Path $HtmlOutFile
