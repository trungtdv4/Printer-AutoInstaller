<#
.SYNOPSIS
    Module nhap mat khau hien thi dau * tren Console/Terminal Windows.
.EXAMPLE
    . "D:\MyLibs\Masked-Password.ps1"
    $Pass = Masked-Password -Prompt "Nhap mat khau"
#>
function Masked-Password {
    [CmdletBinding()]
    param(
        [string]$Prompt = "Nhap mat khau",
        [char]$MaskChar = '*',
        [switch]$AsSecureString
    )

    Write-Host -NoNewline "${Prompt}: "
    $PassChars = [System.Collections.Generic.List[char]]::new()

    while ($true) {
        $KeyInfo = [Console]::ReadKey($true)

        if ($KeyInfo.Key -eq [ConsoleKey]::Enter) {
            Write-Host ""
            break
        }
        elseif ($KeyInfo.Key -eq [ConsoleKey]::Backspace) {
            if ($PassChars.Count -gt 0) {
                $PassChars.RemoveAt($PassChars.Count - 1)
                Write-Host -NoNewline "`b `b"
            }
        }
        elseif ($KeyInfo.Key -eq [ConsoleKey]::Escape) {
            while ($PassChars.Count -gt 0) {
                $PassChars.RemoveAt($PassChars.Count - 1)
                Write-Host -NoNewline "`b `b"
            }
        }
        elseif (-not [char]::IsControl($KeyInfo.KeyChar)) {
            $PassChars.Add($KeyInfo.KeyChar)
            Write-Host -NoNewline $MaskChar
        }
    }

    $PlainPassword = -join $PassChars

    if ($AsSecureString) {
        $SecStr = New-Object System.Security.SecureString
        foreach ($c in $PassChars) { $SecStr.AppendChar($c) }
        $SecStr.MakeReadOnly()
        return $SecStr
    }

    return $PlainPassword
}