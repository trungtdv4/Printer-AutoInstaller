# ==============================================================================
# File: Printer-IIS.ps1 (Dung chay qua IIS. Dat tai C:\inetpub\wwwroot\Printer-AutoInstaller\Printer-IIS.ps1)
# Tac dung: Tai goi Printer-Installer.zip tu IIS, giai nen vao AppData va chay
# ==============================================================================
$ErrorActionPreference = "Stop"

# >>> CAU HINH IP MAY CHU IIS (Sua 1 lan duy nhat tai day) <<<
$IisServerIP = "192.168.3.15"
$AppFolder   = "Printer-AutoInstaller"
$ZipName     = "Printer-Installer.zip"

$ZipUrl     = "http://$IisServerIP/$AppFolder/$ZipName"
$InstallDir = Join-Path $env:LOCALAPPDATA $AppFolder
$TempZip    = Join-Path $env:TEMP "$AppFolder.zip"

Clear-Host
Write-Host "====================================================" -ForegroundColor Cyan
Write-Host "      PRINTER AUTO-INSTALLER - IIS BOOTSTRAPPER     " -ForegroundColor White
Write-Host "====================================================" -ForegroundColor Cyan

# 1. Tai goi ung dung tu IIS
Write-Host "[1/3] Dang tai goi ung dung tu $ZipUrl ..." -ForegroundColor Yellow
try {
    Invoke-WebRequest -Uri $ZipUrl -OutFile $TempZip -UseBasicParsing -ErrorAction Stop
} catch {
    Write-Host "[LOI] Khong tai duoc goi tu IIS: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

# 2. Giai nen sach vao %LOCALAPPDATA%
Write-Host "[2/3] Dang giai nen vao $InstallDir ..." -ForegroundColor Yellow
if (Test-Path $InstallDir) {
    Remove-Item -Path $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
}
New-Item -Path $InstallDir -ItemType Directory -Force | Out-Null
Expand-Archive -Path $TempZip -DestinationPath $InstallDir -Force
Remove-Item -Path $TempZip -Force -ErrorAction SilentlyContinue

# 3. Kich hoat Install-Printer.bat
$EntryBat = Join-Path $InstallDir "Install-Printer.bat"
if (Test-Path $EntryBat) {
    Write-Host "[3/3] Dang khoi chay Printer Auto-Installer..." -ForegroundColor Green
    Start-Process -FilePath $EntryBat -WorkingDirectory $InstallDir
} else {
    Write-Host "[LOI] Khong tim thay Install-Printer.bat sau khi giai nen!" -ForegroundColor Red
}