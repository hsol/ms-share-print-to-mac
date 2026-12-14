# Run on the Windows 11 PC the printer is plugged into, in an *administrator* PowerShell:
#   powershell -ExecutionPolicy Bypass -File .\windows-setup.ps1 [-PrinterName "Canon E560 series Printer"] [-ShareName CanonE560]
# Shares the printer over SMB so a Mac can print to it, and prints what the Mac side needs.
param(
    [string]$PrinterName,
    [string]$ShareName
)
$ErrorActionPreference = 'Stop'

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this from an administrator PowerShell (not cmd).'
}

# 1. Pick the printer: the one named, else the only physical (non-virtual) one.
if (-not $PrinterName) {
    $candidates = Get-Printer | Where-Object { $_.PortName -notmatch '^(PORTPROMPT|nul|SHRFAX|FILE|WSD-)' -and $_.Type -eq 'Local' -and $_.Name -notmatch 'PDF|XPS|OneNote|Fax' }
    if (@($candidates).Count -ne 1) {
        Get-Printer | Format-Table Name, PortName, Shared, ShareName
        throw 'Could not pick one printer. Re-run with -PrinterName "<name from the list>".'
    }
    $PrinterName = $candidates.Name
}
if (-not $ShareName) { $ShareName = ($PrinterName -replace '[^A-Za-z0-9]', '') -replace 'seriesPrinter$|series$|Printer$', '' }

# 2. Share it.
Set-Printer -Name $PrinterName -Shared $true -ShareName $ShareName

# 3. File and Printer Sharing through the firewall (group id is locale-independent).
Enable-NetFirewallRule -Group '@FirewallAPI.dll,-28502' | Out-Null

# 4. Windows 11 22H2+ talks print RPC over TCP only. macOS/Samba clients use named pipes.
#    RpcProtocols=7 allows TCP + named pipes (ponytail: this is the switch that matters most).
$rpc = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers\RPC'
New-Item -Path $rpc -Force | Out-Null
Set-ItemProperty -Path $rpc -Name RpcProtocols -Type DWord -Value 7

# 5. Restart the spooler so the policy is read.
Restart-Service Spooler -Force

# 6. Sign-in check: with "Windows Hello only" on, the Microsoft account password is not
#    accepted over the network until it has been used to sign in once.
$pwless = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\PasswordLess\Device' -ErrorAction SilentlyContinue).DevicePasswordLessBuildVersion
$msAccount = (whoami /upn 2>$null)

Write-Host ''
Write-Host '=== Give these to the Mac side ===' -ForegroundColor Green
Write-Host "Host     : $env:COMPUTERNAME   (use this name, or the PC's LAN IPv4 below)"
Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notmatch '^(127|169\.254)\.' } | ForEach-Object { Write-Host "  IPv4   : $($_.IPAddress)  ($($_.InterfaceAlias))" }
Write-Host "Share    : $ShareName"
Write-Host "Username : $env:USERNAME   (the short local name, NOT the e-mail address)"
if ($msAccount) { Write-Host "Password : the Microsoft account password of $msAccount (not the PIN)" }
else { Write-Host 'Password : this local account''s password (not the PIN)' }
if ($pwless -eq 2) {
    Write-Host ''
    Write-Host 'WARNING: "For improved security, only allow Windows Hello sign-in" is ON.' -ForegroundColor Yellow
    Write-Host '  Settings > Accounts > Sign-in options: turn it off, sign out, and sign in once with the password.' -ForegroundColor Yellow
}
