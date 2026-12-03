Host: <alias in ~/.ssh/config>
IP: 192.0.2.10
Port: 22
User: agent
Key: ~/.ssh/<host>_agent
Class: server

> Never store passwords, keys, or secrets in this file.

SAFE_PATHS
- /home/agent
- /var/log
- /proc
- /etc/os-release

Privileged (user-run only)
- sudo <anything>     # agent never uses sudo; any privileged op is user-run
- <service restarts / package installs / etc. — add per host>

Deny list
(regex patterns ssh-guard enforces via $SSH_GUARD_DENY — one extended-regex per line; server variant, less strict than router)
- \bsudo\b
- reboot
- halt
- poweroff
- shutdown

Services
- <what runs here, ports, quirks>

Quirks
- <e.g. anything a future session must treat carefully>