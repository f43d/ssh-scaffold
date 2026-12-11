Host: <alias in ~/.ssh/config>
IP: 192.0.2.10
Port: 22
User: root
Key: ~/.ssh/<host>_agent
Class: router

> Never store passwords, keys, or secrets in this file.

SAFE_PATHS
- /etc/config          # UCI files in scope
- /etc/crowdsec
- /var/log
- /proc
- /tmp
- /root

Privileged (user-run only)
- uci commit
- /etc/init.d/{firewall,network,dropbear} reload|restart
- /etc/init.d/<svc> restart|enable|disable
- opkg install|remove
- reboot
- sysupgrade

Deny list
(regex patterns ssh-guard enforces via $SSH_GUARD_DENY — one extended-regex per line)
- reboot
- halt
- poweroff
- sysupgrade
- firstboot
- factory reset
- \buci commit\b
- /etc/init\.d/(firewall|network|dropbear) (reload|restart)
- opkg (install|remove)\b
- flash
- erase
- mtd\b
- dd\b.*\bof=      # raw-disk writes only; dd reads are safe diagnostics
- mkfs\b

Services
- banip, crowdsec, <report-frontend>  # what runs here, ports, quirks

Quirks
- <e.g. power outage 2026-11: banip/crowdsec race with WAN — see journal/…>