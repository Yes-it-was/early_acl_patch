---
name: Hardware test
about: Report a successful test, a failure or a regression with early ACL v4
title: "v4: "
---

**Result:** fixed / improved / unchanged / worse / could not test

- Distribution:
- Bluetooth adapter (model or USB ID):
- Peer device:
- Connection type and role, if known:
- Steps to reproduce:
- Before: ___ successful connections out of ___ attempts, kernel:
- With v4: ___ successful connections out of ___ attempts, kernel:
- After idle or reconnect:
- Other Bluetooth workarounds in use:

**Output of `./diagnose.sh` before and after (optional)**

```text

```

**Timing and observations (optional)**

If you used `btmon`, how early was the first ACL packet? Did the peer
receive a response? Remove device addresses, keys and private payloads.
Please keep raw traces private.
