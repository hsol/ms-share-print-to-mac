---
name: ms-share-print-to-mac
description: Windows 11 PC에 USB로 연결된 프린터를 같은 네트워크의 Mac에서 SMB로 쓰게 공유한다. 윈도우 공유, 스풀러 RPC 설정, 인쇄 전용 계정, 맥 대기열과 드라이버, 이름 해석까지 한 번에 하고, 막히면 증상별 표로 원인을 가린다. "윈도우 프린터 맥에서 쓰게", "윈도우 공유 프린터 맥 추가", "맥 인쇄 Authentication required / Connection refused / Invalid printer name" 요청에 쓴다.
---

# 윈도우 USB 프린터를 맥에 공유하기

Windows 11(22H2 이상)에 USB로 꽂힌 프린터를 Mac의 CUPS 대기열로 붙인다.
연결은 SMB(445)이고, 맥은 윈도우의 IPv6 링크로컬 주소에 윈도우 컴퓨터 이름을 붙여서 찾아간다.
그래서 두 기기의 IPv4가 매일 바뀌거나 서로 다른 서브넷이어도 같은 스위치(같은 L2)에만 있으면 동작한다.

## 준비물

- 윈도우: 관리자 권한(사람이 UAC를 눌러야 한다), 프린터가 윈도우에서 정상 인쇄되는 상태
- 맥: 관리자 암호, 프린터 제조사 macOS 드라이버(CUPS/PPD). 드라이버 없이 붙이면 대기열은 생겨도 인쇄물이 깨진다.
- 두 기기가 같은 유선/무선 구간에 있을 것. 맥에 인터페이스가 여러 개면(유선 en9 + Wi-Fi en0 등) 윈도우와 같은 구간인 쪽을 쓴다.

## 순서

이 순서는 실제로 막혔던 지점을 앞에서 미리 치우도록 짰다. 건너뛰지 않는다.

### 1. 윈도우 쪽 (관리자 PowerShell)

`scripts/windows/setup-share.ps1` 을 관리자 PowerShell에서 실행한다.

```powershell
powershell -ExecutionPolicy Bypass -File .\setup-share.ps1                     # 프린터 목록만 보여준다
powershell -ExecutionPolicy Bypass -File .\setup-share.ps1 -PrinterName "Canon E560 series Printer"
```

스크립트가 하는 일:

- 프린터 공유 켜기. 공유 이름은 영문과 숫자만 남긴 이름(예: `CanonE560`)
- 방화벽 "파일 및 프린터 공유" 인바운드 규칙을 현재 프로필에서 켜기. 범위는 기본값 LocalSubnet 그대로 둔다(IPv6 링크로컬이 여기 포함된다).
- `HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Printers\RPC\RpcProtocols = 7` 설정 후 스풀러 재시작. 22H2부터 스풀러가 named pipe RPC를 막아서, 맥 smb 백엔드가 `rpc_open_printer` 단계에서 실패하는 문제를 푼다.
- 인쇄 전용 로컬 계정 `macprint` 만들기. 비밀번호는 실행하는 사람이 직접 입력하고, 영문과 숫자만 받는다. 로그인 화면에서는 숨긴다.
- 맥에서 쓸 값 출력: 컴퓨터 이름, 공유 이름, 계정 이름, 인터페이스별 IPv6 링크로컬 주소

에이전트가 윈도우를 직접 다룰 수 있어도 계정 생성과 정책 레지스트리 변경은 사람에게 맡긴다. 자동 실행 권한 검사에 막히는 단계이고, 사람이 UAC 창에서 승인해야 한다.

### 2. 맥 쪽 (터미널)

`scripts/mac/add-printer.sh` 를 실행한다. 윈도우 스크립트가 출력한 값을 넣는다.

```bash
bash add-printer.sh --host MYPC --share CanonE560 --user macprint \
  --ipv6 fe80::1234:5678:9abc:def0 --driver "E560"
```

스크립트가 하는 일:

- 맥 인터페이스 고르기(`--iface` 생략 시 윈도우 IPv6로 445가 열리는 인터페이스를 찾는다)
- 이름 충돌 검사: 맥 자신의 ComputerName/LocalHostName, Tailscale 호스트 이름이 윈도우 이름과 같으면 멈추고 알려준다
- `/etc/hosts` 에 `fe80::...%en9 mypc` 한 줄 추가(같은 이름의 예전 줄은 교체)
- `lpinfo -m` 에서 드라이버 찾기. 없으면 제조사 드라이버를 설치하라고 하고 멈춘다
- 계정 비밀번호를 입력받아 `smb://macprint:<pw>@mypc/CanonE560` 로 대기열 생성, `auth-info-required=none`, 활성화
- `smbutil view //macprint@mypc` 로 로그인 확인(선택, `--verify`)

### 3. 테스트 인쇄

사람에게 아무 문서나 한 장 인쇄해 달라고 한다. 에이전트가 `lp` 로 직접 보내는 것도 자동 권한 검사에 막힐 수 있다.
윈도우에서 `Get-PrintJob -PrinterName "<프린터>"` 로 작업이 도착하는지 같이 본다.

### 4. 막히면

`scripts/mac/diagnose.sh` 로 상태를 모으고 `docs/troubleshooting.md` 표에서 맥 대기열 문구와 로그 문구로 원인을 찾는다.
smb 백엔드의 실제 오류(`STATUS_LOGON_FAILURE`, `rpc_open_printer` 등)는 CUPS 디버그 로그를 켜야 보인다.

```bash
sudo cupsctl --debug-logging      # 끝나면 sudo cupsctl --no-debug-logging
```

맥 대기열 창의 "지원 코드: 306 통신 에러"는 Canon 드라이버가 백엔드 실패를 받으면 띄우는 공통 문구라 원인 판단에 쓰지 않는다. 그 아래 작업 줄의 영어 상태 문구를 본다.

## 하지 않는 것

- IPv4 방화벽 범위를 맥의 현재 IP로 좁히거나 넓히지 않는다. DHCP 환경에서는 다음 날 깨진다. 공인 IP를 받는 망에서 범위를 넓히면 외부에 445가 열린다.
- MS 계정 이메일과 비밀번호를 맥 대기열에 넣지 않는다. 특수문자가 URI 인코딩을 거치며 깨지고, 그 비밀번호가 `/etc/cups/printers.conf` 에 남는다. 인쇄 전용 로컬 계정을 쓴다.
- 대기열 주소에 IPv6 리터럴(`smb://[fe80::...%25en9]/...`)을 쓰지 않는다. 연결은 되지만 윈도우가 프린터 이름을 자기 것으로 알아보지 못한다(`Invalid printer name`).

## 되돌리기

윈도우(관리자):

```powershell
Set-Printer -Name "<프린터>" -Shared $false
Remove-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers\RPC' -Name RpcProtocols; Restart-Service Spooler
Remove-LocalUser macprint
```

맥:

```bash
sudo lpadmin -x <대기열 이름>
sudo sed -i '' '/ mypc$/d' /etc/hosts
```
