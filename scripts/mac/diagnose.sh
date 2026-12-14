#!/bin/bash
# 맥에서 윈도우 공유 프린터 인쇄가 안 될 때 상태를 모은다. 비밀번호는 가린다.
# 사용: bash diagnose.sh --queue CanonE560_Windows --host mypc
set -uo pipefail
QUEUE="" HOST=""
while [ $# -gt 0 ]; do
  case "$1" in
    --queue) QUEUE="$2"; shift 2;;
    --host) HOST="$(echo "$2" | tr '[:upper:]' '[:lower:]')"; shift 2;;
    *) echo "알 수 없는 옵션: $1"; exit 2;;
  esac
done
[ -n "$QUEUE" ] || { echo "--queue 필수"; exit 2; }
redact() { sed -E 's#(smb://[^:/@]+):[^@]*@#\1:***@#g'; }
say() { printf '\n== %s ==\n' "$1"; }

say "대기열"
lpstat -l -p "$QUEUE" 2>&1 | redact
lpstat -v "$QUEUE" 2>&1 | redact
echo "auth-info-required: $(lpoptions -p "$QUEUE" 2>/dev/null | tr ' ' '\n' | grep '^auth-info-required' || echo '(없음, 주소에 계정이 들어가 있음)')"
lpstat -o "$QUEUE" 2>&1

say "이름 해석"
scutil --get ComputerName; scutil --get LocalHostName
if [ -n "$HOST" ]; then
  grep -E "[[:space:]]$HOST\$" /etc/hosts || echo "/etc/hosts 에 $HOST 없음"
  dscacheutil -q host -a name "$HOST"
  for a in $(dscacheutil -q host -a name "$HOST" | awk '/address/{print $2}'); do
    case "$a" in *:*) nc -6 -z -G 3 "$a" 445 && echo "445 OK $a" || echo "445 실패 $a";;
                 *)   nc -z -G 3 "$a" 445 && echo "445 OK $a" || echo "445 실패 $a";; esac
  done
fi

say "CUPS 로그 (smb 관련 최근 60줄)"
if [ -r /var/log/cups/error_log ]; then
  grep -iE 'smb|rpc_|STATUS_|Invalid printer|refused|Unable to connect|auth' /var/log/cups/error_log | tail -60 | redact
else
  echo "error_log 가 없습니다. 디버그 로그를 켜고 다시 인쇄한 뒤 실행하세요: sudo cupsctl --debug-logging"
fi

say "해석 힌트"
cat <<'EOF'
STATUS_LOGON_FAILURE         : 계정/비밀번호 불일치, 또는 이름이 다른 기기로 해석됨(Tailscale 이름 충돌 등)
rpc_open_printer ... error   : 윈도우 RpcProtocols=7 설정 후 스풀러 재시작
Invalid printer name         : 대기열 주소에 IPv6 리터럴 사용. 윈도우 컴퓨터 이름 + /etc/hosts 로 바꾸기
Connection refused / Unable  : 이름이 IPv4로 해석되어 방화벽에 막힘. /etc/hosts 에 IPv6 링크로컬 등록
Authentication required      : 대기열에 계정 없음. 주소에 계정 넣고 auth-info-required=none
자세한 표: docs/troubleshooting.md
EOF
