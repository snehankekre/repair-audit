# Contributing

## Add a known tool

If check.sh printed `LOOK` for something you were later able to identify, add a line to
`known-tools.tsv`. Four tab-separated columns:

1. the identifier (the launchd label, which is the plist name without `.plist`)
2. what it is, with the Team ID from `codesign -dv <file>` if it is signed
3. who installs it and why, as far as you know it
4. how to remove it

Include how you identified it in the pull request: the shop told you, the vendor documents it,
or you read the binary. Please leave the shop's name out of the PR unless it is part of the
identifier.

## Add a check

A check is one `run NN-name "<command>" &` line in check.sh. It should:

- be read only
- finish in a second or two (no `log show`; put log questions in proof.sh)
- print its own command first, which `run` does for you, so the output can be reproduced by hand

If it changes what SUMMARY.txt should say, add a line there too.

## Ports

Linux and Windows versions would be welcome as separate scripts in their own folders. The same
three steps apply: a baseline before drop-off, a fast check at the counter, raw proof on demand.

## Testing

`bash -n *.sh` and `shellcheck *.sh` must pass (CI runs both). Run check.sh on your own Mac with
`--since` set to an hour ago; without sudo it runs partially and says so.
