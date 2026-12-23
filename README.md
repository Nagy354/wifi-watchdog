# WiFi Watchdog

Keeps a flaky USB Wi-Fi adapter alive on Windows. It runs in the background, checks the adapter every 10 seconds, and restarts it automatically when it dies, so you don't have to run a restart script by hand.

I built it in December 2026 for a tiny TP-Link USB adapter that kept dropping out, usually while the PC sat idle with the monitor off.

## What it does

Every 10 seconds it checks:

- **Adapter missing or in an error state** (the Wi-Fi icon disappears from the taskbar)
- **Wi-Fi not connected**
- **Connected but no internet, and the router doesn't answer either**

If a problem lasts 30 seconds, it disables and re-enables the adapter (`pnputil`), then gives it 45 seconds to reconnect. It also:

- **Ignores ISP outages:** if the router answers but the internet is down, restarting the adapter wouldn't help, so it doesn't.
- **Backs off:** if a restart doesn't fix it, it waits 1, then 3, then 10 minutes before trying again.
- **Waits after boot:** the first check is a minute after startup, so Windows has time to connect.
- **Keeps the adapter awake:** the regular connectivity pings stop the adapter from going fully idle, which is when cheap adapters tend to fall asleep and not wake up.
- **Can't be frozen by a stuck driver:** every Windows call has a time limit, so one hung check doesn't stop the next one.

Everything is logged to `C:\ProgramData\WifiWatchdog\watchdog.log`.

## Does it work?

![Drawn like a chart recorder: the Wi-Fi drops, the watchdog restarts the adapter at 12:44:06, and it is back online at 12:45:14](docs/8-december.jpg)

The log from its first days on my PC (7–11 December 2026) shows six drops, one on the 8th and five on the 11th. Each time the watchdog restarted the adapter and the connection was back in about a minute, once in the middle of a video call.

The script is also tested on Windows by GitHub Actions on every push (`tests/test.ps1`): syntax, the time limits, and detecting a missing adapter.

## Install

1. Download this repo (Code, then Download ZIP) and unzip it.
2. **Using a different adapter?** Set your adapter's ID first (below).
3. Double-click **Install.bat** and accept the admin prompt.

It's registered as a scheduled task that runs as SYSTEM at startup, hidden, and restarts itself if it ever crashes. **Uninstall.bat** removes it.

`Restart_WiFi.bat` is the original one-shot manual restart this project grew from.

## Use it with your own adapter

The script is set up for a TP-Link adapter (`USB\VID_2357&PID_011E`). To use another one:

1. Open **Device Manager > Network adapters**, right-click your Wi-Fi adapter and open **Properties > Details**.
2. Pick **Device instance path**. It looks like `USB\VID_XXXX&PID_YYYY\...`
3. In `WifiWatchdog.ps1`, set `$DevicePrefix` to the `USB\VID_XXXX&PID_YYYY` part.

The other settings (check interval, thresholds, backoff, ping targets) are at the top of the same file.

## Also recommended

These stop Windows from putting the adapter to sleep in the first place:

- In Device Manager, open your adapter's **Properties > Power Management** and untick *Allow the computer to turn off this device to save power*.
- In **Power Options > Advanced settings**, set *Wireless Adapter Settings > Power Saving Mode* to **Maximum Performance** and *USB settings > USB selective suspend* to **Disabled**.

## Notes

- Turning Wi-Fi off on purpose looks like "not connected", so the watchdog will turn it back on. Stop the *WiFi Watchdog* task in Task Scheduler (or uninstall) if you want Wi-Fi off for a while.
- Requires Windows 10 (version 2004 or later) or Windows 11.
