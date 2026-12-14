# ms-share-print-to-mac

윈도우 11 PC에 USB로 꽂힌 프린터를 SMB 공유로 맥에서 쓰게 해주는 Claude Code 스킬과 스크립트다.

## 설치

```bash
git clone https://github.com/hsol/ms-share-print-to-mac ~/.claude/skills/ms-share-print-to-mac
```

Claude Code에서 "윈도우에 꽂힌 프린터를 맥에서 쓰고 싶어"라고 말하면 스킬이 잡힌다. Claude 없이 쓰려면 `scripts/` 의 세 파일을 순서대로 실행하면 된다.

| 순서 | 어디서 | 파일 | 하는 일 |
|---|---|---|---|
| 1 | 윈도우, 관리자 PowerShell | `windows-setup.ps1` | 프린터 공유, 방화벽, `RpcProtocols=7`, 스풀러 재시작, 맥에 넣을 값 출력 |
| 2 | 맥 | `mac-diagnose.sh` | 이름 해석, 445 포트, SMB 로그인, CUPS 로그 점검 (읽기만 함) |
| 3 | 맥 | `mac-add-printer.sh` | 자격 증명을 인코딩해 큐를 만들고 `auth-info-required=none` 설정 |

## 2026년 12월 14일 장애 기록

이 스킬은 아래 한 번의 삽질에서 나왔다.

### 환경

- 프린터 Canon E560, 윈도우 11 PC에 USB로 연결
- 윈도우는 마이크로소프트 계정으로 로그인, "Windows Hello 로그인만 허용" 켜져 있음
- 맥은 같은 공유기 아래, Tailscale 사용 중
- 맥 CUPS 큐 이름 `CanonE560_Windows`

### 증상

맥 인쇄 대기열에는 내내 Canon 지원 코드 306("통신 에러")만 떴다. 이 문구는 드라이버가 어떤 실패든 같은 말로 보여주는 것이라 원인을 알려주지 않는다. 진짜 단서는 작업 이름 아래 작은 줄에 있었고, 시도할 때마다 바뀌었다.

| 맥에 뜬 메시지 | 당시 상태 |
|---|---|
| Unable to connect to printer | 큐 주소가 IPv6 링크 로컬 `smb://[fe80::...%en9]/CanonE560` |
| Invalid printer name | 주소와 공유 이름이 어긋난 상태 |
| Connection refused | 맥의 Tailscale 이름이 PC 이름과 같아서, 그 이름이 맥 자신을 가리킬 수 있었음 |
| Authentication required | 주소를 `smb://<PC이름>/CanonE560` 으로 바꾼 뒤 계속 |

Finder로 `smb://<PC이름>.local` 에 붙어도 막혔다. 마이크로소프트 계정 이메일을 넣으면 창이 좌우로 흔들리며 거절했고, 로컬 계정 이름을 넣으면 "사용자 계정에 대한 접근이 거부되었습니다"가 떴다.

### 로그

`sudo cupsctl --debug-logging` 을 켠 뒤 `/var/log/cups/error_log` 에서 본 줄이다. 자격 증명은 지웠다.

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

### 해본 것

윈도우 쪽

- `net stop spooler && net start spooler` 로 스풀러 재시작
- `reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Printers\RPC" /v RpcProtocols /t REG_DWORD /d 7 /f` 로 인쇄 RPC에 named pipe 허용. 윈도우 11 22H2부터 기본이 TCP 전용이라 맥과 Samba 계열 클라이언트가 막힌다.
- cmd 에서 `Restart-Service Spooler -Force` 를 쳤다가 "명령이 아닙니다"를 봤다. PowerShell 명령이다.
- 설정 > 계정 > 로그인 옵션에서 "Windows Hello 로그인만 허용"을 끄고, 마이크로소프트 계정 비밀번호로 한 번 로그인했다. 이걸 하기 전에는 네트워크 로그인이 비밀번호를 받지 않는다.

맥 쪽

- 맥 이름을 Tailscale, 컴퓨터 이름, 로컬 호스트 이름, SSH 별칭 모두 `<PC이름>-mac` 으로 바꿔 이름 충돌을 없앴다.
- `smbutil view //<로컬계정>@<PC이름>.local` 로 로그인과 공유 목록을 확인했다. `CanonE560  Printer` 가 보였으니 계정과 공유는 정상이었다.
- 비밀번호에 특수문자가 있었다. URI 에 넣을 때는 퍼센트 인코딩을 해야 한다.
- `sudo lpadmin -p CanonE560_Windows -o auth-info-required=none && cupsenable CanonE560_Windows` 를 실행한 직후 Job 66 이 나왔다.

### 결론

막힌 지점은 다섯 군데였다.

- 윈도우 11 의 인쇄 RPC 가 TCP 전용 (`RpcProtocols=7`)
- Hello 전용 로그인 때문에 비밀번호 네트워크 로그인 불가
- 사용자 이름은 이메일 대신 로컬 계정 이름
- 맥과 PC 의 이름 충돌, 그리고 IPv6 링크 로컬 주소
- 자격 증명을 URI 에 넣은 뒤에도 남아 있던 `auth-info-required=username,password`

로그상 성공 직전에 바뀐 것은 `auth-info-required=none` 하나였다. 나머지가 먼저 풀려 있어야 그 한 줄이 효과를 낸다. 스크립트는 이 순서를 그대로 따른다.

## 주의

`mac-add-printer.sh` 는 윈도우 비밀번호를 CUPS 큐 주소에 넣는다. 이 주소는 root 만 읽을 수 있는 `/etc/cups/printers.conf` 에 저장된다. 윈도우 비밀번호를 바꾸면 스크립트를 다시 돌리면 된다.

조사가 끝나면 `sudo cupsctl --no-debug-logging` 으로 디버그 로그를 끈다.
