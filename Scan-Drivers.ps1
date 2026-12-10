# ==============================================================================
# Scan-Drivers.ps1 - Module quet Driver va cau hinh printers.json tuong tac
# Dong bo voi Printer Auto-Installer v3.4 (Cho phep them trung model cho nhieu phong)
# ==============================================================================

function Invoke-ScanDriversToJson {
    param(
        [Parameter(Mandatory = $true)][string]$DriversRoot,
        [Parameter(Mandatory = $true)][string]$JsonPath
    )

    $CleanDriversRoot = $DriversRoot.TrimEnd('\')
    $ConfigDir = Split-Path -Parent $JsonPath

    if (-not (Test-Path $CleanDriversRoot)) {
        Write-Host "`n[LOI] Khong tim thay thu muc Drivers tai: $CleanDriversRoot" -ForegroundColor Red
        return
    }
    if (-not [string]::IsNullOrWhiteSpace($ConfigDir) -and -not (Test-Path $ConfigDir)) {
        New-Item -Path $ConfigDir -ItemType Directory -Force | Out-Null
    }

    # 1. Kiem tra du lieu cu de chon che do Gop (Merge) hay Tao moi
    $ExistingPrinters = @()
    $MergeMode = $true

    if (Test-Path $JsonPath) {
        $RawExisting = Get-Content -Path $JsonPath -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction SilentlyContinue
        if ($RawExisting) {
            $ExistingPrinters = @($RawExisting)
            Write-Host "`n[?] File printers.json hien dang co $($ExistingPrinters.Count) may in." -ForegroundColor Yellow
            $ModeChoice = Read-Host "    Chon [G] de GOP THEM may moi (giu cau hinh cu) hoac [M] de TAO MOI lai tu dau (Mac dinh: G)"
            if ($ModeChoice -match '^[Mm]$') {
                $ExistingPrinters = @()
                $MergeMode = $false
            }
        }
    }

    Write-Host "`n[*] Dang quet toan bo file .inf (Class=Printer, 64-bit) trong: $CleanDriversRoot ..." -ForegroundColor Cyan
    $InfFiles = Get-ChildItem -Path $CleanDriversRoot -Filter "*.inf" -Recurse -ErrorAction SilentlyContinue
    $NewlyAddedCount = 0
    $FinalList = [System.Collections.ArrayList]@($ExistingPrinters)

    foreach ($Inf in $InfFiles) {
        $Lines = Get-Content -Path $Inf.FullName -Encoding Default -ErrorAction SilentlyContinue
        if (-not $Lines) { continue }

        # 2. Loc dung file INF May in (Class=Printer)
        if (-not ($Lines | Where-Object { $_ -match '^\s*Class\s*=\s*Printer\b' })) { continue }

        # 3. Doc bang bien tai [Strings] goc
        $StringMap = @{}
        $InBaseStrings = $false
        foreach ($L in $Lines) {
            $T = $L.Trim()
            if ($T -match '^\[Strings\]$') {
                $InBaseStrings = $true
                continue
            }
            elseif ($T -match '^\[.+\]$') {
                $InBaseStrings = $false
            }

            if ($InBaseStrings -and $T -match '^([^;=\s]+)\s*=\s*"([^"]+)"') {
                $StringMap[$Matches[1].Trim()] = $Matches[2].Trim()
            }
        }

        # 4. Xac dinh cac section kien truc 64-bit tu [Manufacturer]
        $ModelSections = @()
        $InManufacturer = $false
        foreach ($L in $Lines) {
            $T = $L.Trim()
            if ($T -match '^\[Manufacturer\]$') { $InManufacturer = $true; continue }
            elseif ($T -match '^\[.+\]$') { $InManufacturer = $false }

            if ($InManufacturer -and $T -match '^[^;=]+=\s*([^,;]+)(?:,(.*))?$') {
                $BaseSec = $Matches[1].Trim()
                $ArchList = $Matches[2]
                if ($ArchList) {
                    foreach ($Arch in ($ArchList -split ',')) {
                        $CleanArch = $Arch.Trim()
                        if ($CleanArch -and $CleanArch -notmatch 'NTx86') {
                            $ModelSections += "$BaseSec.$CleanArch"
                        }
                    }
                }
                $ModelSections += $BaseSec
            }
        }

        # 5. Trich xuat danh sach DriverName
        $Models = @()
        $CurrentSection = ""
        foreach ($L in $Lines) {
            $T = $L.Trim()
            if ([string]::IsNullOrWhiteSpace($T) -or $T.StartsWith(";")) { continue }

            if ($T -match '^\[(.+)\]$') {
                $CurrentSection = $Matches[1].Trim()
                continue
            }

            if ($ModelSections -contains $CurrentSection) {
                if ($T -match '^("[^"]+"|%[^%]+%)\s*=\s*[^;]+') {
                    $Raw = $Matches[1].Trim('"').Trim()
                    if ($Raw -match '^%(.+)%$') {
                        $VarKey = $Matches[1]
                        if ($StringMap.ContainsKey($VarKey)) {
                            $Raw = $StringMap[$VarKey]
                        } else {
                            continue
                        }
                    }
                    $Models += $Raw
                }
            }
        }

        $Models = @($Models | Select-Object -Unique)
        if ($Models.Count -eq 0) { continue }

        $SubRel  = $Inf.FullName.Substring($CleanDriversRoot.Length).TrimStart('\')
        $RelPath = "Drivers\$SubRel"

        # Hien thi so luong cau hinh hien dang dung file INF nay (khong bo qua)
        $ExistingSameInf = @($FinalList | Where-Object { $_.InfPath -eq $RelPath -or $_.InfPath -eq $SubRel })

        Write-Host "`n-----------------------------------------------------------------" -ForegroundColor DarkCyan
        Write-Host "[+] Phat hien file INF: $RelPath" -ForegroundColor Green
        if ($ExistingSameInf.Count -gt 0) {
            Write-Host "    [i] File INF nay da duoc dung cho $($ExistingSameInf.Count) cau hinh truoc do (van cho phep them moi)." -ForegroundColor DarkYellow
        }
        for ($i = 0; $i -lt $Models.Count; $i++) {
            Write-Host ("    ({0}) {1}" -f ($i + 1), $Models[$i]) -ForegroundColor Gray
        }

        $AddConfirm = Read-Host "--> Ban co muon THEM may in tu file INF nay khong? (Y/N - Mac dinh: Y)"
        if ($AddConfirm -match '^[Nn]$') {
            Write-Host "    [x] Da bo qua file INF nay." -ForegroundColor DarkGray
            continue
        }

        $PickedModel = $Models[0]
        if ($Models.Count -gt 1) {
            $Ans = Read-Host "    Nhap so thu tu model muon chon (Enter = chon [1])"
            if ($Ans -match '^\d+$' -and [int]$Ans -ge 1 -and [int]$Ans -le $Models.Count) {
                $PickedModel = $Models[[int]$Ans - 1]
            }
        }

        $InputDisplay = Read-Host "    Nhap Ten hien thi (DisplayName) [Enter = '$PickedModel']"
        $FinalDisplayName = if ([string]::IsNullOrWhiteSpace($InputDisplay)) { $PickedModel } else { $InputDisplay.Trim() }

        Write-Host "    Chon kieu ket noi (ConnectionType):" -ForegroundColor Yellow
        Write-Host "      [1] LAN   - May in mang doc lap (nhap IP)"
        Write-Host "      [2] USB   - Cam cap USB truc tiep"
        Write-Host "      [3] SHARE - May in chia se SMB (Nhap IP -> Pass -> Quet Share)"
        Write-Host "      [4] LPD   - May in qua LPD/LPR Server (nhap IP + Queue)"

        $ConnChoice = Read-Host "    Lua chon cua ban [1-4] (Mac dinh: 1)"
        $ConnType   = "LAN"
        $IPAddr     = ""
        $SharePath  = ""
        $ShareUser  = ""
        $SharePass  = ""
        $LpdQueue   = ""

        switch ($ConnChoice.Trim()) {
            "2" {
                $ConnType = "USB"
            }
            "3" {
                $ConnType = "SHARE"
                $ShareHost = ""
                while ([string]::IsNullOrWhiteSpace($ShareHost)) {
                    $ShareHost = (Read-Host "    -> Nhap IP may chu dang share may in (VD: 192.168.1.11)").Trim().TrimStart('\')
                }

                Write-Host "    -> Thong tin dang nhap may chu $ShareHost (Enter bo qua neu khong dat pass):" -ForegroundColor Yellow
                $ShareUser = (Read-Host "       Username (VD: Admin hoac $ShareHost\Admin)").Trim()
                if (-not [string]::IsNullOrWhiteSpace($ShareUser)) {
                    if (Get-Command Masked-Password -ErrorAction SilentlyContinue) {
                        $SharePass = Masked-Password -Prompt "       Password"
                    } else {
                        $SharePass = Read-Host "       Password"
                    }
                    cmd /c "net use \\$ShareHost /delete /y >nul 2>&1"
                    Start-Process -FilePath "cmdkey.exe" -ArgumentList @("/add:$ShareHost", "/user:$ShareUser", "/pass:$SharePass") -Wait -NoNewWindow
                    Start-Process -FilePath "net.exe" -ArgumentList @("use", "\\$ShareHost\IPC$", $SharePass, "/user:$ShareUser") -Wait -NoNewWindow | Out-Null
                }

                Write-Host "    [*] Dang quet danh sach may in share tren \\${ShareHost}..." -ForegroundColor Cyan
                $NetOut = cmd /c "net view \\$ShareHost 2>&1"
                $Shares = @()
                foreach ($L in $NetOut) {
                    if ($L -match '^(.+?)\s+Print\b') {
                        $Shares += ($Matches[1].Trim() -replace ('^\\\\' + [regex]::Escape($ShareHost) + '\\'), '')
                    }
                }

                if ($Shares.Count -gt 0) {
                    for ($k = 0; $k -lt $Shares.Count; $k++) {
                        Write-Host ("       [{0}] \\{1}\{2}" -f ($k + 1), $ShareHost, $Shares[$k]) -ForegroundColor White
                    }
                    $PickS = Read-Host "    -> Chon so thu tu Share [1-$($Shares.Count)] (Enter = chon [1])"
                    $IdxS = if ($PickS -match '^\d+$' -and [int]$PickS -ge 1 -and [int]$PickS -le $Shares.Count) { [int]$PickS - 1 } else { 0 }
                    $SharePath = "\\$ShareHost\$($Shares[$IdxS])"
                } else {
                    while ([string]::IsNullOrWhiteSpace($SharePath)) {
                        $ManualS = (Read-Host "    -> Khong quet duoc tu dong, nhap ten Share (VD: Canon2900)").Trim().TrimStart('\')
                        if (-not [string]::IsNullOrWhiteSpace($ManualS)) { $SharePath = "\\$ShareHost\$ManualS" }
                    }
                }
            }
            "4" {
                $ConnType = "LPD"
                while ([string]::IsNullOrWhiteSpace($IPAddr)) {
                    $IPAddr = (Read-Host "    -> Nhap dia chi IP may chu LPD (VD: 192.168.10.10)").Trim()
                }
                while ([string]::IsNullOrWhiteSpace($LpdQueue)) {
                    $LpdQueue = (Read-Host "    -> Nhap ten hang doi LpdQueue (VD: HP_Queue)").Trim()
                }
            }
            default {
                $ConnType = "LAN"
                while ([string]::IsNullOrWhiteSpace($IPAddr)) {
                    $IPAddr = (Read-Host "    -> Nhap dia chi IP may in (VD: 192.168.3.114)").Trim()
                }
            }
        }

        $DefaultAns = Read-Host "    Dat lam may in mac dinh (SetDefault)? (Y/N - Mac dinh: N)"
        $IsDefault  = ($DefaultAns -match '^[Yy]$')

        if ($IsDefault) {
            foreach ($existing in $FinalList) { $existing.SetDefault = $false }
        }

        $NewObj = [PSCustomObject]@{
            DisplayName    = $FinalDisplayName
            ConnectionType = $ConnType
            IPAddress      = $IPAddr
            SharePath      = $SharePath
            ShareUser      = $ShareUser
            SharePass      = $SharePass
            LpdQueue       = $LpdQueue
            DriverName     = $PickedModel
            InfPath        = $RelPath
            SetDefault     = $IsDefault
        }

        [void]$FinalList.Add($NewObj)
        $NewlyAddedCount++
        Write-Host "    [+] Da luu cau hinh: '$FinalDisplayName' [$ConnType]" -ForegroundColor Green
    }

    if ($NewlyAddedCount -gt 0 -or (-not $MergeMode -and $FinalList.Count -gt 0)) {
        $SortedFinal = @($FinalList | Sort-Object DisplayName)
        $SortedFinal | ConvertTo-Json -Depth 4 | Set-Content -Path $JsonPath -Encoding UTF8
        Write-Host "`n[THANH CONG] Da cap nhat $NewlyAddedCount may in moi vao printers.json (da sap xep A->Z)!" -ForegroundColor Green
        Write-Host "             Menu chinh se tu dong nap danh sach nay ngay bay gio." -ForegroundColor Cyan
    } else {
        Write-Host "`n[!] Khong co thay doi nao duoc ghi vao printers.json." -ForegroundColor Yellow
    }
}