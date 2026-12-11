# Router playbook (ImmortalWrt / Dropbear, root-only)

Load this alongside the core when the session is against `Class: router`.

## Read-only set (no `go` needed)

Run freely within SAFE_PATHS, through the guard:

```
ssh-guard <host> -- 'logread | tail -20'                 # log read
ssh-guard <host> -- 'dmesg | tail -50'                   # kernel log read
ssh-guard <host> -- 'uci show <config>'                  # read
ssh-guard <host> -- 'uci -q get <config>.<section>.<option>'  # read
ssh-guard <host> -- '/etc/init.d/<svc> status'           # service state
ssh-guard <host> -- 'ps w'                               # process list
ssh-guard <host> -- 'ss -lntp'                           # or: netstat -lntp
ssh-guard <host> -- 'df -h'                              # disk
ssh-guard <host> -- 'mount'                              # mounts
ssh-guard <host> -- 'cat /etc/config/<file>'             # cat ONLY within SAFE_PATHS
```

## Unclean-shutdown check order

After an unclean shutdown (power outage, hard reset), check in this order:

1. **Stale PIDs** — leftover `.pid`/lock state in `/var/run` and `/tmp`
   (both RAM-backed on the router): `ssh-guard <host> -- 'ps w'`, then inspect
   `/var/run` and `/tmp`.
2. **CrowdSec SQLite corruption** — inspect the db under `/etc/crowdsec` (a
   SAFE_PATH): `ssh-guard <host> -- 'logread | grep -i crowdsec'`.
3. **Boot-order race** — a service came up before WAN/DNS was ready:
   `ssh-guard <host> -- '/etc/init.d/<svc> status'` +
   `ssh-guard <host> -- 'logread | tail -50'`.
4. **Overlayfs errors** — `ssh-guard <host> -- 'dmesg | grep -i overlay'`.

## Router deny-list nuances

The router deny-list (from `profile.router.md`, enforced by `ssh-guard` via
`$SSH_GUARD_DENY` — one extended-regex per line):

```
reboot
halt
poweroff
sysupgrade
firstboot
factory reset
\buci commit\b
/etc/init\.d/(firewall|network|dropbear) (reload|restart)
opkg (install|remove)\b
flash
erase
mtd\b
dd\b.*\bof=      # raw-disk writes only; dd reads are safe diagnostics
mkfs\b
```

- `dd\b.*\bof=` targets raw-disk **writes** only — `dd if=<src>` reads pass.
- Known false positives, accepted by design: `cat /etc/sysupgrade.conf`,
  `cat /proc/mtd` — reads of paths whose names collide with deny tokens.

## Worked plan/go example

A state change (raise banip log level) goes through the core's §3 protocol:

```
Plan:
1. ssh-guard router -- 'cp /etc/config/banip /etc/config/banip.bak'
2. ssh-guard router -- 'uci set banip.global.log_level=2'
3. USER RUNS: uci commit banip
4. ssh-guard router -- 'uci -q get banip.global.log_level'
```

Steps 1–2 are state changes the agent runs behind `go`, via `ssh-guard`. Step 3
is privileged (deny-listed / on the Privileged list) — the user runs it. Step 4
is the read-only verification.
