<# :
@echo off
title Printer Auto-Installer v3.4
color 0B

:: Tu dong nang quyen Administrator
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [*] Dang yeu cau quyen Administrator...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

:: Khoi chay phan ma PowerShell nhung ben trong file .bat (Polyglot)
set "SCRIPT_PATH=%~f0"
set "SCRIPT_DIR=%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$code = Get-Content -LiteralPath $env:SCRIPT_PATH -Raw -Encoding UTF8; Invoke-Expression $code"
pause
exit /b
#>

# ==============================================================================
# PRINTER AUTO-INSTALLER v3.4 (LAN / USB / SHARE / LPD)
# Kien truc Thin-App: Ma nguon qua IIS + Kho Driver qua SMB Share
# ==============================================================================
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

# >>> CAU HINH IP MAY CHU IIS / SHARE DRIVER (CHI CAN SUA 1 LAN TAI DAY) <<<
$IisServerIP    = "192.168.3.15"
$ShareDriverDir = "\\$IisServerIP\Drivers"

$ScriptDir    = $env:SCRIPT_DIR.TrimEnd('\')
$ConfigPath   = Join-Path $ScriptDir "printers.json"
$LogPath      = Join-Path $ScriptDir "Install-Printer.log"
$LocalDrivers = Join-Path $ScriptDir "Drivers"
$DriversDir   = if (Test-Path $LocalDrivers) { $LocalDrivers } else { $ShareDriverDir }

# ------------------------------------------------------------------------------
# NAP CAC MODULE BO TRO (Fix-SmbPrint, Scan-Drivers, Masked-Password)
# ------------------------------------------------------------------------------
$FixSmbModule  = Join-Path $ScriptDir "Fix-SmbPrint.ps1"
$ScanDrvModule = Join-Path $ScriptDir "Scan-Drivers.ps1"
$MaskModule    = Join-Path $ScriptDir "Masked-Password.ps1"

if (Test-Path $FixSmbModule)  { . $FixSmbModule }
if (Test-Path $ScanDrvModule) { . $ScanDrvModule }
if (Test-Path $MaskModule)    { . $MaskModule }

# ------------------------------------------------------------------------------
# HAM TIEN ICH CO BAN (LOG, JSON, XAC THUC KHO DRIVER KHONG LUU)
# ------------------------------------------------------------------------------
function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $Entry = "[$Timestamp] [$Level] $Message"
    Add-Content -Path $LogPath -Value $Entry -Encoding UTF8 -ErrorAction SilentlyContinue
}

