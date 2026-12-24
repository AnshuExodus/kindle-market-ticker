#!/usr/bin/env python3
"""Render NIFTY 50 + SENSEX as an 800x600 grayscale PNG for a Kindle basic.

Data: Yahoo Finance chart endpoint (unofficial, ~15 min delayed, no key).
  ^NSEI  = NIFTY 50
  ^BSESN = SENSEX
Each index: today's price / points / % vs previous close, plus a 1-year
daily-close trend line with the year-ago level dashed.
"""
import json
import os
import sys
import urllib.request
from datetime import datetime, time
from zoneinfo import ZoneInfo

from PIL import Image, ImageDraw, ImageFont

W, H = 800, 600
IST = ZoneInfo("Asia/Kolkata")
INDICES = [("NIFTY 50", "%5ENSEI"), ("SENSEX", "%5EBSESN")]
OUT = os.environ.get("OUT", "ticker.png")

FONT_CANDIDATES = {
    "bold": [
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/dejavu/DejaVuSans-Bold.ttf",
    ],
    "regular": [
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        "/usr/share/fonts/dejavu/DejaVuSans.ttf",
    ],
}


def font(kind, size):
    for path in FONT_CANDIDATES[kind]:
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def fetch(symbol, range_, interval):
    url = (
        f"https://query1.finance.yahoo.com/v8/finance/chart/{symbol}"
        f"?range={range_}&interval={interval}"
    )
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        data = json.load(resp)
    return data["chart"]["result"][0]


def get_index(symbol):
    year = fetch(symbol, "1y", "1d")
    closes = [c for c in year["indicators"]["quote"][0]["close"] if c]
    meta = year["meta"]
    price = meta["regularMarketPrice"]
    prev_close = meta.get("chartPreviousClose") or closes[-2]
    # Today's move: prefer Yahoo's own change fields when present.
    change = meta.get("fulldayChange", price - prev_close)
    change_pct = meta.get(
        "fulldayChangePercent", (price - prev_close) / prev_close * 100
    )
    # Make sure the last point on the 1Y line is the current price.
    if closes and abs(closes[-1] - price) > 0.01:
        closes.append(price)
    return {
        "price": price,
        "change": change,
        "change_pct": change_pct,
        "closes": closes,
        "high_52w": meta.get("fiftyTwoWeekHigh", max(closes)),
        "low_52w": meta.get("fiftyTwoWeekLow", min(closes)),
        "market_time": meta.get("regularMarketTime"),
    }


def panel(d, x, name, idx):
    """One index in a 400px-wide column (landscape side-by-side layout)."""
    price, ch, pct, closes = idx["price"], idx["change"], idx["change_pct"], idx["closes"]
    d.text((x, 24), name, font=font("bold", 36), fill=0)
    d.text((x, 74), f"{price:,.0f}", font=font("bold", 64), fill=0)

    tx, ty = x, 164
    if ch >= 0:
        d.polygon([(tx, ty + 28), (tx + 16, ty), (tx + 32, ty + 28)], fill=0)
    else:
        d.polygon([(tx, ty), (tx + 32, ty), (tx + 16, ty + 28)], fill=0)
    d.text((tx + 44, ty - 4), f"{abs(ch):,.0f}  {pct:+.2f}%", font=font("bold", 38), fill=0)

    x0, y0, x1, y1 = x, 246, x + 340, 476
    lo, hi = min(closes), max(closes)
    pad = (hi - lo) * 0.12 or 1
    lo, hi = lo - pad, hi + pad

    def Y(v):
        return y1 - (v - lo) / (hi - lo) * (y1 - y0)

    py = Y(closes[0])  # dashed line at the level from a year ago
    for xx in range(x0, x1, 22):
        d.line([(xx, py), (xx + 12, py)], fill=150, width=2)

    xy = [(x0 + i * (x1 - x0) / (len(closes) - 1), Y(v)) for i, v in enumerate(closes)]
    d.line(xy, fill=0, width=4, joint="curve")
    d.ellipse([xy[-1][0] - 8, xy[-1][1] - 8, xy[-1][0] + 8, xy[-1][1] + 8], fill=0)

    yr = (price / closes[0] - 1) * 100
    d.text((x, y1 + 10), f"1Y {yr:+.1f}%", font=font("bold", 28), fill=0)
    d.text((x, y1 + 46), f"H {idx['high_52w']:,.0f}  L {idx['low_52w']:,.0f}",
           font=font("regular", 25), fill=90)


def market_status(now):
    if now.weekday() >= 5:
        return "market closed (weekend)"
    if time(9, 15) <= now.time() <= time(15, 30):
        return "market open"
    return "market closed"


def main():
    img = Image.new("L", (W, H), 255)
    d = ImageDraw.Draw(img)
    data = [(name, get_index(sym)) for name, sym in INDICES]
    panel(d, 36, data[0][0], data[0][1])
    d.line([(400, 24), (400, 548)], fill=0, width=3)
    panel(d, 428, data[1][0], data[1][1])

    now = datetime.now(IST)
    # Data timestamp from Yahoo (regularMarketTime), shown in IST.
    mt = data[0][1]["market_time"]
    stamp = datetime.fromtimestamp(mt, IST).strftime("%d %b %H:%M") if mt else "?"
    footer = f"Data {stamp} IST - {market_status(now)} - rendered {now.strftime('%H:%M')}"
    d.text((36, H - 30), footer, font=font("regular", 22), fill=90)

    # The Kindle panel is portrait 600x800; rotate the landscape canvas
    # so the PNG fills the framebuffer exactly. Turn the Kindle sideways
    # to read it. Flip to ROTATE_270 if it ends up upside down.
    img = img.transpose(Image.ROTATE_90)
    img.save(OUT, optimize=True)
    print(f"wrote {OUT} ({os.path.getsize(OUT)} bytes)")


if __name__ == "__main__":
    sys.exit(main())
