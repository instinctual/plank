# Internet and VPN indicators

The Ubuntu and macOS desktop Clients check connectivity while the launcher
is visible. The Internet and VPN checks run independently. Both are
informational. You can try connecting even if a check fails.

| Launcher status | Meaning |
| --- | --- |
| Internet: OK | At least one configured Internet address replied to ping. |
| VPN: OK | Every configured VPN target replied to ping. |
| VPN: 4/5 | Four of five targets replied. An amber dot marks a partial result. Click VPN to see which checks failed. |
| VPN: DNS failed | None of the configured names returned a usable IPv4 address. |
| No response | At least one address could be tested, but none replied. The network may block ping. |
| Checking | The first check is in progress. |
| Unavailable | Check the settings or the local ping utility. |

Choose VPN-only targets that normally respond to ping. A reachable target
shows that a path to it works. It cannot identify the tunnel or tell you
whether a particular PLANK Host is online. A separate status appears on
each bookmark.

## See the results

Click either indicator or focus it and press Return or Space. Its dialog
checks all its targets concurrently about once per second. Only that
indicator switches to live checks. Close or Escape resumes the normal
schedule.

The VPN dialog separates the DNS and ping results. If DNS says **Failed**,
PLANK did not get a usable IPv4 answer and skips the ping. If DNS says
**OK** and Ping says **No response**, name resolution worked but the
endpoint did not answer. Numeric IPv4 targets skip DNS. A dash marks a
skipped check or missing round-trip time. Times under one millisecond show
as **<1 ms**. The time measures ICMP round trip and excludes DNS.

The Internet check tries addresses in order until one replies. The next
round starts at the beginning of the list. Open its dialog to check every
address.

The VPN check tests every target concurrently, even with the dialog closed.
The launcher shows the last completed round while the next one runs. A
failed DNS lookup or a missing ping reply prevents **VPN: OK**.

Minimizing, hiding or closing the launcher stops both checks. A streaming
window alone does not start them. Showing the launcher checks again.
Network changes trigger a new check while the launcher is visible.

## Administrator settings

Edit the administrator-owned file `/etc/plank/client.conf` and restart the
Client. The public package enables the Internet check and leaves VPN off.
This example uses reserved names. Replace them with working targets.

```ini
[network]
internet_check_enabled = true
internet_check_interval_seconds = 15
internet_check_timeout_ms = 1000

vpn_check_enabled = true
vpn_check_hosts = relay-01.example.org, relay-02.example.org
vpn_check_interval_seconds = 15
vpn_check_timeout_ms = 1000
```

Each list supports 1–8 comma-separated targets. Use unicast IPv4 addresses
for `internet_check_hosts`. Its defaults are in the
[Client policy template](../../packaging/client/config/plank-client.conf).
For VPN, use distinct fully qualified DNS names or unicast IPv4 addresses.
PLANK requests A records each time it checks a name and pings the first
usable IPv4 answer. It never saves a previous address to use if DNS fails.
Standard DNS caches can still apply. An invalid or empty VPN list cannot
fall back to public Internet targets.

Each interval accepts 5–3600 seconds. The timeout accepts 100–10000
milliseconds and applies separately to DNS and ping. Slow rounds finish
before the next one starts. Each indicator refreshes independently.

Both installers add missing connectivity settings and comments when
upgrading a customized file. Existing values and unrelated settings are
preserved. The Internet check uses Ubuntu's `iputils-ping` package or
macOS's system ping. The VPN check uses the same utility. No background
service is installed.
