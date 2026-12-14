#!/bin/bash
# Read-only checks from the Mac to the Windows printer share. No sudo needed.
# Usage: mac-diagnose.sh <windows-host> [username] [cups-queue-name]
set -u
host=${1:?usage: mac-diagnose.sh <windows-host> [username] [cups-queue-name]}
user=${2:-}
queue=${3:-}

ok()   { printf '  \033[32mOK\033[0m   %s\n' "$*"; }
bad()  { printf '  \033[31mFAIL\033[0m %s\n' "$*"; }
info() { printf '  ..   %s\n' "$*"; }

echo "1. Name resolution: $host"
ips=$(dscacheutil -q host -a name "$host" | awk '/_address:/ {print $2}' | sort -u)
if [ -z "$ips" ]; then
  bad "$host does not resolve. Use the PC's LAN IPv4 address instead."
else
  for ip in $ips; do info "$host -> $ip"; done
  mine=$(ifconfig | awk '/inet6? / {sub(/%.*/,"",$2); print $2}')
  for ip in $ips; do
    ip_noscope=${ip%%%*}
    if printf '%s\n' "$mine" | grep -qxF "$ip_noscope"; then
      bad "$host resolves to THIS Mac ($ip). Another name (Tailscale MagicDNS, Bonjour) is shadowing the PC."
      info "Rename the Mac (scutil --set ComputerName/LocalHostName/HostName, Tailscale machine name) or use the PC's IPv4."
    fi
    case $ip in fe80:*) info "$ip is IPv6 link-local: CUPS URIs with [fe80::...%enX] tend to fail. Prefer IPv4." ;; esac
  done
fi
ts=/Applications/Tailscale.app/Contents/MacOS/Tailscale
command -v tailscale >/dev/null && ts=tailscale
if [ -x "$ts" ] || command -v "$ts" >/dev/null 2>&1; then
  self=$("$ts" status 2>/dev/null | awk 'NR==1 {print $2}')
  [ "$self" = "${host%%.*}" ] && bad "This Mac's Tailscale name is '$self', same as the PC. Rename one of them."
fi

echo "2. SMB port 445"
target=$(printf '%s\n' "$ips" | grep -v ':' | head -1); target=${target:-$host}
if nc -z -G 3 "$target" 445 2>/dev/null; then ok "$target:445 open"
else bad "$target:445 closed/refused. On the PC: File and Printer Sharing firewall rule, Private network profile."; fi

if [ -n "$user" ]; then
  echo "3. Login and share list as $user (asks for the Windows password)"
  if out=$(smbutil view "//$user@$host" 2>&1); then
    ok "login works"; printf '%s\n' "$out" | awk '/Printer/ {print "       printer share: " $1}'
  else
    bad "smbutil: $out"
    info "Use the short local username (C:\\Users\\<name>), not the Microsoft e-mail."
    info "'Windows Hello only' sign-in blocks the password until you sign in with it once."
  fi
fi

if [ -n "$queue" ]; then
  echo "4. CUPS queue $queue"
  lpstat -v "$queue" 2>&1 | sed -E 's#//[^/@]*@#//<cred>@#; s/^/       /'
  lpoptions -p "$queue" 2>/dev/null | tr ' ' '\n' | grep -E '^(auth-info-required|printer-state-reasons)=' | sed 's/^/       /'
  echo "   Last backend messages:"
  grep -E "^[^ ] \[[^]]+\] \[Job [0-9]+\] " /var/log/cups/error_log 2>/dev/null \
    | grep -E 'Authentication|Unable|refused|Invalid|NT_STATUS|Backend returned|Job completed' \
    | sed -E 's#//[^/@ ]*@#//<cred>@#' | tail -8 | sed 's/^/       /'
fi
