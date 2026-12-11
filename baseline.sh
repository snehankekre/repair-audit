#!/bin/bash
# baseline.sh: record what this Mac looks like before it goes to a repair shop.
# Run it the morning you drop the Mac off. Takes a few seconds. Read only.
#
#   sudo bash baseline.sh
#
# Writes ~/repair-audit/baseline-<time>/ : a hardware fingerprint (baseline.env) and lists of
# accounts, launch agents and daemons, privileged helpers, profiles and system extensions.
# check.sh compares against it after pickup. Nothing leaves the Mac.

set -u
ME="${SUDO_USER:-$(stat -f%Su /dev/console)}"
H="$(dscl . -read /Users/"$ME" NFSHomeDirectory | awk '{print $2}')"
D="$H/repair-audit/baseline-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$D"
[ "$(id -u)" = 0 ] || echo "note: not root, so profiles and some lists will be partial (run with sudo)"

hw="$(system_profiler -detailLevel mini SPHardwareDataType SPNVMeDataType SPPowerDataType SPBluetoothDataType 2>/dev/null)"
printf '%s\n' "$hw" > "$D/hardware.txt"
val() { printf '%s\n' "$hw" | awk -F': ' -v k="$1" '$0 ~ k {print $2; exit}'; }

{
  echo "TAKEN=\"$(date '+%Y-%m-%d %H:%M:%S')\""
  echo "SERIAL=\"$(ioreg -c IOPlatformExpertDevice -d 2 | awk -F'"' '/IOPlatformSerialNumber/{print $4}')\""
  echo "MODEL=\"$(val 'Model Identifier')\""
  echo "CHIP=\"$(val 'Chip:')\""
  echo "MEMORY=\"$(val '^ *Memory:')\""
  echo "SSD_MODEL=\"$(val 'Model: APPLE SSD')\""
  echo "BATTERY_CYCLES=\"$(val 'Cycle Count')\""
  echo "BATTERY_CONDITION=\"$(val 'Condition')\""
  echo "BATTERY_MAX=\"$(val 'Maximum Capacity')\""
  echo "BLUETOOTH_CHIP=\"$(val '^ *Chipset: ')\""
  echo "OS=\"$(sw_vers -productVersion) ($(sw_vers -buildVersion))\""
} > "$D/baseline.env"

dscl . -list /Users UniqueID | awk '$2>=500' > "$D/accounts.txt"
dscl . -read /Groups/admin GroupMembership > "$D/admins.txt" 2>&1
ls -1 /Library/LaunchAgents /Library/LaunchDaemons /Library/PrivilegedHelperTools "$H/Library/LaunchAgents" > "$D/launchd.txt" 2>&1
profiles list -all > "$D/profiles.txt" 2>&1
systemextensionsctl list > "$D/sysext.txt" 2>&1
ls -1 /Applications > "$D/applications.txt" 2>&1
shasum -a 256 /etc/hosts /etc/sudoers > "$D/etc.sha256" 2>/dev/null

chown -R "$ME" "$H/repair-audit"
cat "$D/baseline.env"
echo
echo "Saved $D"
echo "Keep a copy off the Mac too (AirDrop it to your phone, or photograph the lines above)."
echo "After pickup: sudo bash check.sh --since \"$(date '+%Y-%m-%d %H:%M')\""
