#!/bin/bash
# Add (or fix) a CUPS queue on the Mac that prints to a Windows-shared printer over SMB.
# Run in your own terminal: it asks for the Windows password, then sudo.
# Usage: mac-add-printer.sh <windows-host-or-ipv4> <share> <windows-username> [queue-name] [ppd-or-model-search]
#   e.g. mac-add-printer.sh 192.168.0.12 CanonE560 molmo CanonE560_Windows E560
set -euo pipefail
host=${1:?host}; share=${2:?share}; user=${3:?windows username}
queue=${4:-${share}_Windows}
model=${5:-$share}

# Percent-encode every byte outside the URI unreserved set. Passwords with @ : / # % ? &
# otherwise break the smb:// URI silently and CUPS just reports "Authentication required".
enc() { printf '%s' "$1" | perl -pe 's/([^A-Za-z0-9._~-])/sprintf("%%%02X", ord($1))/ge'; }

read -r -s -p "Windows password for $user@$host (not the PIN): " pw; echo

echo "Checking the login with smbutil..."
if ! smbutil view "//$(enc "$user"):$(enc "$pw")@$host" 2>/dev/null | grep -q "^$share .*Printer"; then
  echo "SMB login failed, or no printer share named '$share'. Run scripts/mac-diagnose.sh $host $user" >&2
  exit 1
fi

# Driver: a PPD file path, or the first installed model matching the search text.
if [ -f "$model" ]; then
  ppd=(-P "$model")
else
  m=$(lpinfo -m 2>/dev/null | grep -i -- "$model" | head -1 | awk '{print $1}')
  # "CanonE560" won't match "Canon E560 series"; retry with the model-number token (E560).
  [ -z "$m" ] && m=$(lpinfo -m 2>/dev/null | grep -i -- "$(printf '%s' "$model" | grep -oE '[A-Za-z]*[0-9]+[A-Za-z0-9]*' | tail -1 | sed -E 's/^(Canon|Epson|HP|Brother)//I')" | head -1 | awk '{print $1}')
  if [ -n "$m" ]; then ppd=(-m "$m"); else
    echo "No installed driver matches '$model'. Install the vendor's macOS driver, or pass a PPD path. Using generic PCL." >&2
    ppd=(-m drv:///sample.drv/generic.ppd)
  fi
fi

uri="smb://$(enc "$user"):$(enc "$pw")@$host/$(enc "$share")"
unset pw

# auth-info-required=none: credentials live in the URI (printers.conf is root-only, mode 600).
# With username,password CUPS holds every job and asks again, which is the loop we hit.
sudo lpadmin -p "$queue" -E -v "$uri" "${ppd[@]}" \
  -D "$share (Windows share)" -o auth-info-required=none -o printer-is-shared=false
sudo cupsenable "$queue"
sudo cupsaccept "$queue"
echo "Queue $queue ready: $(lpstat -v "$queue" | sed -E 's#//[^/@]*@#//<cred>@#')"
echo "Test: lp -d $queue <some.pdf>"
