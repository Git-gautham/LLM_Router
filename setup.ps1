<#
KAVACH one-step setup for Windows (PowerShell 5.1 or later).

    Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
    .\setup.ps1

Safe to run again: every step checks what is already there and skips it.

Options:
    -Yes            install missing tools with winget without asking
    -NoInstall      never install system tools; only report what is missing
    -SkipOllamaPull do not download the Ollama model
#>
param(
    [switch]$Yes,
    [switch]$NoInstall,
    [switch]$SkipOllamaPull
)

$ErrorActionPreference = "Stop"
$ProjectRoot = $PSScriptRoot
Set-Location $ProjectRoot

$OllamaModel = "qwen2.5:3b"
$MinPython = [version]"3.10"
$MinNode = [version]"20.19"
$VenvPython = Join-Path $ProjectRoot "venv\Scripts\python.exe"
$FrontendRoot = Join-Path $ProjectRoot "frontend"
$ModelConfig = Join-Path $ProjectRoot "models\distilbert_router_v2\config.json"
$OldModelConfig = Join-Path $ProjectRoot "models\distilbert_router\checkpoint-24\config.json"

function Write-Step($text) { Write-Host "`n== $text" -ForegroundColor Cyan }
function Write-Ok($text) { Write-Host "  OK   $text" -ForegroundColor Green }
function Write-Warn($text) { Write-Host "  WARN $text" -ForegroundColor Yellow }
function Stop-Setup($text) {
    Write-Host "`nSETUP STOPPED: $text" -ForegroundColor Red
    exit 1
}

