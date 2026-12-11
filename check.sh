#!/bin/bash
# check.sh: what did the repair shop do to this Mac? Run it at the counter, before you pay.
# Read only. Seconds, not minutes.
#
#   sudo bash check.sh --since "2026-12-10 09:00" [--account test] [--baseline ~/repair-audit/baseline-...]
#
#   --since     when the Mac left your hands (local time). Required.
#   --account   the account the shop asked you to create. Default: every local account other than yours.
#   --baseline  folder written by baseline.sh. Default: the newest one in ~/repair-audit/.
#
# Why it is fast: it never parses the unified log. `log show` has to decompress a full day of
# tracev3 files whatever predicate you give it, which takes minutes. Every check here reads a
# small file or database directly, and they all run in parallel. The log is not lost: in the first
# second the script starts `log collect`, which copies the raw log into the output folder, so
# proof.sh or `log show --archive` can answer the slow questions later even after macOS rotates it.
#
# Output: ~/repair-audit/check-<time>/ with one file per check, SUMMARY.txt and SHA256SUMS.txt.

set -u
SINCE=""; ACCT=""; BASE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --since) SINCE="$2"; shift 2 ;;
    --account) ACCT="$2"; shift 2 ;;
    --baseline) BASE="$2"; shift 2 ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    *) echo "unknown option: $1"; exit 2 ;;
  esac
done
[ -n "$SINCE" ] || { echo "usage: sudo bash check.sh --since \"YYYY-MM-DD HH:MM\""; exit 2; }
[ "${#SINCE}" -eq 16 ] && SINCE="$SINCE:00"
[ "$(id -u)" = 0 ] || echo "note: not root. Other accounts' homes, profiles and system databases will be partial."

HERE="$(cd "$(dirname "$0")" && pwd)"
ME="${SUDO_USER:-$(stat -f%Su /dev/console)}"
H="$(dscl . -read /Users/"$ME" NFSHomeDirectory | awk '{print $2}')"
[ -n "$BASE" ] || BASE="$(ls -1d "$H"/repair-audit/baseline-* 2>/dev/null | tail -1)"
others="$(dscl . -list /Users UniqueID | awk -v me="$ME" '$2>=501 && $1!=me {print $1}')"
[ -n "$ACCT" ] || ACCT="$others"
D="$H/repair-audit/check-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$D"
T0=$(date +%s)

# Preserve the log first, in the background: a raw copy, no parsing.
( log collect --start "$SINCE" --output "$D/system_logs.logarchive" > "$D/zz-log-collect.txt" 2>&1 ) &
LOGPID=$!

run() { local n="$1"; shift; { printf '$ %s\n' "$*"; bash -c "$*" 2>&1; } > "$D/$n.txt"; }

run 01-accounts "dscl . -list /Users UniqueID | awk '\$2>=500'; echo; dscl . -read /Groups/admin GroupMembership; echo; for u in \$(dscl . -list /Users UniqueID | awk '\$2>=501{print \$1}'); do echo \"\$u: creationTime \$(dscl . -readpl /Users/\$u accountPolicyData creationTime 2>/dev/null | awk '{print \$2}'), home folder born \$(stat -f %SB /Users/\$u 2>/dev/null), record file born \$(stat -f %SB /var/db/dslocal/nodes/Default/users/\$u.plist)\"; done" &
run 02-logins "last | head -30" &
for u in $ACCT; do
  run "03-files-$u" "find /Users/$u -type f -newermt '$SINCE' -not -path '*/Library/Caches/*' -not -path '*/Library/Containers/*' -exec stat -f '%Sm  %N' {} + 2>/dev/null | sort | head -200" &
  run "04-shell-$u" "cat /Users/$u/.zsh_history /Users/$u/.bash_history 2>/dev/null | tail -100" &
  run "05-safari-$u" "sqlite3 -readonly /Users/$u/Library/Safari/History.db \"select datetime(visit_time+978307200,'unixepoch','localtime'), url from history_visits v join history_items i on i.id=v.history_item order by visit_time\" | tail -80" &
