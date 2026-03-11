<#
.SYNOPSIS
    Claude Desktop RTL Fix - Code Panel Enhancement
.DESCRIPTION
    Improves RTL CSS in mainView.js for the Code panel.
    Changes: cssOrigin "author" -> "user", adds !important, broader selectors.
    Must run as Administrator. Requires Node.js (for npx asar).
    Will stop Claude, apply fix, restart.
#>

$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin) {
    Write-Host "Requesting Administrator privileges..." -ForegroundColor Yellow
    Start-Process -FilePath PowerShell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
    Exit
}

$ErrorActionPreference = "Stop"

function Compute-AsarHash($path) {
    $fs = [System.IO.File]::OpenRead($path)
    $br = New-Object System.IO.BinaryReader($fs)
    $fs.Seek(12, [System.IO.SeekOrigin]::Begin) | Out-Null
    $jsonSize = $br.ReadUInt32()
    $jsonBytes = $br.ReadBytes($jsonSize)
    $fs.Close()
    $jsonStr = [System.Text.Encoding]::UTF8.GetString($jsonBytes)
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    $hashBytes = $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($jsonStr))
    return [BitConverter]::ToString($hashBytes).Replace("-", "").ToLower()
}

function Find-Bytes([byte[]]$Haystack, [byte[]]$Needle, [int]$StartIndex = 0) {
    if ($Needle.Length -eq 0 -or $Haystack.Length -lt $Needle.Length) { return -1 }
    for ($i = $StartIndex; $i -le ($Haystack.Length - $Needle.Length); $i++) {
        $match = $true
        for ($j = 0; $j -lt $Needle.Length; $j++) {
            if ($Haystack[$i + $j] -ne $Needle[$j]) { $match = $false; break }
        }
        if ($match) { return $i }
    }
    return -1
}

# The improved RTL CSS block
$IMPROVED_RTL_CSS = @'
/* Hebrew RTL Fix v2 - Code Panel Support */

/* All text elements: let Unicode Bidi Algorithm decide direction */
p, li, h1, h2, h3, h4, h5, h6, div, span, td, th,
blockquote, summary, label, dt, dd, article, section,
aside, main, nav, header, footer, figcaption, caption,
.prose, .prose *, .font-claude-message, .whitespace-pre-wrap,
.markdown-content, .message-content,
[class*="message"], [class*="content"], [class*="text"],
[role="document"], [role="article"], [role="main"], [role="dialog"] {
  unicode-bidi: plaintext !important;
  direction: auto !important;
}

/* Code blocks: ALWAYS LTR */
pre, code, .code-block, [class*="code-block"], .font-mono,
[data-language], .hljs, .shiki, [class*="highlight"],
.cm-editor, .cm-content, .cm-line, kbd, samp, var, tt {
  unicode-bidi: embed !important;
  direction: ltr !important;
  text-align: left !important;
}

/* Inline code within RTL text */
:not(pre) > code {
  unicode-bidi: isolate !important;
  direction: ltr !important;
}

/* Input areas: auto-detect direction */
textarea, [contenteditable], [role="textbox"],
input[type="text"], input[type="search"] {
  unicode-bidi: plaintext !important;
}
'@

Write-Host "`n===== Claude RTL Code Panel Fix =====" -ForegroundColor Cyan

# Find Claude
$pkg = Get-AppxPackage | Where-Object { $_.Name -like '*Claude*' -and $_.InstallLocation -like '*WindowsApps*' } | Select-Object -First 1
if (-not $pkg) { throw "Claude not found." }
$ClaudeDir = $pkg.InstallLocation
$AppDir = Join-Path $ClaudeDir "app"
$ResourcesDir = Join-Path $AppDir "resources"
$AsarPath = Join-Path $ResourcesDir "app.asar"
$ExePath = Join-Path $AppDir "claude.exe"
$TmpDir = Join-Path ([System.IO.Path]::GetTempPath()) "claude_rtl_fix_tmp"

Write-Host "  Found: $ClaudeDir" -ForegroundColor Green

# Check npx
Try { $null = cmd.exe /c "npx --yes asar --version 2>&1"; if ($LASTEXITCODE -ne 0) { throw "x" } }
Catch { throw "Node.js required. Install from nodejs.org" }

