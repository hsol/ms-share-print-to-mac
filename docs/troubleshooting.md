# 증상별 원인과 해결

2026년 12월, Windows 11 26H2(빌드 26300) PC에 USB로 연결된 Canon PIXMA E560을 macOS 27 맥에서 쓰려고 하면서 실제로 겪은 순서대로 적었다.
네트워크는 두 기기가 ISP DHCP로 공인 IPv4를 받는 구조였다. 서로 다른 /24에 있었지만 같은 L2 구간이라 IPv6 링크로컬로는 바로 통했다.

맥 대기열 창의 "지원 코드: 306 통신 에러가 발생했습니다" 문구는 Canon 드라이버가 백엔드 실패를 받으면 늘 띄운다. 원인은 작업 줄의 영어 상태 문구와 CUPS 로그로 판단한다.

| 순서 | 맥에서 본 증상 | 로그/확인 결과 | 원인 | 해결 |
|---|---|---|---|---|
| 1 | 윈도우에서 방화벽 규칙 추가가 조용히 실패 | 관리자 아님 | 일반 권한 셸 | 관리자 PowerShell(UAC)로 실행 |
| 2 | IPv4로 445 시간 초과 | 맥 IPv4가 윈도우 LocalSubnet(/24) 밖 | 방화벽 범위 | IPv4 범위를 넓히지 않고 IPv6 링크로컬 사용(LocalSubnet에 포함) |
| 3 | `smb://[fe80::...%25en9]/...` 대기열이 계정 창 없이 멈춤 | `smbutil` 이 이 주소를 `Invalid argument` 로 거부 | 맥 SMB 도구의 IPv6 리터럴 처리 | 이름 기반 주소로 |
| 4 | Finder에서 MS 계정 이메일 입력 시 창이 흔들림 | 로그인 실패 | SMB 사용자 이름으로 이메일이 안 먹음 | 로컬 사용자 이름 사용 |
| 5 | Finder에서 로컬 사용자 이름 입력 시 "사용자 계정에 대한 접근이 거부되었습니다" | `smbutil view //user@host` 는 공유 목록 표시 | 로그인은 성공, Finder가 열 디스크 공유가 없음 | 정상. 확인은 `smbutil view` 로 |
| 6 | "Authentication required" | `auth-info-required=username,password` | 대기열에 계정 없음, 계정 입력 창도 뜨지 않음 | 주소에 계정 넣고 `-o auth-info-required=none`. 주소를 바꾸면 이 값이 되돌아가니 같은 명령에 함께 넣는다 |
| 7 | `smb://host.local/...` 에서 "Connection refused", "Unable to connect to printer" | `<이름>.local` 이 IPv4로 먼저 해석 | CUPS smb 백엔드는 IPv4로 붙고 방화벽에 막힘 | `/etc/hosts` 에 `fe80::...%en9 <윈도우이름>` |
| 8 | "Unable to connect to printer" | `rpc_open_printer: RPC error 0x16c9a034` | Windows 11 22H2부터 스풀러가 named pipe RPC 차단 | `RpcProtocols=7` 후 스풀러 재시작 |
| 9 | "Invalid printer name" | 스풀러까지 도달 | 프린터 이름이 `\\[fe80::...]\share` 로 전달돼 윈도우가 자기 프린터로 인식 못 함 | 대기열 주소를 윈도우 컴퓨터 이름으로 |
| 10 | 이름으로 바꾼 뒤 "Authentication required" | `STATUS_LOGON_FAILURE` | 맥의 Tailscale 이름이 윈도우 이름과 같아 MagicDNS가 맥 자신(100.x)도 돌려줌 | 맥의 Tailscale 이름, 컴퓨터 이름 변경 |
| 11 | 계속 "Authentication required" | `STATUS_LOGON_FAILURE`, `smbutil` 은 같은 비밀번호로 성공 | MS 계정 비밀번호의 특수문자가 대기열 주소의 URI 인코딩에서 깨짐 | 영문, 숫자 비밀번호의 인쇄 전용 로컬 계정 |

11번까지 하고 인쇄가 됐다.

## 효과를 확인하지 못한 시도

- "Microsoft 계정에 대해 Windows Hello 로그인만 허용" 끄기: 이 PC는 켜져 있었고 꺼서 MS 비밀번호로 다시 로그인했다. 이후 로컬 사용자 이름 로그인이 통과했지만, 최종 해결은 별도 로컬 계정이라 이 설정이 필요했는지는 확인하지 못했다. 전용 로컬 계정을 쓰면 상관없다.

## 로그 보는 법

```bash
sudo cupsctl --debug-logging
# 다시 인쇄
sudo grep -iE 'smb|rpc_|STATUS_' /var/log/cups/error_log | tail -40
sudo cupsctl --no-debug-logging
```

윈도우에서 작업 도착 여부:

```powershell
Get-PrintJob -PrinterName "<프린터 이름>"
```

## 실제 CUPS 로그 발췌

마지막 구간(9번 이후)의 `error_log` 다. 자격 증명은 지웠다.

```
I [14/Dec/2026:12:00:19 +0900] Setting CanonE560_Windows device-uri to "smb://<PC>/CanonE560" (was "smb://[fe80::...%25en9]/CanonE560".)
E [14/Dec/2026:12:00:35 +0900] [Job 63] Authentication required
D [14/Dec/2026:12:00:35 +0900] [Job 63] ATTR: auth-info-required=username,password
I [14/Dec/2026:12:02:57 +0900] [Job 63] Backend returned status 2 (authentication required)
E [14/Dec/2026:12:07:36 +0900] [Job 64] Authentication required
E [14/Dec/2026:12:10:50 +0900] [Job 65] Authentication required
I [14/Dec/2026:12:11:58 +0900] Printer "CanonE560_Windows" modified by "root".
D [14/Dec/2026:12:12:46 +0900] [Job 66] smb backend (PID=64504) exited with no errors
I [14/Dec/2026:12:12:46 +0900] [Job 66] Job completed.
```

12:11:58 의 변경이 인쇄 전용 계정(영문, 숫자 비밀번호)과 `auth-info-required=none` 을 함께 넣은 `lpadmin` 이다.