done
run 06-quarantine "for u in $ACCT $ME; do echo \"== \$u\"; sqlite3 -readonly /Users/\$u/Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2 \"select datetime(LSQuarantineTimeStamp+978307200,'unixepoch','localtime'), LSQuarantineAgentName, LSQuarantineDataURLString from LSQuarantineEvent where LSQuarantineTimeStamp > strftime('%s','$SINCE','utc')-978307200\" 2>&1; done" &
run 07-installs "python3 -c 'import plistlib; [print(e.get(\"date\"), e.get(\"displayName\"), e.get(\"processName\")) for e in plistlib.load(open(\"/Library/Receipts/InstallHistory.plist\",\"rb\"))[-20:]]'; echo; find /Applications -maxdepth 1 -newermt '$SINCE' 2>/dev/null" &
run 08-persistence "find /Library/LaunchAgents /Library/LaunchDaemons /Library/PrivilegedHelperTools $H/Library/LaunchAgents /Library/StartupItems -newermt '$SINCE' 2>/dev/null; for u in $ACCT; do find /Users/\$u/Library/LaunchAgents -newermt '$SINCE' 2>/dev/null; done; echo; profiles list -all 2>&1 | head -20; echo; systemsetup -getremotelogin 2>&1; launchctl print system/com.apple.screensharing 2>&1 | head -2; echo; find /etc/hosts /etc/sudoers /etc/sudoers.d -newermt '$SINCE' 2>/dev/null" &
run 09-yours-touched "find '$H' -xdev -type f \\( -newerct '$SINCE' -o -newerat '$SINCE' \\) \\( -path '*/.ssh/*' -o -path '*/Keychains/*' -o -path '*/Documents/*' -o -path '*/Desktop/*' -o -path '*/Library/Messages/*' -o -path '*Cookies*' -o -path '*/Login Data*' ${EXTRA_PATHS:+-o -path '*$EXTRA_PATHS*'} \\) -not -path '*/.git/*' -exec stat -f 'mod %Sm  read %Sa  %N' {} + 2>/dev/null | sort | tail -100" &
run 10-app-usage "sqlite3 -readonly /private/var/db/CoreDuet/Knowledge/knowledgeC.db \"select datetime(ZSTARTDATE+978307200,'unixepoch','localtime'), ZVALUESTRING from ZOBJECT where ZSTREAMNAME='/app/usage' and ZSTARTDATE > strftime('%s','$SINCE','utc')-978307200 order by ZSTARTDATE\" 2>&1 | tail -100" &
run 11-hardware "system_profiler -detailLevel mini SPHardwareDataType SPNVMeDataType SPPowerDataType SPMemoryDataType SPDisplaysDataType SPCameraDataType SPAudioDataType SPBluetoothDataType SPCardReaderDataType 2>&1" &
for p in $(jobs -p); do [ "$p" = "$LOGPID" ] || wait "$p" 2>/dev/null; done

# Hardware: compare with the baseline. Battery cycles and SSD writes can only go up.
hw="$D/11-hardware.txt"
val() { awk -F': ' -v k="$1" '$0 ~ k {print $2; exit}' "$hw"; }
{
  if [ -n "$BASE" ] && [ -f "$BASE/baseline.env" ]; then
    # shellcheck disable=SC1091
    . "$BASE/baseline.env"
    echo "baseline: $BASE (taken $TAKEN)"
    chk() { if [ "$3" = "$2" ]; then echo "SAME     $1: $3"; else echo "CHANGED  $1: was ${2:-?}, now ${3:-<missing>}"; fi; }
    chk "Serial"        "$SERIAL"         "$(ioreg -c IOPlatformExpertDevice -d 2 | awk -F'"' '/IOPlatformSerialNumber/{print $4}')"
    chk "Model"         "$MODEL"          "$(val 'Model Identifier')"
    chk "Chip"          "$CHIP"           "$(val 'Chip:')"
    chk "Memory"        "$MEMORY"         "$(val '^ *Memory:')"
    chk "SSD model"     "$SSD_MODEL"      "$(val 'Model: APPLE SSD')"
    chk "Bluetooth"     "$BLUETOOTH_CHIP" "$(val '^ *Chipset: ')"
    now=$(val 'Cycle Count')
    if [ -n "$now" ] && [ -n "$BATTERY_CYCLES" ] && [ "$now" -ge "$BATTERY_CYCLES" ] && [ "$now" -le $((BATTERY_CYCLES + 5)) ]; then
      echo "SAME     Battery cycles: $BATTERY_CYCLES -> $now (same battery)"
    else
      echo "CHANGED  Battery cycles: $BATTERY_CYCLES -> ${now:-?} (a new battery starts near 0)"
    fi
    echo "         Battery condition: $(val 'Condition'), $(val 'Maximum Capacity') (before: $BATTERY_CONDITION, $BATTERY_MAX)"
  else
    echo "no baseline found: hardware values below are for the record only (run baseline.sh before the next repair)"
    for k in 'Model Identifier' 'Chip:' '^ *Memory:' 'Model: APPLE SSD' '^ *Chipset: ' 'Cycle Count' 'Maximum Capacity'; do
      echo "         $(grep -m1 -E "$k" "$hw" | sed 's/^ *//')"
    done
  fi
} > "$D/00-hardware.txt"

