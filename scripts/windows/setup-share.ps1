#Requires -RunAsAdministrator
<#
  Windows 11 USB 프린터를 맥에서 SMB로 쓸 수 있게 준비한다.
  - 프린터 공유
  - 파일 및 프린터 공유 방화벽 규칙(LocalSubnet 범위 그대로)
  - 스풀러 RPC 수신에 named pipe 허용(RpcProtocols=7) 후 스풀러 재시작
  - 인쇄 전용 로컬 계정(영문, 숫자 비밀번호) 생성, 로그인 화면에서 숨김
  - 맥에서 쓸 값 출력

  사용:
    powershell -ExecutionPolicy Bypass -File .\setup-share.ps1
    powershell -ExecutionPolicy Bypass -File .\setup-share.ps1 -PrinterName "Canon E560 series Printer"
#>
param(
  [string]$PrinterName,
  [string]$ShareName,
  [string]$PrintUser = 'macprint',
  [switch]$SkipUser
)
$ErrorActionPreference = 'Stop'

function Section($t) { Write-Host "`n== $t ==" -ForegroundColor Cyan }

$virtualPorts = 'PORTPROMPT:','nul:','SHRFAX:','Documents\*.pdf'
$printers = Get-Printer | Where-Object { $_.Type -eq 'Local' -and $virtualPorts -notcontains $_.PortName -and $_.PortName -notlike '*PDF*' }

if (-not $PrinterName) {
  Section '로컬 프린터 목록'
  $printers | Select-Object Name, PortName, Shared, ShareName | Format-Table -AutoSize
  Write-Host '-PrinterName 으로 공유할 프린터를 지정해 다시 실행하세요. USB 프린터는 포트가 USB001 같은 이름입니다.'
  exit 0
}

$p = Get-Printer -Name $PrinterName
if (-not $ShareName) { $ShareName = ($PrinterName -replace '(?i)\s*(series|printer)\s*', '' -replace '[^A-Za-z0-9]', '') }

Section '1. 프린터 공유'
Set-Printer -Name $PrinterName -Shared $true -ShareName $ShareName
Get-Printer -Name $PrinterName | Select-Object Name, Shared, ShareName | Format-Table -AutoSize

Section '2. 방화벽: 파일 및 프린터 공유 (현재 프로필, LocalSubnet)'
$profile = (Get-NetConnectionProfile | Select-Object -First 1).NetworkCategory
$rules = Get-NetFirewallRule -Group '@FirewallAPI.dll,-28502' | Where-Object { $_.Direction -eq 'Inbound' }
$rules | Where-Object { $_.Profile.ToString() -match $profile } | Enable-NetFirewallRule
Write-Host "현재 네트워크 프로필: $profile. 원격 주소 범위는 기본값 LocalSubnet 그대로 둡니다."

Section '3. 스풀러 RPC: TCP + named pipe 허용'
$rpcKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers\RPC'
New-Item -Path $rpcKey -Force | Out-Null
New-ItemProperty -Path $rpcKey -Name RpcProtocols -Value 7 -PropertyType DWord -Force | Out-Null
Restart-Service Spooler -Force
Write-Host 'RpcProtocols=7, 스풀러 재시작 완료'

if (-not $SkipUser) {
  Section "4. 인쇄 전용 로컬 계정 $PrintUser"
  do {
    $sec = Read-Host "$PrintUser 비밀번호 (영문과 숫자만, 8자 이상)" -AsSecureString
    $plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
    $ok = $plain -match '^[A-Za-z0-9]{8,}$'
    if (-not $ok) { Write-Host '영문과 숫자만, 8자 이상으로 입력하세요. 특수문자는 맥 대기열 주소에서 깨집니다.' -ForegroundColor Yellow }
  } until ($ok)
  $plain = $null
  if (Get-LocalUser -Name $PrintUser -ErrorAction SilentlyContinue) {
    Set-LocalUser -Name $PrintUser -Password $sec -PasswordNeverExpires $true
    Write-Host '기존 계정의 비밀번호를 바꿨습니다.'
  } else {
    New-LocalUser -Name $PrintUser -Password $sec -FullName 'Mac print' -Description 'SMB printing from Mac' -PasswordNeverExpires -UserMayNotChangePassword | Out-Null
    Write-Host '계정을 만들었습니다(Users 그룹, 관리자 아님).'
  }
  $hide = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\SpecialAccounts\UserList'
  New-Item -Path $hide -Force | Out-Null
  New-ItemProperty -Path $hide -Name $PrintUser -Value 0 -PropertyType DWord -Force | Out-Null
}

Section '맥에서 쓸 값'
$v6 = Get-NetIPAddress -AddressFamily IPv6 -PrefixOrigin WellKnown -ErrorAction SilentlyContinue |
      Where-Object { $_.IPAddress -like 'fe80*' -and $_.InterfaceAlias -notmatch 'Loopback|vEthernet|Tailscale|WSL' } |
      Select-Object InterfaceAlias, @{n='IPv6';e={($_.IPAddress -split '%')[0]}}
[pscustomobject]@{
  host  = $env:COMPUTERNAME.ToLower()
  share = $ShareName
  user  = $(if ($SkipUser) { '(기존 계정)' } else { $PrintUser })
} | Format-List
$v6 | Format-Table -AutoSize
Write-Host '맥에서: bash add-printer.sh --host <host> --share <share> --user <user> --ipv6 <IPv6>' -ForegroundColor Green
