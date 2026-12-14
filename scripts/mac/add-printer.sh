#!/bin/bash
# 윈도우가 SMB로 공유한 프린터를 맥 CUPS 대기열로 추가한다.
# 윈도우 IPv6 링크로컬 주소에 윈도우 컴퓨터 이름을 /etc/hosts 로 붙여서 IPv4 변화와 서브넷 차이를 피한다.
#
# 사용:
#   bash add-printer.sh --host mypc --share CanonE560 --user macprint \
#        --ipv6 fe80::1234:5678:9abc:def0 --driver E560 [--iface en9] [--queue NAME] [--verify]
set -euo pipefail

HOST="" SHARE="" USER_NAME="macprint" IPV6="" IFACE="" DRIVER="" QUEUE="" VERIFY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --host) HOST="$(echo "$2" | tr '[:upper:]' '[:lower:]')"; shift 2;;
    --share) SHARE="$2"; shift 2;;
    --user) USER_NAME="$2"; shift 2;;
    --ipv6) IPV6="${2%%%*}"; shift 2;;
    --iface) IFACE="$2"; shift 2;;
    --driver) DRIVER="$2"; shift 2;;
    --queue) QUEUE="$2"; shift 2;;
    --verify) VERIFY=1; shift;;
    -h|--help) sed -n '2,8p' "$0"; exit 0;;
    *) echo "알 수 없는 옵션: $1"; exit 2;;
  esac
done
[ -n "$HOST" ] && [ -n "$SHARE" ] && [ -n "$IPV6" ] && [ -n "$DRIVER" ] || { echo "--host --share --ipv6 --driver 는 필수입니다. --help 참고"; exit 2; }
QUEUE="${QUEUE:-${SHARE}_Windows}"

say() { printf '\n== %s ==\n' "$1"; }
die() { printf '\n[중단] %s\n' "$1" >&2; exit 1; }

say "1. 윈도우에 닿는 인터페이스 찾기"
if [ -z "$IFACE" ]; then
  for i in $(ifconfig -l); do
    case "$i" in lo*|gif*|stf*|utun*|awdl*|llw*|anpi*|ap*|bridge*) continue;; esac
    if nc -6 -z -G 2 "$IPV6%$i" 445 >/dev/null 2>&1; then IFACE="$i"; break; fi
  done
fi
[ -n "$IFACE" ] || die "어떤 인터페이스로도 $IPV6 445에 닿지 않습니다. 같은 네트워크(유선/무선 구간)인지, 윈도우 방화벽 '파일 및 프린터 공유'가 켜졌는지 확인하세요."
nc -6 -z -G 3 "$IPV6%$IFACE" 445 || die "$IFACE 로 445 연결 실패"
echo "인터페이스 $IFACE 로 445 연결 확인"

say "2. 이름 충돌 검사"
for k in ComputerName LocalHostName HostName; do
  v="$(scutil --get "$k" 2>/dev/null | tr '[:upper:]' '[:lower:]' || true)"
  if [ "$v" = "$HOST" ] || [ "$v" = "$HOST.local" ]; then
    die "이 맥의 $k 가 윈도우 이름($HOST)과 같습니다. 맥 이름을 바꾸세요: sudo scutil --set $k ${HOST}-mac"
  fi
done
TS=/Applications/Tailscale.app/Contents/MacOS/Tailscale
command -v tailscale >/dev/null 2>&1 && TS="$(command -v tailscale)"
if [ -x "$TS" ]; then
  me="$("$TS" status --self --json 2>/dev/null | python3 -c 'import json,sys;print(json.load(sys.stdin)["Self"]["HostName"].lower())' 2>/dev/null || true)"
  if [ "$me" = "$HOST" ]; then
    die "Tailscale에서 이 맥 이름이 $HOST 입니다. MagicDNS가 이 이름을 맥 자신으로 돌려서 로그인이 실패합니다. 바꾸세요: $TS set --hostname=${HOST}-mac"
  fi
fi
echo "충돌 없음"

say "3. /etc/hosts 에 $HOST 등록 (관리자 암호 필요)"
LINE="$IPV6%$IFACE $HOST"
if grep -qE "[[:space:]]$HOST\$" /etc/hosts; then
  sudo sed -i '' -E "/[[:space:]]$HOST\$/d" /etc/hosts
fi
echo "$LINE" | sudo tee -a /etc/hosts >/dev/null
sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder 2>/dev/null || true
echo "추가: $LINE"
dscacheutil -q host -a name "$HOST" | sed 's/^/  /'

say "4. 드라이버 찾기"
PPD="$(lpinfo -m 2>/dev/null | grep -i -- "$DRIVER" | head -1 | awk '{print $1}')"
[ -n "$PPD" ] || die "'$DRIVER' 에 맞는 드라이버가 없습니다. 제조사 macOS 드라이버(CUPS/PPD)를 설치한 뒤 다시 실행하세요. 확인: lpinfo -m | grep -i $DRIVER"
echo "드라이버: $PPD"

say "5. 대기열 만들기"
read -r -s -p "$USER_NAME 의 윈도우 비밀번호: " PW; echo
case "$PW" in
  *[!A-Za-z0-9]*) die "비밀번호에 영문, 숫자 외 문자가 있습니다. 대기열 주소에서 깨져 STATUS_LOGON_FAILURE 가 납니다. 윈도우에서 영문, 숫자 비밀번호로 바꾼 뒤 다시 실행하세요.";;
esac
sudo lpadmin -p "$QUEUE" -E \
  -v "smb://$USER_NAME:$PW@$HOST/$SHARE" \
  -m "$PPD" \
  -D "$SHARE (Windows $HOST)" \
  -o auth-info-required=none
PW=""
sudo cupsenable "$QUEUE"; sudo cupsaccept "$QUEUE"
lpstat -p "$QUEUE"

if [ "$VERIFY" = 1 ]; then
  say "6. 로그인 확인 (같은 비밀번호 입력)"
  smbutil view "//$USER_NAME@$HOST" || die "smbutil 로그인 실패. 계정 이름과 비밀번호를 확인하세요."
fi

say "완료"
echo "아무 문서나 Cmd+P 로 '$SHARE (Windows $HOST)' 에 인쇄해 보세요."
echo "안 나오면: bash diagnose.sh --queue $QUEUE --host $HOST"
