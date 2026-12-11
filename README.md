# repair-audit

Three shell scripts for checking what a repair shop did to your Mac. `baseline.sh` records the
machine before you hand it over. `check.sh` runs at the counter when you pick it up, takes about
half a minute, and tells you which accounts the shop used, what those accounts touched, what
they left installed, and whether the hardware that came back is the hardware that went in.
`proof.sh` prints the raw evidence, command by command, for when you need to show someone.

Everything is read only. Nothing leaves the Mac.

```
$ sudo bash check.sh --since "2026-12-10 09:00"
repair-audit check on Mac, 2026-12-11 10:29, window from 2026-12-10 09:00:00, accounts checked: test
took 34s (the log copy keeps going in the background)

baseline: ~/repair-audit/baseline-20261210-083012 (taken 2026-12-10 08:30:12)
SAME     Serial: <yours>
SAME     Model: Mac15,9
SAME     Chip: Apple M3 Max
SAME     Memory: 48 GB
SAME     SSD model: APPLE SSD AP1024Z
SAME     Bluetooth: BCM_4388
SAME     Battery cycles: 391 -> 391 (same battery)

ACCOUNT  test: created Dec 10 17:33:50 2026, admin: yes, files changed since drop-off: 150, shell history lines: 11

KNOWN    /Library/LaunchDaemons/com.yodaservice.checkmymacpro.fanhelper.plist: CheckMyMac Pro fan helper (...)
OK       no configuration profiles (no MDM)
OK       Remote Login (SSH) off
READ     09-yours-touched.txt: 80 of your sensitive files changed or read since drop-off
```

I wrote it after a screen replacement where the shop asked me to create an administrator
account "for diagnostics and display calibration". The write-up of that repair, including what
the account was used for, is at
[snehankekre.com/posts/what-the-repair-shop-did-to-my-mac](https://snehankekre.com/posts/what-the-repair-shop-did-to-my-mac/).

## Use

macOS 13 or later on Apple silicon or Intel. No dependencies beyond what ships with macOS.

```sh
git clone https://github.com/snehankekre/repair-audit && cd repair-audit

# The morning you drop the Mac off
sudo bash baseline.sh

# At the counter, before you pay
sudo bash check.sh --since "2026-12-10 09:00"

# Only if check.sh shows something you want to put in front of the staff
sudo bash proof.sh test "2026-12-10 09:00"
```

If the shop asks you to create an account, give it a name you will recognise (`test` is fine),
and note the time. You do not need to give them your own password.

## What check.sh looks at

| File | What it answers |
|---|---|
| 00-hardware.txt | Serial, model, chip, memory, SSD model, Bluetooth chip and battery cycle count against the baseline. A new battery starts near zero cycles, so a swapped one shows up straight away. |
| 01-accounts, 02-logins | Every local account, who is an admin, when each account was created, and `last`. Creation time comes from `accountPolicyData`'s `creationTime`: the record file under `/var/db/dslocal` is rewritten on changes, so its birth time drifts |
| 03-files-*, 04-shell-*, 05-safari-* | What the shop's account created or changed, its shell history and its Safari history |
| 06-quarantine | Files downloaded through any app since drop-off, in their account and yours |
| 07-installs | Installer receipts and new apps in /Applications |
| 08-persistence | New launch agents and daemons, privileged helpers, configuration profiles (MDM), Remote Login, screen sharing, sudoers, /etc/hosts |
| 09-yours-touched | Files in your SSH keys, Keychains, Documents, Desktop, Messages and browser cookie stores that were changed or read since drop-off. Add your own with `EXTRA_PATHS=projects` |
| 10-app-usage | Which apps ran while you were away (needs Full Disk Access for Terminal) |
| 11-hardware | The full `system_profiler` dump the comparison reads from |
| system_logs.logarchive | A raw copy of the unified log since drop-off, for `log show --archive` later |

Anything new in the persistence list is matched against [known-tools.tsv](known-tools.tsv). A
match prints `KNOWN` with what the tool is and how to remove it. Anything else prints `LOOK`.

## Why it is fast

The obvious tool is `log show`, and how slow it is depends on the predicate. On my Mac, over
the 25-hour repair window:

| Query | Time | Lines |
|---|---|---|
| `log show --predicate 'process == "sudo"'` | 2.5 s | 5 |
| The same query against the `log collect` archive | 1.3 s | 5 |
| One broad sweep with `--info` (loginwindow, sudo, sshd, TCC, diskarbitrationd, installd, sharingd, kernel, `eventMessage CONTAINS "LaunchServices: Launching"`) | 214 s | 959,973 |

A broad sweep is what you want when you do not yet know what happened, and three and a half
minutes is too long to stand at a counter. So check.sh never parses the log. Every check reads a
small file or SQLite database directly, and they run in parallel. In its first second it starts
`log collect --start <drop-off>`, which copies the raw log into the output folder without
parsing it, so the narrow questions can be asked of the archive later, even after macOS has
rotated its own copy. `proof.sh` asks them.

## What it can and cannot tell you

- A login or a file timestamp proves access. It does not prove copying. Say "accessed" unless
  the logs show a USB disk mount, AirDrop or an upload.
- APFS updates access times lazily, so "read" times are a floor.
- The unified log keeps most entries for days and by size. Run check.sh at pickup, before the
  Mac has a few days of normal use on top of the repair window.
- A shop with root can hide its tracks from all of this. The checks catch the ordinary cases,
  which are most of them: a diagnostics app, a firmware flasher, a forgotten helper.

## Contributing

The most useful contribution is a line in [known-tools.tsv](known-tools.tsv): a launch daemon,
privileged helper or app that repair shops install, what it does, and how to remove it. That
list is what turns `LOOK` into `KNOWN`, and nobody can build it alone. See
[CONTRIBUTING.md](CONTRIBUTING.md).

MIT licence.
