# Kindle Market Ticker

NIFTY 50 + SENSEX on a jailbroken Kindle basic 10th gen (800×600):
today's price, ▲/▼ points and %, and a 1-year trend line per index.
Refreshes every 30 minutes during market hours (Mon–Fri 09:15–15:45 IST),
sleeps the rest of the time. E-ink holds the image for free, so battery
should last weeks.

```
GitHub Actions (cron, market hours)
  └─ server/render.py ──► ticker.png ──► GitHub Pages
                                            │
Kindle: wake (RTC) ─► wifi on ─► download PNG ─► draw (eips/FBInk)
        ─► wifi off ─► suspend to RAM ─► repeat
```

Data: Yahoo Finance chart endpoint (`^NSEI`, `^BSESN`), unofficial and
~15 min delayed — irrelevant at a 30-min refresh. No API key.

## 1. Server side (GitHub, free)

1. Create a **public** GitHub repo named `kindle-market-ticker`
   (public = unlimited Actions minutes; the image is just index numbers).
2. Push this folder to it.
3. Repo → Settings → Pages → Source: **GitHub Actions**.
4. Actions tab → "Render ticker" → Run workflow (first render).
5. Your image is now at
   `https://anshuexodus.github.io/kindle-market-ticker/ticker.png`
   Open it in a browser to check.

Prefer your own server instead? Any always-on box works:
`OUT=/var/www/ticker.png python3 server/render.py` on a 30-min cron
during market hours, served over HTTPS (Kindle TLS is old — plain HTTP
on your LAN also works and is simplest at home).

## 2. Kindle side

Needs: jailbreak + KUAL (you have KOReader, so you're most of the way).
FBInk is optional — `eips` is built in and used automatically if FBInk
isn't present.

1. Edit `kindle/extensions/market-ticker/config.sh` — set `IMAGE_URL`
   to your ticker.png URL.
2. Plug the Kindle in via USB and copy the `market-ticker` folder into
   the Kindle's `extensions/` folder
   (so you get `extensions/market-ticker/dash.sh` etc.).
3. Eject, open KUAL → **Market Ticker → Update once (test)**.
   The current image should draw over the screen. Check
   `extensions/market-ticker/dash.log` if it doesn't.
4. KUAL → **Market Ticker → Start dashboard**.
   The Kindle UI stops, the ticker draws, and the device suspends
   between refreshes. First wake is the next slot (09:15 + every
   30 min until 15:45, Mon–Fri IST).
5. To stop: press the power button to wake it, then run
   `dash.sh stop` over SSH/USBNetwork, or reboot the Kindle.
   (Once the dashboard owns the screen there's no KUAL to tap —
   that's expected. A reboot always brings the normal UI back.)

## Battery notes

- Wi-Fi is on for seconds per refresh; the CPU suspends to RAM between.
- ~14 wake-ups per trading day, none overnight or on weekends.
- Identical images (holidays, stale data) skip the redraw.
- Below 8% battery the dashboard exits and restores the Kindle UI.
- If a fetch fails, the last good image stays on screen.

## Troubleshooting

- **Nothing draws on "Update once"**: check `dash.log`. Usually the URL
  (open it on your phone) or Wi-Fi not connecting.
- **Wakes but never refreshes / drains fast**: check `dash.log` for
  "suspend returned early". Which RTC node wakes the device varies by
  model/firmware; the script tries rtc1 then rtc0, via both `rtcwake`
  and the wakealarm sysfs node. If your unit still misbehaves, tell
  Muse your firmware version and the log tail.
- **Image looks shifted/cropped**: your panel isn't 800×600 — adjust
  `W, H` in `server/render.py`.
- **Stale numbers**: GitHub cron can run minutes late; the footer shows
  the data timestamp and render time so you can see what's fresh.

## Tweaking the design

Everything visual is in `server/render.py` (`panel()` draws one index).
Change it, push, and the Kindle picks it up next refresh — no Kindle
changes needed. Ideas: add BANK NIFTY as a third slim panel, intraday
sparkline next to the 1Y line, day high/low markers.