function Update-PathFromRegistry {
    $machine = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $user = [Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path = "$machine;$user"
}

function Test-Command($name) {
    return [bool](Get-Command $name -ErrorAction SilentlyContinue)
}

function Install-WithWinget($id, $label, $url) {
    if ($NoInstall) {
        Write-Warn "$label is missing. Install it from $url"
        return $false
    }
    if (-not (Test-Command "winget")) {
        Write-Warn "$label is missing and winget is not available. Install it from $url, then run setup again."
        return $false
    }
    if (-not $Yes) {
        $answer = Read-Host "  $label is missing. Install it now with winget ($id)? [y/N]"
        if ($answer -notmatch '^(y|yes)$') {
            Write-Warn "Skipped. Install $label from $url, then run setup again."
            return $false
        }
    }
    & winget install --id $id -e --accept-package-agreements --accept-source-agreements
    if ($LASTEXITCODE -ne 0) {
        Write-Warn "winget could not install $label (exit $LASTEXITCODE). Install it from $url"
        return $false
    }
    Update-PathFromRegistry
    return $true
}

function Get-PythonCommand {
    # Prefer the py launcher with a known-good version, then python on PATH.
    $candidates = @()
    if (Test-Command "py") {
        foreach ($v in @("3.11", "3.12", "3.10")) { $candidates += , @("py", "-$v") }
    }
    if (Test-Command "python") { $candidates += , @("python") }
    foreach ($cmd in $candidates) {
        try {
            $exe = $cmd[0]
            $rest = @($cmd | Select-Object -Skip 1)
            $out = & $exe @rest -c "import sys; print('%d.%d' % sys.version_info[:2])" 2>$null
            if ($LASTEXITCODE -eq 0 -and $out -and [version]$out -ge $MinPython) {
                return , $cmd
            }
        } catch { }
    }
    return $null
}

function Test-OllamaUp {
    try {
        Invoke-RestMethod "http://127.0.0.1:11434/api/tags" -TimeoutSec 3 | Out-Null
        return $true
    } catch { return $false }
}

# ---------------------------------------------------------------
Write-Host "KAVACH setup in $ProjectRoot" -ForegroundColor Cyan

# ---------------------------------------------------------------
Write-Step "Disk space"
$needMB = 0
if (-not (Test-Path $VenvPython)) { $needMB += 2500 }
if (-not (Test-Path (Join-Path $FrontendRoot "node_modules"))) { $needMB += 400 }
if (-not ((Test-Path $ModelConfig) -or (Test-Path $OldModelConfig))) { $needMB += 600 }
if (-not $SkipOllamaPull) {
    # qwen2.5:3b is ~1.9 GB; skip the estimate if Ollama already has it.
    $alreadyPulled = $false
    if (Test-OllamaUp) {
        $alreadyPulled = @((Invoke-RestMethod "http://127.0.0.1:11434/api/tags").models |
            Where-Object { $_.name -eq $OllamaModel }).Count -gt 0
    }
    if (-not $alreadyPulled) { $needMB += 2000 }
}
$drive = (Get-Item $ProjectRoot).PSDrive
$freeMB = [math]::Floor($drive.Free / 1MB)
if ($freeMB -lt $needMB) {
    Stop-Setup "Only $freeMB MB free on $($drive.Name): but setup may need up to $needMB MB. Free some space and run again."
}
Write-Ok "$freeMB MB free (up to $needMB MB may be needed)"

# ---------------------------------------------------------------
Write-Step "Python $MinPython+"
$py = Get-PythonCommand
if (-not $py -and -not (Test-Path $VenvPython)) {
    if (Install-WithWinget "Python.Python.3.11" "Python 3.11" "https://www.python.org/downloads/") {
        $py = Get-PythonCommand
    }
}
if (-not $py -and -not (Test-Path $VenvPython)) {
    Stop-Setup "Python $MinPython or newer is required (3.11 recommended): https://www.python.org/downloads/"
}
if ($py) { Write-Ok ("found: " + ($py -join " ")) } else { Write-Ok "using existing venv" }

# ---------------------------------------------------------------
Write-Step "Node.js $MinNode+"
$nodeOk = $false
if (Test-Command "node") {
    $nodeVersion = [version]((& node --version).TrimStart("v"))
    $nodeOk = $nodeVersion -ge $MinNode
    if (-not $nodeOk) { Write-Warn "Node $nodeVersion is too old for Vite; need $MinNode or newer." }
}
if (-not $nodeOk) {
    if (Install-WithWinget "OpenJS.NodeJS.LTS" "Node.js LTS" "https://nodejs.org/") {
        $nodeOk = Test-Command "node"
    }
}
if (-not $nodeOk) { Stop-Setup "Node.js $MinNode or newer is required: https://nodejs.org/" }
Write-Ok ("node " + (& node --version))

# ---------------------------------------------------------------
Write-Step "Ollama (local LLM)"
$ollamaExe = "ollama"
if (-not (Test-Command "ollama")) {
    $default = Join-Path $env:LOCALAPPDATA "Programs\Ollama\ollama.exe"
    if (Test-Path $default) { $ollamaExe = $default }
    elseif (-not (Install-WithWinget "Ollama.Ollama" "Ollama" "https://ollama.com/download")) {
        Stop-Setup "Ollama is required for local answers: https://ollama.com/download"
    }
    elseif (-not (Test-Command "ollama") -and (Test-Path $default)) { $ollamaExe = $default }
}
Write-Ok "ollama found"

# ---------------------------------------------------------------
Write-Step "Tesseract OCR (optional: images and scanned PDFs)"
$tesseractPath = "C:\Program Files\Tesseract-OCR\tesseract.exe"
if ((Test-Command "tesseract") -or (Test-Path $tesseractPath)) {
    Write-Ok "tesseract found"
} elseif (Install-WithWinget "UB-Mannheim.TesseractOCR" "Tesseract OCR" "https://github.com/UB-Mannheim/tesseract/wiki") {
    Write-Ok "tesseract installed"
} else {
    Write-Warn "No OCR: text, DOCX, XLSX and text PDFs still work; images and scanned PDFs will not."
}

# ---------------------------------------------------------------
Write-Step "Python virtual environment"
if (-not (Test-Path $VenvPython)) {
    $exe = $py[0]
    $rest = @($py | Select-Object -Skip 1)
    & $exe @rest -m venv venv
    if ($LASTEXITCODE -ne 0) { Stop-Setup "Could not create the virtual environment." }
    Write-Ok "venv created"
} else {
    Write-Ok "venv already exists"
}

Write-Step "Python packages (requirements.txt)"
& $VenvPython -m pip install --upgrade pip --quiet
& $VenvPython -m pip install -r requirements.txt
if ($LASTEXITCODE -ne 0) { Stop-Setup "pip install failed. Read the error above, fix it and run setup again." }
Write-Ok "packages installed"

# ---------------------------------------------------------------
Write-Step "Frontend packages"
if (Test-Path (Join-Path $FrontendRoot "node_modules")) {
    Write-Ok "frontend\node_modules already exists (delete it to reinstall)"
} else {
    Push-Location $FrontendRoot
    try {
        & npm.cmd ci
        if ($LASTEXITCODE -ne 0) {
            Write-Warn "npm ci failed; trying npm install"
            & npm.cmd install
        }
        if ($LASTEXITCODE -ne 0) { Stop-Setup "npm could not install the frontend packages." }
    } finally {
        Pop-Location
    }
    Write-Ok "frontend packages installed"
}

# ---------------------------------------------------------------
Write-Step "Ollama service and model $OllamaModel"
if (-not (Test-OllamaUp)) {
    Write-Host "  starting 'ollama serve' in the background..."
    Start-Process $ollamaExe -ArgumentList "serve" -WindowStyle Hidden
    $deadline = (Get-Date).AddSeconds(30)
    while (-not (Test-OllamaUp) -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 1 }
}
if (-not (Test-OllamaUp)) { Stop-Setup "Ollama is installed but not responding on port 11434. Start the Ollama app and run setup again." }
$tags = Invoke-RestMethod "http://127.0.0.1:11434/api/tags"
$haveModel = @($tags.models | Where-Object { $_.name -eq $OllamaModel }).Count -gt 0
if ($haveModel) {
    Write-Ok "$OllamaModel already pulled"
} elseif ($SkipOllamaPull) {
    Write-Warn "skipped; run: ollama pull $OllamaModel"
} else {
    & $ollamaExe pull $OllamaModel
    if ($LASTEXITCODE -ne 0) { Stop-Setup "ollama pull $OllamaModel failed." }
    Write-Ok "$OllamaModel pulled"
}

# ---------------------------------------------------------------
Write-Step "Trained sensitivity classifier"
if ((Test-Path $ModelConfig) -or (Test-Path $OldModelConfig)) {
    Write-Ok "classifier present"
} else {
    & $VenvPython scripts\download_model.py
    if ($LASTEXITCODE -ne 0) { Stop-Setup "Could not install the classifier (see above)." }
}

# ---------------------------------------------------------------
Write-Step "Settings (.env)"
if (Test-Path ".env") {
    Write-Ok ".env already exists (left unchanged)"
} else {
    Copy-Item ".env.example" ".env"
    Write-Ok ".env created from .env.example (add OPENROUTER_API_KEY to enable cloud answers)"
}

# ---------------------------------------------------------------
Write-Step "Final check"
$checks = [ordered]@{
    "Python venv"            = (Test-Path $VenvPython)
    "Python packages"        = ((& $VenvPython -c "import fastapi, uvicorn, torch, transformers, ollama, pymupdf, pytesseract, docx, openpyxl; print('ok')" 2>$null) -eq "ok")
    "Frontend packages"      = (Test-Path (Join-Path $FrontendRoot "node_modules"))
    "Ollama running"         = (Test-OllamaUp)
    "Ollama $OllamaModel"    = (@((Invoke-RestMethod "http://127.0.0.1:11434/api/tags").models | Where-Object { $_.name -eq $OllamaModel }).Count -gt 0)
    "Classifier model"       = ((Test-Path $ModelConfig) -or (Test-Path $OldModelConfig))
    "Tesseract OCR (opt.)"   = ((Test-Command "tesseract") -or (Test-Path $tesseractPath))
    "Cloud key (opt.)"       = [bool](Select-String -Path ".env" -Pattern '^\s*OPENROUTER_API_KEY\s*=\s*\S+' -Quiet)
}
$failed = $false
foreach ($name in $checks.Keys) {
    if ($checks[$name]) {
        Write-Ok $name
    } elseif ($name -match "opt\.") {
        Write-Warn "$name not set up"
    } else {
        Write-Host "  MISSING $name" -ForegroundColor Red
        $failed = $true
    }
}

if ($failed) {
    Stop-Setup "Some required parts are missing (see above)."
}
Write-Host "`nSetup complete. Start KAVACH with: .\start-kavach.ps1" -ForegroundColor Green