# Name the things that are known repair or diagnostic tools (known-tools.tsv), so a reviewer
# can tell "their fan helper" from "something unknown".
{
  grep -hE '^/' "$D/08-persistence.txt" | while read -r f; do
    id="$(basename "$f" .plist)"
    hit="$(awk -F'\t' -v id="$id" '$1==id {print $2" ("$3")"}' "$HERE/known-tools.tsv" 2>/dev/null)"
    if [ -n "$hit" ]; then echo "KNOWN    $f: $hit"; else echo "LOOK     $f: not in known-tools.tsv"; fi
    [ -e "$f" ] && codesign -dv "$f" 2>&1 | grep -E 'Identifier|TeamIdentifier|Timestamp' | sed 's/^/         /'
  done
} > "$D/00-persistence-named.txt"

{
  echo "repair-audit check on $(hostname -s), $(date '+%Y-%m-%d %H:%M'), window from $SINCE, accounts checked: ${ACCT:-<none>}"
  echo "took $(( $(date +%s) - T0 ))s (the log copy keeps going in the background)"
  echo
  cat "$D/00-hardware.txt"; echo
  for u in $ACCT; do
    # The record file under dslocal is rewritten on changes, so its birth time drifts. accountPolicyData's
    # creationTime (seconds since 1970) and the home folder's birth time are the ones to trust.
    ct="$(dscl . -readpl /Users/"$u" accountPolicyData creationTime 2>/dev/null | awk '{print $2}')"
    if [ -n "$ct" ]; then c="$(date -r "${ct%.*}" '+%b %e %H:%M:%S %Y')"; else c="$(stat -f '%SB' /Users/"$u" 2>/dev/null)"; fi
    echo "ACCOUNT  $u: created ${c:-?}, admin: $(dscl . -read /Groups/admin GroupMembership 2>/dev/null | grep -qw "$u" && echo yes || echo no), files changed since drop-off: $(($(wc -l < "$D/03-files-$u.txt") - 1)), shell history lines: $(($(wc -l < "$D/04-shell-$u.txt") - 1))"
  done
  echo
  cat "$D/00-persistence-named.txt"
  grep -q 'There are no configuration profiles' "$D/08-persistence.txt" && echo "OK       no configuration profiles (no MDM)" || echo "LOOK     configuration profiles present: see 08-persistence.txt"
  grep -q 'Remote Login: Off' "$D/08-persistence.txt" && echo "OK       Remote Login (SSH) off" || echo "LOOK     Remote Login: see 08-persistence.txt"
  echo "READ     09-yours-touched.txt: $(($(wc -l < "$D/09-yours-touched.txt") - 1)) of your sensitive files changed or read since drop-off"
  echo
  echo "Each file shows the exact command on its first line, so anyone can type it again and get the same output."
} > "$D/SUMMARY.txt"

cat "$D/SUMMARY.txt"
shasum -a 256 "$D"/*.txt > "$D/SHA256SUMS.txt"
chown -R "$ME" "$D"
echo
echo "Saved $D (SUMMARY.txt, one file per check, SHA256SUMS.txt)."
echo "The log archive is still copying: leave the Mac awake for a couple of minutes."