function Read-SecretInput {
    param([string]$PromptText = "     Password")
    if (Get-Command Masked-Password -ErrorAction SilentlyContinue) {
        return (Masked-Password -Prompt $PromptText)
    }
    $sec = Read-Host $PromptText -AsSecureString
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { return [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr) }
    finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

function Get-PrinterConfig {
    if (-not (Test-Path $ConfigPath)) {
        "[]" | Set-Content -Path $ConfigPath -Encoding UTF8
        return @()
    }
    try {
        $Raw = Get-Content -Path $ConfigPath -Raw -Encoding UTF8
        if ([string]::IsNullOrWhiteSpace($Raw)) { return @() }
        $Data = $Raw | ConvertFrom-Json
        if ($null -eq $Data) { return @() }
        # 1. Sap xep danh sach theo DisplayName (A -> Z)
        return @($Data | Sort-Object DisplayName)
    } catch {
        Write-Host "[LOI] Tep printers.json bi hong dinh dang JSON: $($_.Exception.Message)" -ForegroundColor Red
        return @()
    }
}

function Save-PrinterConfig {
    param([array]$List)
    if ($null -eq $List -or $List.Count -eq 0) {
        "[]" | Set-Content -Path $ConfigPath -Encoding UTF8
    } else {
        $Sorted = @($List | Sort-Object DisplayName)
        $Sorted | ConvertTo-Json -Depth 4 | Set-Content -Path $ConfigPath -Encoding UTF8
    }
}

function Ensure-DriverShareAccess {
    param([string]$TargetPath)
    if ($TargetPath -notmatch '^\\\\([^\\]+)\\') { return }
    $ServerHost = $Matches[1]

    if (-not (Test-Path $TargetPath -ErrorAction SilentlyContinue)) {
        Write-Host "  [!] Kho Driver ($TargetPath) yeu cau xac thuc." -ForegroundColor Yellow
        if (Get-Command Invoke-FixSmbAndPrint -ErrorAction SilentlyContinue) {
            Invoke-FixSmbAndPrint -Silent
        }

        Write-Host "  -> Nhap tai khoan truy cap kho Driver tren $ServerHost (Chi dung tam, khong luu):" -ForegroundColor Cyan
        $DrvUser = (Read-Host "     Username (VD: Admin hoac $ServerHost\Admin - Enter de bo qua)").Trim()
        if (-not [string]::IsNullOrWhiteSpace($DrvUser)) {
            $DrvPass = Read-SecretInput -PromptText "     Password"
            cmd /c "net use \\$ServerHost /delete /y >nul 2>&1"
            $netProc = Start-Process -FilePath "net.exe" -ArgumentList @("use", "\\$ServerHost\IPC$", $DrvPass, "/user:$DrvUser") -Wait -NoNewWindow -PassThru
            if ($netProc.ExitCode -eq 0) {
                Write-Host "  [+] Da mo phien truy cap tam thoi vao kho Driver (khong luu mat khau)." -ForegroundColor Green
            } else {
                Write-Host "  [!] Khong xac thuc duoc kho Driver (Ma loi: $($netProc.ExitCode))." -ForegroundColor Red
            }
        }
    }
}

function Resolve-InfFullPath {
    param([string]$InfRelPath)
    if ([string]::IsNullOrWhiteSpace($InfRelPath)) { return "" }
    if ([System.IO.Path]::IsPathRooted($InfRelPath)) { return $InfRelPath }

    $CleanRel = $InfRelPath -replace '^Drivers[\\/]', ''
    $Candidate = Join-Path $DriversDir $CleanRel
    if (Test-Path $Candidate -ErrorAction SilentlyContinue) { return $Candidate }

    return (Join-Path $ScriptDir $InfRelPath)
}

function Send-TestPageToPrinter {
    param([string]$PrinterName)
    Write-Host "[*] Dang gui lenh in trang thu (Test Page) toi '$PrinterName'..." -ForegroundColor Cyan
    $CimPrinter = Get-CimInstance -ClassName Win32_Printer | Where-Object { $_.Name -eq $PrinterName } | Select-Object -First 1
    if ($CimPrinter) {
        if ($CimPrinter.WorkOffline -eq $true) {
            Write-Host "  [CANH BAO] May in '$PrinterName' dang o trang thai OFFLINE (kiem tra nguon/cap ket noi)." -ForegroundColor Yellow
        }
        $PrintRes = Invoke-CimMethod -InputObject $CimPrinter -MethodName PrintTestPage
        if ($PrintRes.ReturnValue -eq 0) {
            Write-Host "  [+] Da gui lenh in Test Page thanh cong!" -ForegroundColor Green
            Write-Log "Da in thu Test Page cho: $PrinterName" "INFO"
        } else {
            Write-Host "  [!] Windows tra ve ma loi in thu: $($PrintRes.ReturnValue)" -ForegroundColor Yellow
        }
    } else {
        Write-Host "  [!] Khong tim thay may in '$PrinterName' trong he thong Windows." -ForegroundColor Red
    }
}

# ------------------------------------------------------------------------------
# MODULE CAI DAT MAY IN CHINH (LAN / USB / SHARE / LPD)
# ------------------------------------------------------------------------------
function Install-ConfiguredPrinter {
    param([PSCustomObject]$Printer)

    Write-Host "`n============================================================" -ForegroundColor DarkCyan
    Write-Host " DANG CAI DAT: $($Printer.DisplayName)" -ForegroundColor White
    Write-Host " Giao thuc   : $($Printer.ConnectionType)" -ForegroundColor Gray
    Write-Host "============================================================" -ForegroundColor DarkCyan
    Write-Log "Bat dau cai dat: $($Printer.DisplayName) ($($Printer.ConnectionType))" "INFO"

    $InstalledName = $Printer.DisplayName

    try {
        switch ($Printer.ConnectionType.ToUpper()) {
            "LAN" {
                $IP = $Printer.IPAddress.Trim()
                $PortName = "IP_$IP"
                Ensure-DriverShareAccess -TargetPath $DriversDir
                $InfFull = Resolve-InfFullPath -InfRelPath $Printer.InfPath

                Write-Host "[1/4] Dang kiem tra ket noi toi $IP..." -ForegroundColor Cyan
                if (-not (Test-Connection -ComputerName $IP -Count 1 -Quiet)) {
                    Write-Host "  [CANH BAO] Khong ping duoc $IP (co the may in tat hoac chan ICMP). Van tiep tuc..." -ForegroundColor Yellow
                }

                Write-Host "[2/4] Dang nap Driver '$($Printer.DriverName)'..." -ForegroundColor Cyan
                if (Test-Path $InfFull) {
                    pnputil.exe /add-driver "$InfFull" /install | Out-Null
                }
                if (-not (Get-PrinterDriver -Name $Printer.DriverName -ErrorAction SilentlyContinue)) {
                    Add-PrinterDriver -Name $Printer.DriverName
                }

                Write-Host "[3/4] Dang tao cong mang Standard TCP/IP ($PortName)..." -ForegroundColor Cyan
                if (-not (Get-PrinterPort -Name $PortName -ErrorAction SilentlyContinue)) {
                    Add-PrinterPort -Name $PortName -PrinterHostAddress $IP
                }

                Write-Host "[4/4] Dang khoi tao may in '$InstalledName'..." -ForegroundColor Cyan
                if (Get-Printer -Name $InstalledName -ErrorAction SilentlyContinue) {
                    Remove-Printer -Name $InstalledName
                }
                Add-Printer -Name $InstalledName -DriverName $Printer.DriverName -PortName $PortName
            }

            "USB" {
                Ensure-DriverShareAccess -TargetPath $DriversDir
                $InfFull = Resolve-InfFullPath -InfRelPath $Printer.InfPath

                Write-Host "[1/2] Dang nap Driver USB '$($Printer.DriverName)' vao Driver Store..." -ForegroundColor Cyan
                if (Test-Path $InfFull) {
                    pnputil.exe /add-driver "$InfFull" /install | Out-Null
                }
                if (-not (Get-PrinterDriver -Name $Printer.DriverName -ErrorAction SilentlyContinue)) {
                    Add-PrinterDriver -Name $Printer.DriverName
                }

                Write-Host "[2/2] Dang tim cong USB00x dang hoat dong..." -ForegroundColor Cyan
                $UsbPort = Get-PrinterPort | Where-Object { $_.Name -like "USB*" } | Select-Object -Last 1
                if ($null -eq $UsbPort) {
                    Write-Host "  [LUU Y] Chua phat hien cap USB may in. Driver da duoc cai san, cam cap USB la tu nhan!" -ForegroundColor Yellow
                    Write-Log "Da nap san driver USB cho $($Printer.DisplayName)" "INFO"
                    return
                }
                if (Get-Printer -Name $InstalledName -ErrorAction SilentlyContinue) {
                    Remove-Printer -Name $InstalledName
                }
                Add-Printer -Name $InstalledName -DriverName $Printer.DriverName -PortName $UsbPort.Name
            }

            "SHARE" {
                $UncPath = $Printer.SharePath.Trim()
                if (-not ($UncPath -match '^\\\\([^\\]+)\\[^\\]+')) {
                    throw "SharePath khong dung dinh dang UNC (VD: \\\\192.168.10.20\\TenShare)."
                }
                $TargetServer = $Matches[1]

                Write-Host "[1/3] Dang ap dung module Fix-SmbPrint (RPC + Guest SMB)..." -ForegroundColor Cyan
                if (Get-Command Invoke-FixSmbAndPrint -ErrorAction SilentlyContinue) {
                    Invoke-FixSmbAndPrint -Silent
                }

                cmd /c "net use \\$TargetServer /delete /y >nul 2>&1"

                if (-not [string]::IsNullOrWhiteSpace($Printer.ShareUser)) {
                    Write-Host "[2/3] Dang nap Credential & ket noi SMB cho may chu $TargetServer..." -ForegroundColor Cyan
                    $u = $Printer.ShareUser
                    $p = $Printer.SharePass
                    Start-Process -FilePath "cmdkey.exe" -ArgumentList @("/add:$TargetServer", "/user:$u", "/pass:$p") -Wait -NoNewWindow
                    $netProc = Start-Process -FilePath "net.exe" -ArgumentList @("use", "\\$TargetServer\IPC$", $p, "/user:$u") -Wait -NoNewWindow -PassThru
                    if ($netProc.ExitCode -ne 0) {
                        Write-Host "  [CANH BAO] Xac thuc IPC$ tra ve ma $($netProc.ExitCode)." -ForegroundColor Yellow
                    }
                } else {
                    Write-Host "[2/3] Ket noi che do khong mat khau (Guest/Everyone)..." -ForegroundColor DarkGray
                }

                Write-Host "[3/3] Dang ket noi toi may in chia se: $UncPath..." -ForegroundColor Cyan
                if (Get-Printer -Name $UncPath -ErrorAction SilentlyContinue) {
                    Remove-Printer -Name $UncPath
                }
                Add-Printer -ConnectionName $UncPath -ErrorAction Stop
                $InstalledName = $UncPath
            }

            "LPD" {
                $IP = $Printer.IPAddress.Trim()
                $Queue = if ([string]::IsNullOrWhiteSpace($Printer.LpdQueue)) { "lp" } else { $Printer.LpdQueue.Trim() }
                $PortName = "LPR_${IP}_${Queue}"
                Ensure-DriverShareAccess -TargetPath $DriversDir
                $InfFull = Resolve-InfFullPath -InfRelPath $Printer.InfPath

                Write-Host "[1/4] Dang kich hoat tinh nang LPR Port Monitor tren Windows..." -ForegroundColor Cyan
                $LprFeature = Get-WindowsOptionalFeature -Online -FeatureName "Printing-Foundation-LPRPortMonitor" -ErrorAction SilentlyContinue
                if ($LprFeature -and $LprFeature.State -ne "Enabled") {
                    Enable-WindowsOptionalFeature -Online -FeatureName "Printing-Foundation-LPRPortMonitor" -NoRestart | Out-Null
                }

                Write-Host "[2/4] Dang nap Driver '$($Printer.DriverName)'..." -ForegroundColor Cyan
                if (Test-Path $InfFull) {
                    pnputil.exe /add-driver "$InfFull" /install | Out-Null
                }
                if (-not (Get-PrinterDriver -Name $Printer.DriverName -ErrorAction SilentlyContinue)) {
                    Add-PrinterDriver -Name $Printer.DriverName
                }

                Write-Host "[3/4] Dang tao cong LPR ($PortName)..." -ForegroundColor Cyan
                if (-not (Get-PrinterPort -Name $PortName -ErrorAction SilentlyContinue)) {
                    Add-PrinterPort -Name $PortName -PrinterHostAddress $IP -LprQueueName $Queue
                }

                Write-Host "[4/4] Dang khoi tao may in '$InstalledName'..." -ForegroundColor Cyan
                if (Get-Printer -Name $InstalledName -ErrorAction SilentlyContinue) {
                    Remove-Printer -Name $InstalledName
                }
                Add-Printer -Name $InstalledName -DriverName $Printer.DriverName -PortName $PortName
            }

            default {
                throw "Giao thuc '$($Printer.ConnectionType)' khong duoc ho tro."
            }
        }

        if ($Printer.SetDefault -eq $true) {
            Write-Host "[*] Dang dat '$InstalledName' lam may in mac dinh..." -ForegroundColor Yellow
            $WshNet = New-Object -ComObject WScript.Network
            $WshNet.SetDefaultPrinter($InstalledName)
        }

        $TestPrintAns = Read-Host "[?] Ban co muon in thu 1 trang Test Page de kiem tra khong? (Y/N - Mac dinh: N)"
        if ($TestPrintAns -match '^[Yy]$') {
            Send-TestPageToPrinter -PrinterName $InstalledName
        }

        Write-Host "[THANH CONG] Da cai dat xong: $InstalledName" -ForegroundColor Green
        Write-Log "Cai dat thanh cong: $InstalledName" "SUCCESS"
    }
    catch {
        Write-Host "[THAT BAI] Loi khi cai dat '$($Printer.DisplayName)': $($_.Exception.Message)" -ForegroundColor Red
        Write-Log "Loi cai dat '$($Printer.DisplayName)': $($_.Exception.Message)" "ERROR"
    }
}

# ------------------------------------------------------------------------------
# PHIM [M]: THEM MAY IN CHIA SE QUA MANG
# ------------------------------------------------------------------------------
function Add-ManualSharePrinter {
    param([array]$CurrentList)

    Write-Host "`n--- THEM MAY IN CHIA SE QUA MANG (SMB SHARE) ---" -ForegroundColor Cyan
    $ServerIP = (Read-Host "  [1] Nhap IP hoac Ten may chu dang share may in (VD: 192.168.1.11) [Enter de huy]").Trim().TrimStart('\')
    if ([string]::IsNullOrWhiteSpace($ServerIP)) { return }

    Write-Host "  [2] Thong tin xac thuc may chu $ServerIP (Nhan Enter bo qua neu khong dat pass):" -ForegroundColor Yellow
    $ShareUser = (Read-Host "      Username (VD: Admin hoac $ServerIP\Admin)").Trim()
    $SharePass = ""

    if (Get-Command Invoke-FixSmbAndPrint -ErrorAction SilentlyContinue) {
        Invoke-FixSmbAndPrint -Silent
    }
    cmd /c "net use \\$ServerIP /delete /y >nul 2>&1"

    if (-not [string]::IsNullOrWhiteSpace($ShareUser)) {
        $SharePass = Read-SecretInput -PromptText "      Password"
        Start-Process -FilePath "cmdkey.exe" -ArgumentList @("/add:$ServerIP", "/user:$ShareUser", "/pass:$SharePass") -Wait -NoNewWindow
        $netProc = Start-Process -FilePath "net.exe" -ArgumentList @("use", "\\$ServerIP\IPC$", $SharePass, "/user:$ShareUser") -Wait -NoNewWindow -PassThru
        if ($netProc.ExitCode -eq 0) {
            Write-Host "  [+] Da xac thuc & luu Credential cho $ServerIP!" -ForegroundColor Green
        } else {
            Write-Host "  [!] Canh bao: Ket noi xac thuc tra ve ma $($netProc.ExitCode) (co the sai pass)." -ForegroundColor Yellow
        }
    }

    Write-Host "`n  [3] Chon cach lay may in tren \\${ServerIP}:" -ForegroundColor Cyan
    Write-Host "      [1] Tu dong quet danh sach may in dang Share (Khuyen dung)"
    Write-Host "      [2] Nhap thu cong ten Share (VD: Canon2900)"
    $ModePick = Read-Host "      Lua chon [1-2] (Mac dinh: 1)"

    $UncInput = ""
    if ($ModePick -eq "2") {
        $ManualShare = (Read-Host "      -> Nhap ten Share (VD: Canon2900)").Trim().TrimStart('\')
        if ([string]::IsNullOrWhiteSpace($ManualShare)) { return }
        $UncInput = "\\$ServerIP\$ManualShare"
    }
    else {
        Write-Host "  [*] Dang quet danh sach chia se tren \\${ServerIP} ..." -ForegroundColor Yellow
        $NetOutput = cmd /c "net view \\$ServerIP 2>&1"
        $FoundShares = @()
        foreach ($Line in $NetOutput) {
            if ($Line -match '^(.+?)\s+Print\b') {
                $RawShare = $Matches[1].Trim()
                $CleanShare = $RawShare -replace ('^\\\\' + [regex]::Escape($ServerIP) + '\\'), ''
                $FoundShares += $CleanShare
            }
        }

        if ($FoundShares.Count -gt 0) {
            Write-Host "  [+] Tim thay $($FoundShares.Count) may in dang chia se tren \\${ServerIP}:" -ForegroundColor Green
            for ($i = 0; $i -lt $FoundShares.Count; $i++) {
                Write-Host ("      [{0}] \\{1}\{2}" -f ($i + 1), $ServerIP, $FoundShares[$i]) -ForegroundColor White
            }
            $SharePick = Read-Host "  -> Chon so thu tu may in muon them [1-$($FoundShares.Count)]"
            if ($SharePick -match '^\d+$' -and [int]$SharePick -ge 1 -and [int]$SharePick -le $FoundShares.Count) {
                $UncInput = "\\$ServerIP\$($FoundShares[[int]$SharePick - 1])"
            } else {
                return
            }
        } else {
            Write-Host "  [!] Khong quet duoc danh sach Share tu dong." -ForegroundColor Yellow
            $Fallback = (Read-Host "  -> Nhap thu cong ten Share neu ban da biet (Enter de huy)").Trim().TrimStart('\')
            if ([string]::IsNullOrWhiteSpace($Fallback)) { return }
            $UncInput = "\\$ServerIP\$Fallback"
        }
    }

    $ListToSave = [System.Collections.ArrayList]@()
    if ($CurrentList) { foreach ($item in $CurrentList) { [void]$ListToSave.Add($item) } }

    if ($ListToSave | Where-Object { $_.ConnectionType -eq "SHARE" -and $_.SharePath -eq $UncInput }) {
        Write-Host "  [CANH BAO] Duong dan '$UncInput' da ton tai trong printers.json!" -ForegroundColor Yellow
        $DupAns = Read-Host "  Van muon them ban sao moi? (Y/N - Mac dinh: N)"
        if ($DupAns -notmatch '^[Yy]$') { return }
    }

    $DefaultName = "Share ($UncInput)"
    $NameInput = (Read-Host "  -> Nhap Ten hien thi tren menu [Enter = '$DefaultName']").Trim()
    $FinalDisplay = if ([string]::IsNullOrWhiteSpace($NameInput)) { $DefaultName } else { $NameInput }

    $DefAns = Read-Host "  -> Dat lam may in mac dinh (SetDefault)? (Y/N - Mac dinh: N)"
    $IsDefault = ($DefAns -match '^[Yy]$')
    if ($IsDefault) { foreach ($item in $ListToSave) { $item.SetDefault = $false } }

    $NewShareObj = [PSCustomObject]@{
        DisplayName    = $FinalDisplay
        ConnectionType = "SHARE"
        IPAddress      = ""
        SharePath      = $UncInput
        ShareUser      = $ShareUser
        SharePass      = $SharePass
        LpdQueue       = ""
        DriverName     = ""
        InfPath        = ""
        SetDefault     = $IsDefault
    }

    [void]$ListToSave.Add($NewShareObj)
    Save-PrinterConfig -List $ListToSave
    Write-Host "`n[THANH CONG] Da luu '$FinalDisplay' ($UncInput) + Credential vao printers.json!" -ForegroundColor Green
    Write-Log "Them cau hinh SHARE: '$FinalDisplay' -> $UncInput" "INFO"
}

# ------------------------------------------------------------------------------
# PHIM [P]: IN TRANG THU (TEST PAGE) BAT CU LUC NAO
# ------------------------------------------------------------------------------
function Invoke-PrintTestPageMenu {
    Write-Host "`n--- IN TRANG THU (TEST PAGE) ---" -ForegroundColor Cyan
    $SysPrinters = @(Get-CimInstance -ClassName Win32_Printer | Sort-Object Name)
    if ($SysPrinters.Count -eq 0) {
        Write-Host "  [!] Khong tim thay may in nao da cai tren Windows." -ForegroundColor Yellow
        return
    }

    for ($i = 0; $i -lt $SysPrinters.Count; $i++) {
        $sp = $SysPrinters[$i]
        $StateText = if ($sp.WorkOffline) { "Offline" } else { "Online" }
        $DefTag    = if ($sp.Default) { " [MAC DINH]" } else { "" }
        $RowColor  = if ($sp.WorkOffline) { "Yellow" } else { "White" }
        Write-Host ("  [{0}] {1} | Port: {2} | {3}{4}" -f ($i + 1), $sp.Name, $sp.PortName, $StateText, $DefTag) -ForegroundColor $RowColor
    }

    $Pick = (Read-Host "`n  -> Chon so thu tu may in [1-$($SysPrinters.Count)] hoac [D] in may mac dinh (Enter de huy)").Trim()
    if ([string]::IsNullOrWhiteSpace($Pick)) { return }

    if ($Pick -match '^[Dd]$') {
        $DefPrinter = $SysPrinters | Where-Object { $_.Default -eq $true } | Select-Object -First 1
        if ($DefPrinter) {
            Send-TestPageToPrinter -PrinterName $DefPrinter.Name
        } else {
            Write-Host "  [!] Windows chua thiet lap may in mac dinh nao." -ForegroundColor Yellow
        }
    }
    elseif ($Pick -match '^\d+$' -and [int]$Pick -ge 1 -and [int]$Pick -le $SysPrinters.Count) {
        $Selected = $SysPrinters[[int]$Pick - 1]
        Send-TestPageToPrinter -PrinterName $Selected.Name
    }
}

# ------------------------------------------------------------------------------
# PHIM [D], [U], [T], [Z]
# ------------------------------------------------------------------------------
function Remove-PrinterFromJson {
    param([array]$CurrentList)
    if ($CurrentList.Count -eq 0) {
        Write-Host "`n[!] Danh sach printers.json dang trong." -ForegroundColor Yellow
        return
    }
    $Idx = Read-Host "`n  -> Nhap so thu tu may in muon xoa khoi JSON [1-$($CurrentList.Count)] (Enter de huy)"
    if ($Idx -match '^\d+$' -and [int]$Idx -ge 1 -and [int]$Idx -le $CurrentList.Count) {
        $RemovePos = [int]$Idx - 1
        $TargetName = $CurrentList[$RemovePos].DisplayName
        $NewList = [System.Collections.ArrayList]@($CurrentList)
        $NewList.RemoveAt($RemovePos)
        Save-PrinterConfig -List $NewList
        Write-Host "[THANH CONG] Da xoa '$TargetName' khoi printers.json." -ForegroundColor Green
        Write-Log "Xoa cau hinh khoi JSON: $TargetName" "INFO"
    }
}

function Uninstall-SystemPrinter {
    Write-Host "`n--- GO BO MAY IN TREN HE THONG WINDOWS ---" -ForegroundColor Cyan
    $SysPrinters = @(Get-Printer | Sort-Object Name)
    if ($SysPrinters.Count -eq 0) {
        Write-Host "  [!] Khong tim thay may in nao tren may." -ForegroundColor Yellow
        return
    }
    for ($i = 0; $i -lt $SysPrinters.Count; $i++) {
        Write-Host ("  [{0}] {1} (Port: {2})" -f ($i + 1), $SysPrinters[$i].Name, $SysPrinters[$i].PortName)
    }
    $Pick = Read-Host "  -> Chon so thu tu may in muon go bo (Enter de huy)"
    if ($Pick -match '^\d+$' -and [int]$Pick -ge 1 -and [int]$Pick -le $SysPrinters.Count) {
        $Target = $SysPrinters[[int]$Pick - 1]
        Remove-Printer -Name $Target.Name
        Write-Host "  [+] Da go may in: $($Target.Name)" -ForegroundColor Green
        Write-Log "Go may in khoi Windows: $($Target.Name)" "INFO"
    }
}

# 3. Them kiem tra ket noi USB vao Test-AllPrintersConnectivity
function Test-AllPrintersConnectivity {
    param([array]$CurrentList)
    Write-Host "`n--- KIEM TRA KET NOI MAY IN (LAN / LPD / SHARE / USB) ---" -ForegroundColor Cyan
    if ($CurrentList.Count -eq 0) {
        Write-Host "  [!] Chua co may in nao trong printers.json." -ForegroundColor Yellow
        return
    }

    $WinPrinters = @(Get-CimInstance -ClassName Win32_Printer -ErrorAction SilentlyContinue)
    $UsbPorts    = @(Get-PrinterPort -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "USB*" })

    foreach ($p in $CurrentList) {
        $Type = $p.ConnectionType.ToUpper()
        if ($Type -eq "LAN" -or $Type -eq "LPD") {
            $TargetIP = $p.IPAddress
            $Port = if ($Type -eq "LPD") { 515 } else { 9100 }
            $PingOk = Test-Connection -ComputerName $TargetIP -Count 1 -Quiet
            $TcpOk = $false
            try {
                $Tcp = New-Object System.Net.Sockets.TcpClient
                $Async = $Tcp.BeginConnect($TargetIP, $Port, $null, $null)
                if ($Async.AsyncWaitHandle.WaitOne(1000, $false)) { $TcpOk = $Tcp.Connected }
                $Tcp.Close()
            } catch {}
            $StatusColor = if ($TcpOk) { "Green" } elseif ($PingOk) { "Yellow" } else { "Red" }
            Write-Host ("  - {0,-35} | {1,-15} | Ping: {2,-5} | Port {3}: {4}" -f $p.DisplayName, $TargetIP, $PingOk, $Port, $TcpOk) -ForegroundColor $StatusColor
        }
        elseif ($Type -eq "SHARE") {
            $Server = if ($p.SharePath -match '^\\\\([^\\]+)\\') { $Matches[1] } else { "" }
            $PingOk = if ($Server) { Test-Connection -ComputerName $Server -Count 1 -Quiet } else { $false }
            Write-Host ("  - {0,-35} | {1,-25} | Ping Host: {2}" -f $p.DisplayName, $p.SharePath, $PingOk) -ForegroundColor $(if ($PingOk) { "Green" } else { "Red" })
        }
        elseif ($Type -eq "USB") {
            $MatchedWin = $WinPrinters | Where-Object {
                ($_.Name -eq $p.DisplayName -or $_.DriverName -eq $p.DriverName) -and $_.PortName -like "USB*"
            } | Select-Object -First 1

            if ($MatchedWin) {
                if ($MatchedWin.WorkOffline -eq $false) {
                    Write-Host ("  - {0,-35} | Port: {1,-9} | USB: ONLINE (San sang in)" -f $p.DisplayName, $MatchedWin.PortName) -ForegroundColor Green
                } else {
                    Write-Host ("  - {0,-35} | Port: {1,-9} | USB: OFFLINE (Kiem tra cap/nguon)" -f $p.DisplayName, $MatchedWin.PortName) -ForegroundColor Yellow
                }
            } else {
                $PortHint = if ($UsbPorts.Count -gt 0) { "Co cong $($UsbPorts[-1].Name) nhung chua gan may in" } else { "Chua cam cap USB / Chua cai" }
                Write-Host ("  - {0,-35} | USB Direct     | {1}" -f $p.DisplayName, $PortHint) -ForegroundColor Red
            }
        }
    }
}

function Compress-DriversFolder {
    if (-not (Test-Path $DriversDir)) {
        Write-Host "`n[!] Khong tim thay thu muc Drivers de dong goi." -ForegroundColor Red
        return
    }
    $ZipOut = Join-Path $ScriptDir "Drivers.zip"
    if (Test-Path $ZipOut) { Remove-Item $ZipOut -Force }
    Write-Host "`n[*] Dang nen thu muc Drivers thanh Drivers.zip..." -ForegroundColor Cyan
    Compress-Archive -Path "$DriversDir\*" -DestinationPath $ZipOut -CompressionLevel Optimal
    $SizeMB = [math]::Round((Get-Item $ZipOut).Length / 1MB, 2)
    Write-Host "[THANH CONG] Da tao $ZipOut ($SizeMB MB)." -ForegroundColor Green
}

# ------------------------------------------------------------------------------
# VONG LAP MENU CHINH
# ------------------------------------------------------------------------------
while ($true) {
    Clear-Host
    $Printers = @(Get-PrinterConfig)

    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "         PRINTER AUTO-INSTALLER v3.4 (LAN / USB / SHARE / LPD)        " -ForegroundColor White
    Write-Host "         Kho Driver: $DriversDir" -ForegroundColor DarkGray
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host " DANH SACH MAY IN TRONG CAU HINH (printers.json - A->Z):" -ForegroundColor Yellow

    if ($Printers.Count -eq 0) {
        Write-Host "   (Chua co may in nao - Nhan [S] de quet Driver hoac [M] de them Share)" -ForegroundColor DarkGray
    } else {
        for ($i = 0; $i -lt $Printers.Count; $i++) {
            $p = $Printers[$i]
            $TypeTag = $p.ConnectionType.ToUpper().PadRight(5)
            $Detail = switch ($p.ConnectionType.ToUpper()) {
                "LAN"   { "LAN IP: $($p.IPAddress)" }
                "USB"   { "USB Direct" }
                "SHARE" { "SMB Share: $($p.SharePath)" }
                "LPD"   { "LPD: $($p.IPAddress)/$($p.LpdQueue)" }
                default { "" }
            }
            $DefMark = if ($p.SetDefault -eq $true) { " [MAC DINH]" } else { "" }
            Write-Host ("   [{0}] [{1}] {2} ({3}){4}" -f ($i + 1), $TypeTag, $p.DisplayName, $Detail, $DefMark) -ForegroundColor White
        }
    }

    Write-Host "----------------------------------------------------------------------" -ForegroundColor DarkCyan
    Write-Host " [1-$($Printers.Count)] Cai may in tuong ung   | [A] Cai TAT CA may in trong danh sach" -ForegroundColor Green
    Write-Host " [S] Quet Driver & Them LAN/USB | [M] Them may in Share qua mang" -ForegroundColor Cyan
    Write-Host " [P] In trang thu (Test Page)   | [T] Test ket noi (LAN/USB/Share)" -ForegroundColor Cyan
    Write-Host " [D] Xoa may in khoi JSON       | [U] Go bo may in da cai tren Windows" -ForegroundColor Cyan
    Write-Host " [F] Fix loi chia se SMB/RPC    | [Z] Dong goi Drivers.zip" -ForegroundColor DarkGray
    Write-Host " [0] Thoat chuong trinh" -ForegroundColor DarkGray
    Write-Host "======================================================================" -ForegroundColor Cyan

    $Choice = (Read-Host " Nhap lua chon cua ban").Trim()

    if ($Choice -eq "0") {
        break
    }
    elseif ($Choice -match '^\d+$' -and [int]$Choice -ge 1 -and [int]$Choice -le $Printers.Count) {
        Install-ConfiguredPrinter -Printer $Printers[[int]$Choice - 1]
        Read-Host "`nNhan Enter de quay lai Menu..."
    }
    elseif ($Choice -match '^[Aa]$') {
        if ($Printers.Count -eq 0) {
            Write-Host "`n[!] Danh sach dang trong." -ForegroundColor Yellow
        } else {
            foreach ($p in $Printers) { Install-ConfiguredPrinter -Printer $p }
        }
        Read-Host "`nNhan Enter de quay lai Menu..."
    }
    elseif ($Choice -match '^[Ss]$') {
        Ensure-DriverShareAccess -TargetPath $DriversDir
        if (Get-Command Invoke-ScanDriversToJson -ErrorAction SilentlyContinue) {
            Invoke-ScanDriversToJson -DriversRoot $DriversDir -JsonPath $ConfigPath
        } else {
            Write-Host "`n[!] Khong tim thay module Scan-Drivers.ps1 trong thu muc." -ForegroundColor Red
        }
        Read-Host "`nNhan Enter de quay lai Menu..."
    }
    elseif ($Choice -match '^[Mm]$') {
        Add-ManualSharePrinter -CurrentList $Printers
        Read-Host "`nNhan Enter de quay lai Menu..."
    }
    elseif ($Choice -match '^[Pp]$') {
        Invoke-PrintTestPageMenu
        Read-Host "`nNhan Enter de quay lai Menu..."
    }
    elseif ($Choice -match '^[Dd]$') {
        Remove-PrinterFromJson -CurrentList $Printers
        Read-Host "`nNhan Enter de quay lai Menu..."
    }
    elseif ($Choice -match '^[Uu]$') {
        Uninstall-SystemPrinter
        Read-Host "`nNhan Enter de quay lai Menu..."
    }
    elseif ($Choice -match '^[Ff]$') {
        if (Get-Command Invoke-FixSmbAndPrint -ErrorAction SilentlyContinue) {
            Invoke-FixSmbAndPrint
        } else {
            Write-Host "`n[!] Khong tim thay module Fix-SmbPrint.ps1 trong thu muc." -ForegroundColor Red
        }
        Read-Host "`nNhan Enter de quay lai Menu..."
    }
    elseif ($Choice -match '^[Tt]$') {
        Test-AllPrintersConnectivity -CurrentList $Printers
        Read-Host "`nNhan Enter de quay lai Menu..."
    }
    elseif ($Choice -match '^[Zz]$') {
        Compress-DriversFolder
        Read-Host "`nNhan Enter de quay lai Menu..."
    }
}