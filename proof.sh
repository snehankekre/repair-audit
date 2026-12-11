#!/bin/bash
# proof.sh: raw evidence to show at the counter. Plain macOS commands, raw output, nothing summarised.
# Every block prints the exact command first, so the shop (or anyone) can type it again and get the
# same lines. Photograph the screen with your phone. Read only.
#
#   sudo bash proof.sh <account> "2026-12-10 09:00"
#
# This one does read the unified log, so it takes a few minutes. Run check.sh first: it tells you
# whether there is anything worth proving.
# Saves the same output to ~/repair-audit/proof-<time>.txt with a SHA-256 beside it.

set -u
U="${1:?account the shop used, e.g. test}"
SINCE="${2:?when the Mac left your hands, e.g. \"2026-12-10 09:00\"}"
[ "${#SINCE}" -eq 16 ] && SINCE="$SINCE:00"
ME="${SUDO_USER:-$(stat -f%Su /dev/console)}"
H="$(dscl . -read /Users/"$ME" NFSHomeDirectory | awk '{print $2}')"
mkdir -p "$H/repair-audit"
OUT="$H/repair-audit/proof-$(date +%Y%m%d-%H%M%S).txt"
c() { printf '\n\033[1m$ %s\033[0m\n' "$*"; bash -c "$*" 2>&1; }

{
echo "now: $(date)   window from: $SINCE   account: $U"
c "dscl . -read /Users/$U RealName UniqueID NFSHomeDirectory"
c "dscl . -read /Groups/admin GroupMembership"
c "stat -f 'account created: %SB' /var/db/dslocal/nodes/Default/users/$U.plist"
c "last | grep -E '^($U|$ME) ' | head -20"
c "log show --style syslog --start '$SINCE' --predicate 'process == \"loginwindow\"' --info | grep -iE '$U' | grep -iE 'login|logout|session' | head -20"
c "log show --style syslog --start '$SINCE' --predicate 'process == \"sudo\"' | grep -E 'COMMAND' | head -30"
c "log show --style syslog --start '$SINCE' --predicate 'subsystem == \"com.apple.TCC\" AND eventMessage CONTAINS \"auth_value\"' | head -20"
c "log show --style syslog --start '$SINCE' --predicate 'process == \"diskarbitrationd\"' | grep -i mounted | head -10"
c "find /Users/$U -type f -newermt '$SINCE' -not -path '*/Library/Caches/*' -exec stat -f '%Sm  %N' {} + | sort | head -60"
c "cat /Users/$U/.zsh_history /Users/$U/.bash_history 2>/dev/null | tail -50"
c "find /Library/LaunchAgents /Library/LaunchDaemons /Library/PrivilegedHelperTools -newermt '$SINCE'"
c "profiles list -all"
} 2>&1 | tee "$OUT"
shasum -a 256 "$OUT" | tee "$OUT.sha256"
chown "$ME" "$OUT" "$OUT.sha256"
echo
echo "Saved $OUT (SHA-256 above). Photograph this screen too."
