# Claude Desktop RTL Fix — Code Panel Enhancement

Fixes Hebrew (and other RTL languages) display in Claude Desktop's **Code panel**.

## The Problem

Claude Desktop's Code panel renders Hebrew text left-to-right (LTR), making it unreadable. The original [shraga100/claude-desktop-rtl-patch](https://github.com/shraga100/claude-desktop-rtl-patch) fixes the Chat panel but **not the Code panel**, because its CSS uses `cssOrigin: "author"` which gets overridden by claude.ai's stylesheets.

## The Solution

This script patches `mainView.js` inside Claude Desktop's `app.asar` to inject CSS with:
- `cssOrigin: "user"` (highest CSS priority — cannot be overridden)
- `!important` on all RTL directives
- Broad selectors covering message content, text elements, and dialog areas
- Explicit LTR preservation for code blocks, pre-formatted text, and inline code

## Prerequisites

1. **Node.js** — required for `npx asar` (download from [nodejs.org](https://nodejs.org))
2. **Original RTL patch** — run [shraga100/claude-desktop-rtl-patch](https://github.com/shraga100/claude-desktop-rtl-patch) `patch.ps1` **Install** first (creates the self-signed certificate needed for re-signing)
3. **Windows** with Claude Desktop installed (MSIX package)

## Usage

1. Open **PowerShell as Administrator**
2. Run:
   ```powershell
   Set-ExecutionPolicy Bypass -Scope Process -Force
   .\claude_rtl_code_panel_fix.ps1
   ```
3. Claude Desktop will restart automatically with RTL support

## What it does

1. Stops Claude Desktop
2. Extracts `app.asar` using `npx asar`
3. Patches `mainView.js` — injects RTL CSS via `webFrame.insertCSS()` with `cssOrigin: "user"`
4. Repacks `app.asar`
5. Syncs the asar hash in `claude.exe` (integrity check)
6. Re-signs `claude.exe` with the self-signed certificate
7. Restarts Claude Desktop

## After Claude Desktop Updates

Every Claude Desktop update overwrites the patch. Simply re-run the script after updating.

## Technical Details

- Claude Desktop is an Electron app packaged as MSIX
- `mainView.js` is a preload script that runs via `webFrame.insertCSS()`
- `cssOrigin: "user"` provides maximum CSS specificity (user-origin stylesheet)
- `contextIsolation: true` prevents JS injection, so CSS-only approach is required
- The script handles hash synchronization in the binary to pass integrity checks

## Credits

- Based on [shraga100/claude-desktop-rtl-patch](https://github.com/shraga100/claude-desktop-rtl-patch) — the original RTL patch for Claude Desktop Chat panel
- Code panel enhancement by [@TsafrirNegbi](https://github.com/TsafrirNegbi)

## License

MIT