# Get old hash BEFORE stopping Claude
$OldHash = Compute-AsarHash $AsarPath
Write-Host "  Old hash: $OldHash" -ForegroundColor Gray

# Stop Claude
Write-Host "`n  Stopping Claude..." -ForegroundColor Yellow
$wmiSvc = Get-WmiObject Win32_Service | Where-Object { $_.PathName -match "cowork-svc" }
if ($wmiSvc) { Stop-Service -Name $wmiSvc.Name -Force -ErrorAction SilentlyContinue }
foreach ($p in @("claude", "cowork-svc")) { Stop-Process -Name $p -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 3
Write-Host "  Claude stopped." -ForegroundColor Green

# Permissions
cmd.exe /c "takeown /F `"$AppDir`" /R /D Y >nul 2>&1"
cmd.exe /c "icacls `"$AppDir`" /grant Administrators:F /T /Q >nul 2>&1"
cmd.exe /c "takeown /F `"$ResourcesDir`" /R /D Y >nul 2>&1"
cmd.exe /c "icacls `"$ResourcesDir`" /grant Administrators:F /T /Q >nul 2>&1"

# Extract
Write-Host "  Extracting asar..." -ForegroundColor Cyan
if (Test-Path $TmpDir) { Remove-Item $TmpDir -Recurse -Force }
cmd.exe /c "npx --yes asar extract `"$AsarPath`" `"$TmpDir`""

# Modify mainView.js
Write-Host "  Patching mainView.js..." -ForegroundColor Cyan
$MvPath = Join-Path $TmpDir ".vite\build\mainView.js"
$content = [System.IO.File]::ReadAllText($MvPath, [System.Text.Encoding]::UTF8)

# Strategy: find the sourceMappingURL and insert our CSS block before it
# First remove any existing RTL CSS block
if ($content.Contains("Hebrew RTL Fix")) {
    # Remove old block: from 's.webFrame.insertCSS(`' (the RTL one) to the closing ');'
    $startMarker = 's.webFrame.insertCSS(`'
    $rtlComment = '/* Hebrew RTL Fix'

    # Find the insertCSS that contains our RTL comment
    $searchFrom = 0
    while ($true) {
        $cssStart = $content.IndexOf($startMarker, $searchFrom)
        if ($cssStart -eq -1) { break }

        # Check if this insertCSS contains our RTL comment
        $blockEnd = $content.IndexOf("});", $cssStart)
        if ($blockEnd -eq -1) { $searchFrom = $cssStart + 1; continue }

        $block = $content.Substring($cssStart, $blockEnd + 3 - $cssStart)
        if ($block.Contains("Hebrew RTL Fix")) {
            # Remove this block (including the newline before it)
            $removeStart = $cssStart
            if ($removeStart -gt 0 -and $content[$removeStart - 1] -eq "`n") { $removeStart-- }
            $content = $content.Remove($removeStart, $blockEnd + 3 - $removeStart)
            Write-Host "  Removed old RTL CSS block." -ForegroundColor Gray
            break
        }
        $searchFrom = $cssStart + 1
    }
}

# Insert new RTL CSS before sourceMappingURL
$sourceMapComment = "//# sourceMappingURL=mainView.js.map"
$newCssBlock = "s.webFrame.insertCSS(``" + "`n" + $IMPROVED_RTL_CSS + "`n" + "``" + ',{cssOrigin:"user"});'

if ($content.Contains($sourceMapComment)) {
    $content = $content.Replace($sourceMapComment, "$newCssBlock`n$sourceMapComment")
    Write-Host "  Inserted improved RTL CSS (user-origin, !important)." -ForegroundColor Green
} else {
    $content += "`n$newCssBlock"
    Write-Host "  Appended RTL CSS at end of file." -ForegroundColor Yellow
}

[System.IO.File]::WriteAllText($MvPath, $content, [System.Text.Encoding]::UTF8)

# Repack
Write-Host "  Repacking asar..." -ForegroundColor Cyan
$NewAsar = "$AsarPath.new"
cmd.exe /c "npx --yes asar pack `"$TmpDir`" `"$NewAsar`""
$NewHash = Compute-AsarHash $NewAsar
Write-Host "  New hash: $NewHash" -ForegroundColor Gray
Move-Item -Path $NewAsar -Destination $AsarPath -Force

# Hash sync in claude.exe
Write-Host "  Syncing hash in claude.exe..." -ForegroundColor Cyan
$ExeBytes = [System.IO.File]::ReadAllBytes($ExePath)
$OldHashBytes = [System.Text.Encoding]::ASCII.GetBytes($OldHash)
$NewHashBytes = [System.Text.Encoding]::ASCII.GetBytes($NewHash)

$Off = 0; $Reps = 0
while ($true) {
    $Idx = Find-Bytes -Haystack $ExeBytes -Needle $OldHashBytes -StartIndex $Off
    if ($Idx -eq -1) { break }
    [Array]::Copy($NewHashBytes, 0, $ExeBytes, $Idx, $NewHashBytes.Length)
    $Off = $Idx + $OldHashBytes.Length
    $Reps++
}

if ($Reps -gt 0) {
    [System.IO.File]::WriteAllBytes($ExePath, $ExeBytes)
    Write-Host "  Replaced $Reps hash(es) in claude.exe" -ForegroundColor Green
} else {
    Write-Host "  WARNING: Hash not found in claude.exe. Trying from .bak..." -ForegroundColor Yellow
    if (Test-Path "$ExePath.bak") {
        $ExeBytes = [System.IO.File]::ReadAllBytes("$ExePath.bak")
        # Need the ORIGINAL hash (before first patch)
        if (Test-Path "$AsarPath.bak") {
            $OrigHash = Compute-AsarHash "$AsarPath.bak"
            $OrigHashBytes = [System.Text.Encoding]::ASCII.GetBytes($OrigHash)
            $Off = 0; $Reps = 0
            while ($true) {
                $Idx = Find-Bytes -Haystack $ExeBytes -Needle $OrigHashBytes -StartIndex $Off
                if ($Idx -eq -1) { break }
                [Array]::Copy($NewHashBytes, 0, $ExeBytes, $Idx, $NewHashBytes.Length)
                $Off = $Idx + $OldHashBytes.Length
                $Reps++
            }
            if ($Reps -gt 0) {
                [System.IO.File]::WriteAllBytes($ExePath, $ExeBytes)
                Write-Host "  Replaced $Reps hash(es) from .bak" -ForegroundColor Green
            } else {
                Write-Host "  ERROR: Could not find hash in .bak either!" -ForegroundColor Red
            }
        }
    }
}

# Re-sign
Write-Host "  Re-signing claude.exe..." -ForegroundColor Cyan
$Cert = Get-ChildItem Cert:\LocalMachine\My | Where-Object { $_.FriendlyName -eq 'Claude_RTL_SelfSigned' } | Select-Object -First 1
if ($Cert) {
    $sr = Set-AuthenticodeSignature -FilePath $ExePath -Certificate $Cert -HashAlgorithm SHA256
    if ($sr.Status -eq 'Valid') { Write-Host "  Signed." -ForegroundColor Green }
    else { Write-Host "  Sign status: $($sr.Status)" -ForegroundColor Yellow }
} else {
    Write-Host "  No self-signed cert found. Run original patch.ps1 first." -ForegroundColor Red
}

# Cleanup
if (Test-Path $TmpDir) { Remove-Item $TmpDir -Recurse -Force }

# Restart
Write-Host "`n  Restarting Claude..." -ForegroundColor Yellow
if ($wmiSvc) {
    Stop-Process -Name "cowork-svc" -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    Start-Service -Name $wmiSvc.Name -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
}
Try {
    $appPkg = Get-AppxPackage | Where-Object { $_.Name -like '*Claude*' } | Select-Object -First 1
    if ($appPkg) { Start-Process "shell:AppsFolder\$($appPkg.PackageFamilyName)!Claude" }
} Catch {}

Write-Host "`n===== Done! =====" -ForegroundColor Green
Write-Host "Claude should restart with improved RTL support." -ForegroundColor Green
Write-Host "If it doesn't work, run the original patch.ps1 Restore first, then Install, then this script." -ForegroundColor Gray
Write-Host "`nPress Enter to exit..."
$null = Read-Host
