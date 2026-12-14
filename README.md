# ms-share-print-to-mac

Windows 11 PC에 USB로 꽂힌 프린터를 같은 네트워크의 Mac에서 쓰게 해 주는 Claude 스킬과 스크립트.

윈도우 공유 프린터를 맥에 붙이면 "Authentication required", "Connection refused", "Invalid printer name", "지원 코드 306" 같은 문구가 차례로 나온다. 한 번에 하나씩 원인이 다르다. 이 저장소는 그 순서를 실제로 다 밟은 기록과, 처음부터 그 지점들을 피해 가는 설치 절차를 담는다.

## 구성

| 경로 | 내용 |
|---|---|
| `SKILL.md` | Claude가 읽는 스킬 본문. 윈도우, 맥 순서와 막힐 때 판단 기준 |
| `scripts/windows/setup-share.ps1` | 윈도우(관리자): 프린터 공유, 방화벽, 스풀러 RPC, 인쇄 전용 계정 |
| `scripts/mac/add-printer.sh` | 맥: 이름 충돌 검사, `/etc/hosts`, 드라이버, 대기열 생성 |
| `scripts/mac/diagnose.sh` | 맥: 막혔을 때 상태 수집(비밀번호 가림) |
| `docs/troubleshooting.md` | 증상, 로그, 원인, 해결 표 |

## 스킬로 쓰기

Claude Code:

```bash
git clone https://github.com/hsol/ms-share-print-to-mac ~/.claude/skills/ms-share-print-to-mac
```

claude.ai 에서는 저장소를 zip으로 받아 설정 > 기능 > 스킬에서 올린다. 그다음 "윈도우 프린터를 맥에서 쓰게 해 줘"라고 하면 된다.

## 스크립트만 쓰기

윈도우 관리자 PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\windows\setup-share.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\windows\setup-share.ps1 -PrinterName "<프린터 이름>"
```

맥 터미널(윈도우 스크립트가 출력한 값 사용):

```bash
bash scripts/mac/add-printer.sh --host <윈도우이름> --share <공유이름> --user macprint \
  --ipv6 <fe80::...> --driver <드라이버 검색어> --verify
```

## 전제와 한계

- 확인한 환경: Windows 11 26H2, macOS 27, Canon PIXMA E560(USB), Canon 공식 macOS CUPS 드라이버
- 두 기기가 같은 L2 구간에 있어야 한다(IPv6 링크로컬 사용). 맥이 유선과 Wi-Fi를 같이 쓰면 윈도우와 같은 구간 인터페이스에 묶인다.
- 맥 대기열 설정 파일(`/etc/cups/printers.conf`, root 전용)에 인쇄 전용 계정의 비밀번호가 남는다. 그래서 MS 계정이 아닌 전용 로컬 계정을 쓴다.
- macOS는 PPD 드라이버를 이후 CUPS에서 지원 중단한다고 경고한다. 지금은 동작한다.

## 라이선스

MIT
