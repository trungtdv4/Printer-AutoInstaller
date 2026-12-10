# ==============================================================================
# File: Deploy-To-IIS.ps1
# Tac dung: Tu dong nen ma nguon sach (bo qua thu muc Drivers) va chep vao IIS
# ==============================================================================
$ErrorActionPreference = "Stop"

# 1. XAC DINH THU MUC DU AN AN TOAN (Chong quet nham System32 khi Run as Admin)
$ProjectDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
    $PSScriptRoot
} elseif ($MyInvocation.MyCommand.Path) {
    Split-Path -Parent $MyInvocation.MyCommand.Path
} else {
    (Get-Location).Path
}

# Khoa an toan: Chan dung ngay neu duong dan dang nam trong Windows / System32
if ($ProjectDir -match '(?i)\\Windows(\\System32|\\SysWOW64)?$') {
    Write-Host "[LOI AN TOAN] Script dang tro vao thu muc he thong ($ProjectDir)!" -ForegroundColor Red
    Write-Host "Vui long dat Deploy-To-IIS.ps1 vao thu muc du an va chay lai." -ForegroundColor Yellow
    pause
    exit 1
}

# 2. CAU HINH DICH TREN IIS (Sua lai cho khop voi may chu cua ban)
$IisPackages = "C:\inetpub\wwwroot\Printer-AutoInstaller"
$ZipFileName = "Printer-Installer.zip"

# Danh sach thu muc va file loai tru
$ExcludeDirs  = @(".git", ".vscode", "Drivers")
$ExcludeFiles = @(".gitignore", "*.log", "*.zip", "Deploy-To-IIS.ps1")

# ------------------------------------------------------------------------------
# 3. GOM MA NGUON SACH VAO THU MUC TAM BANG ROBOCOPY
# ------------------------------------------------------------------------------
$TempStage = Join-Path $env:TEMP ("Stage_" + [guid]::NewGuid().ToString("N"))
New-Item -Path $TempStage -ItemType Directory | Out-Null

Write-Host "[1/3] Dang gom ma nguon sach tu: $ProjectDir" -ForegroundColor Cyan

$RoboArgs = @(
    "`"$ProjectDir`"",
    "`"$TempStage`"",
    "/E",
    "/R:1", "/W:1",
    "/NFL", "/NDL", "/NJH", "/NJS", "/NC", "/NS",
    "/XD"
) + $ExcludeDirs + @("/XF") + $ExcludeFiles

$RoboProc = Start-Process -FilePath "robocopy.exe" -ArgumentList $RoboArgs -Wait -NoNewWindow -PassThru
if ($RoboProc.ExitCode -ge 8) {
    Remove-Item -Path $TempStage -Recurse -Force -ErrorAction SilentlyContinue
    throw "Robocopy gap loi khi gom file (ExitCode: $($RoboProc.ExitCode))."
}

# ------------------------------------------------------------------------------
# 4. NEN THANH FILE ZIP & CHEP VAO THU MUC IIS
# ------------------------------------------------------------------------------
if (-not (Test-Path $IisPackages)) {
    New-Item -Path $IisPackages -ItemType Directory -Force | Out-Null
}

$DestZip = Join-Path $IisPackages $ZipFileName
if (Test-Path $DestZip) {
    Remove-Item -Path $DestZip -Force
}

Write-Host "[2/3] Dang nen goi ung dung thanh $ZipFileName..." -ForegroundColor Cyan
$StagedItems = Get-ChildItem -Path $TempStage -Force
if ($StagedItems.Count -eq 0) {
    Remove-Item -Path $TempStage -Recurse -Force -ErrorAction SilentlyContinue
    throw "Khong tim thay tep ma nguon nao de dong goi trong $ProjectDir!"
}

Compress-Archive -Path "$TempStage\*" -DestinationPath $DestZip -CompressionLevel Optimal
Remove-Item -Path $TempStage -Recurse -Force -ErrorAction SilentlyContinue

# ------------------------------------------------------------------------------
# 5. XAC NHAN KET QUA
# ------------------------------------------------------------------------------
$SizeKB = [math]::Round((Get-Item $DestZip).Length / 1KB, 2)
Write-Host "[3/3] HOAN TAT DEPLOY LEN IIS!" -ForegroundColor Green
Write-Host "      -> Nguon     : $ProjectDir" -ForegroundColor Gray
Write-Host "      -> Dich IIS  : $DestZip" -ForegroundColor White
Write-Host "      -> Dung luong: $SizeKB KB" -ForegroundColor Yellow