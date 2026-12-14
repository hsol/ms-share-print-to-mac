---
name: ms-share-print-to-mac
description: Print from a Mac to a USB printer plugged into a Windows 11 PC, over SMB printer sharing. Use when the user wants a Mac to print to a printer shared from a Windows PC, or when such a queue fails with "Authentication required", "Invalid printer name", "Unable to connect to printer", "Connection refused", Canon support code 306, or Finder saying access to the Windows server was denied.
---

# Windows-shared printer on a Mac

Two machines, two scripts. The Windows side needs an administrator PowerShell on the PC; the
Mac side needs the Windows password and `sudo`, so the user runs both scripts in their own
terminal. You run the read-only diagnose script yourself and read the results.

## Steps

1. **Windows PC** (user runs it, as administrator):
   `powershell -ExecutionPolicy Bypass -File scripts\windows-setup.ps1`
   It shares the printer, opens File and Printer Sharing in the firewall, sets
   `RpcProtocols=7` (named pipes for print RPC, which macOS needs on Windows 11 22H2+),
   restarts the spooler, and prints host, IPv4, share name and the username to use.
   If it warns about "Windows Hello only" sign-in: the user turns that off in
   Settings > Accounts > Sign-in options, signs out, and signs in once with the password.
   Until then the network rejects the Microsoft account password.

2. **Diagnose from the Mac** (you can run this; it asks for the password only if a username is given):
   `scripts/mac-diagnose.sh <host> [username] [queue]`
   Fix every FAIL before step 3. Read the table below for what each one means.

3. **Add the queue** (user runs it, it asks for the Windows password and sudo):
   `scripts/mac-add-printer.sh <host-or-ipv4> <share> <username> [queue] [model-search]`
   It percent-encodes the credentials into `smb://user:pass@host/share`, picks the installed
   vendor driver, and sets `auth-info-required=none`. Then print a test page.

## Rules learned the hard way

- **Username**: the short local name (the folder under `C:\Users`), not the Microsoft account e-mail.
  The password is the Microsoft account password, never the PIN.
- **Special characters in the password** must be percent-encoded in the URI. Unencoded `@ : / # %`
  produce a plain "Authentication required" with no other hint.
- **`auth-info-required=none`** once the credentials are in the URI. Left at `username,password`,
  CUPS holds each job for credentials and the job loops on "Authentication required".
- **Host name collisions**: if the Mac shares a name with the PC (Bonjour name, Tailscale machine
  name with MagicDNS), the queue's host resolves to the Mac itself and the job ends in
  "Connection refused". Rename the Mac (`scutil --set ComputerName|LocalHostName|HostName`, and the
  Tailscale machine name) or use the PC's IPv4.
- **Avoid IPv6 link-local URIs** such as `smb://[fe80::...%en9]/Share`. Use a name or IPv4.
- In `cmd`, `Restart-Service` does not exist: use `net stop spooler && net start spooler`, or PowerShell.

## Symptom table

| Mac shows | Cause | Fix |
|---|---|---|
| Canon "support code 306" | Driver's generic message for any backend failure | Read the line under the job name, then this table |
| Authentication required | Wrong username form, PIN or Hello-only sign-in, unencoded password, or `auth-info-required=username,password` | Steps 1 and 3 |
| Invalid printer name | Share name in the URI differs from the Windows share name | `smbutil view //user@host`, use the listed name |
| Unable to connect to printer | Port 445 blocked, PC asleep, or link-local IPv6 URI | Firewall rule, IPv4 URI |
| Connection refused | Host name resolves to the Mac itself | Rename the Mac or use IPv4 |
| Finder: access to the account denied | Username is the e-mail, or Hello-only sign-in | Short local name, sign in with password once |

## Debug logging

`sudo cupsctl --debug-logging` makes `/var/log/cups/error_log` show backend detail. Turn it off
afterwards with `sudo cupsctl --no-debug-logging`.
