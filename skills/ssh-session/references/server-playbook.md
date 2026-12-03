# Server playbook (LXC/VPS, agent user over systemd)

Load this alongside the core when the session is against `Class: server`.

SAFE_PATHS (from `profile.server.md`): `/home/agent`, `/var/log`, `/proc`,
`/etc/os-release`. Privileged = anything `sudo`. Deny = `sudo`, `reboot`,
`halt`, `poweroff`, `shutdown`.

## Read-only set (no `go` needed)

Run freely within SAFE_PATHS, through the guard:

```
ssh-guard <host> -- 'journalctl -u <svc> -n 50 --no-pager'   # service log
ssh-guard <host> -- 'journalctl -b -p err --no-pager'        # errors this boot
ssh-guard <host> -- 'systemctl status <svc>'                 # service state
ssh-guard <host> -- 'systemctl --failed --no-pager'          # failed units
ssh-guard <host> -- 'ps auxww'                               # process list
ssh-guard <host> -- 'ss -lntp'                               # listening ports
ssh-guard <host> -- 'df -h'                                  # disk
ssh-guard <host> -- 'cat /etc/os-release'                    # distro (SAFE_PATH)
ssh-guard <host> -- 'cat /var/log/<file>'                    # cat ONLY within SAFE_PATHS
```

## Server deny-list

From `profile.server.md` (less strict than the router variant; one
extended-regex per line):

```
\bsudo\b
reboot
halt
poweroff
shutdown
```

`sudo` is user-run only: the agent never uses it; any privileged op is handed
over via the §4 copy-paste wall in the core.
