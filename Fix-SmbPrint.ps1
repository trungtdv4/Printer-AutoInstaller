# ==============================================================================
# Fix-SmbPrint.ps1 - Module xu ly loi chia se may in & SMB (Windows 10/11)
# ==============================================================================

function Invoke-FixSmbAndPrint {
    param([switch]$Silent)

    if (-not $Silent) {
        Write-Host "`n[*] Dang ap dung ban va RPC Print Spooler (0x0000011b / 0x00000709)..." -ForegroundColor Yellow
    }

    # 1. Tat yeu cau ma hoa RPC khi ket noi may in chia se noi bo
    $PrintKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Print"
    New-ItemProperty -Path $PrintKey -Name "RpcAuthnLevelPrivacyEnabled" -Value 0 -PropertyType DWord -Force | Out-Null

    # 2. Ep giao thuc Named Pipes cho Print Spooler RPC (Windows 11 22H2+)
    $RpcKey = "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers\RPC"
    if (-not (Test-Path $RpcKey)) { New-Item -Path $RpcKey -Force | Out-Null }
    New-ItemProperty -Path $RpcKey -Name "RpcUseNamedPipeProtocol" -Value 1 -PropertyType DWord -Force | Out-Null

    # 3. Cho phep truy cap Guest SMB khong mat khau (khac phuc loi chan truy cap may chu Share)
    $LanmanKey = "HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters"
    if (-not (Test-Path $LanmanKey)) { New-Item -Path $LanmanKey -Force | Out-Null }
    New-ItemProperty -Path $LanmanKey -Name "AllowInsecureGuestAuth" -Value 1 -PropertyType DWord -Force | Out-Null

    # 4. Khoi dong lai dich vu Print Spooler
    Restart-Service -Name Spooler -Force

    if (-not $Silent) {
        Write-Host "[+] Da cap nhat RPC Print + AllowInsecureGuestAuth va khoi dong lai Spooler!" -ForegroundColor Green
    }
}