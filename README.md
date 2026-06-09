# win-du

![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-blue?logo=powershell&logoColor=white)
![Platform](https://img.shields.io/badge/platform-Windows-informational?logo=windows)
![License](https://img.shields.io/badge/license-MIT-green)

Recursive disk-usage scanner for Windows. Run one script, get a text report, a JSON data file, and a self-contained interactive HTML viewer.

## Preview

![win-du HTML viewer](assets/screenshot.png)

The HTML viewer shows folder sizes as a collapsible tree with proportional bars, summary cards, search, and sort — all embedded in a single file with no server or dependencies required.

## Requirements

PowerShell 5.1+ (built into Windows 10/11).

## Quick start

```powershell
.\du.ps1
```

Scans the current directory and writes to `target\`:

| File             | Description                                             |
| ---------------- | ------------------------------------------------------- |
| `du-report.txt`  | Human-readable tree + top-N list                        |
| `du-report.json` | Machine-readable data (`win-du-report.v1`)              |
| `du-report.html` | Self-contained interactive viewer — open in any browser |

`target\` is created automatically and is gitignored.

## Parameters

| Parameter      | Default                 | Description                                             |
| -------------- | ----------------------- | ------------------------------------------------------- |
| `-Root`        | current directory       | Folder to scan                                          |
| `-MaxDepth`    | `2`                     | How many levels deep to scan                            |
| `-Top`         | `10`                    | Number of folders in the top-N list                     |
| `-OutFile`     | `target\du-report.txt`  | Text report path. Pass `""` to suppress all file output |
| `-JsonOutFile` | derived from `-OutFile` | JSON report path                                        |
| `-HtmlOutFile` | `target\du-report.html` | HTML viewer path. Pass `""` to skip                     |

## Examples

```powershell
# Scan a specific folder
.\du.ps1 -Root C:\Users

# Deeper scan, more folders in the top list
.\du.ps1 -Root C:\Users -MaxDepth 4 -Top 20

# Console only, no files written
.\du.ps1 -OutFile "" -HtmlOutFile ""

# Custom output paths
.\du.ps1 -Root C:\Temp -OutFile .\reports\temp.txt -HtmlOutFile .\reports\temp.html
```

## How it works

1. **Enumerate** — lists all folders under `-Root` up to `-MaxDepth` without reading file sizes yet
2. **Scan** — measures each folder's recursive size with a live progress bar and ETA
3. **Report** — writes the text tree, JSON data, and standalone HTML viewer to `target\`

Folder sizes are **recursive**: a parent's size includes everything inside its children, so child sizes are not meant to be summed manually.
