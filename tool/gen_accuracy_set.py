#!/usr/bin/env python3
"""Builds the synthetic accuracy set for statements (email PDF and uploaded
photo or scan) under test/fixtures/accuracy/.

Every name, amount, card digit and date is made up. Layouts follow the
statement layouts already in test/fixtures/statements (taken from the
structure of real statements, values replaced) and, for issuers whose layout
is not public, a plain "date, description, amount" table (marked
layout_src: "inferred").

Outputs:
  statements.json      one entry per statement: issuer, text, expected lines,
                       summary, password rule and the details that build it
  pdf/<id>.pdf         the statement as a text PDF (some password-locked)
  ocr/<issuer>.json    what real OCR (Tesseract 5, standing in for the
                       phone's recogniser) read off a scan and a phone photo
                       of each statement: lines with boxes and angles

Re-run: python3 tool/gen_accuracy_set.py  (needs reportlab, pypdf, Pillow,
tesseract). Seeded, so the same set comes out every time.
"""
from __future__ import annotations

import io
import json
import math
import os
import random
import subprocess
import sys
import tempfile
from datetime import date, timedelta

from PIL import Image, ImageDraw, ImageFilter, ImageFont
from pypdf import PdfReader, PdfWriter
from reportlab.lib.pagesizes import A4
from reportlab.pdfgen import canvas

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "test", "fixtures", "accuracy")
SEED = 20261212
PER_ISSUER = 4

# issuer key -> (display header, layout family, layout source)
ISSUERS = {
    "enbd": ("EMIRATES NBD", "enbd", "fixture"),
    "mashreq": ("MASHREQ", "minus", "fixture"),
    "eib": ("EMIRATES ISLAMIC", "slash", "fixture"),
    "adcb": ("ABU DHABI COMMERCIAL BANK", "summary_table", "fixture"),
    "adib": ("ABU DHABI ISLAMIC BANK", "slash", "fixture"),
    "fab": ("FIRST ABU DHABI BANK", "fab", "fixture"),
    "dubaifirst": ("DUBAI FIRST", "fab", "inferred"),
    "alhilal": ("AL HILAL BANK", "slash", "inferred"),
    "sib": ("SHARJAH ISLAMIC BANK", "yearless", "fixture"),
    "scb": ("STANDARD CHARTERED BANK UAE", "slash", "inferred"),
    "tabby": ("TABBY CARD", "slash", "inferred"),
    "rakbank": ("RAKBANK", "rak", "fixture"),
    "dib": ("DUBAI ISLAMIC BANK", "slash", "fixture"),
    "hsbc": ("HSBC BANK MIDDLE EAST", "slash", "fixture"),
    "cbd": ("COMMERCIAL BANK OF DUBAI", "slash", "fixture"),
    "citi": ("CITIBANK UAE", "slash", "fixture"),
}

# What Pulse's parser calls each issuer (Dubai First is a FAB brand).
PARSER_KEY = {"dubaifirst": "fab", "alhilal": None, "scb": None, "tabby": None}

# How each issuer locks its statement PDF (see test-data/sources.md).
PASSWORD_RULES = {
    "adib": "name4_lower_ddmmyy",
    "eib": "name4_caps_ddmm",
    "tabby": "name4_caps_ddmm",
    "mashreq": "ddmmyyyy",
    "sib": "ddmmyy",
    "enbd": "name4_lower_ddmm",
    "fab": "yyyy_mobile4",
    "hsbc": "ddmmyy_card6",
}

MERCHANTS = [
    "CARREFOUR MOE DUBAI AE", "LULU HYPERMARKET AL BARSHA", "TALABAT DUBAI AE",
    "NOON.COM DUBAI AE", "AMAZON.AE DUBAI AE", "ENOC 1043 AL QUOZ",
    "ADNOC 512 SHEIKH ZAYED RD", "STARBUCKS DUBAI MALL", "COSTA COFFEE JBR",
    "CAREEM RIDE DUBAI AE", "UBER *TRIP HELP.UBER.COM", "DEWA DUBAI AE",
    "ETISALAT E& BILL PAYMENT", "DU TELECOM DUBAI", "SALIK RECHARGE",
    "NETFLIX.COM AMSTERDAM NL", "SPOTIFY STOCKHOLM SE", "APPLE.COM/BILL CORK IE",
    "IKEA FESTIVAL CITY", "ACE HARDWARE DUBAI", "VOX CINEMAS MOE",
    "DEPARTMENT 5 STORE", "SPINNEYS JUMEIRAH", "WAITROSE DUBAI MALL",
    "DIN TAI FUNG DUBAI", "MCDONALD'S AL WASL", "PAUL BAKERY CITY WALK",
    "H&M MALL OF EMIRATES", "ZARA DUBAI MALL", "SHARAF DG DEIRA",
    "VIRGIN MEGASTORE MOE", "EMIRATES AIRLINE DUBAI", "FLYDUBAI 1420",
    "BOOKING.COM AMSTERDAM", "AL FARDAN EXCHANGE", "ASTER PHARMACY JVC",
    "LIFE PHARMACY 24", "FITNESS FIRST JLT", "DUBAI POLICE FINES",
    "RTA NOL TOP UP", "DELIVEROO DUBAI", "INSTASHOP DMCC", "KIBSONS",
    "TABBY*SHEIN", "AMAZON PRIME AE", "SMILES BY ETISALAT", "JUMBO ELECTRONICS",
    "NANDO'S MARINA", "SHAKE SHACK MOE", "CHEESECAKE FACTORY DXB",
]
FX = [("USD", 3.6725), ("EUR", 4.02), ("GBP", 4.68), ("INR", 0.0441)]
NAMES = ["ALIA", "SAMIR", "PRIYA", "OMAR", "LEENA", "RAVI", "NOOR", "DAVID",
         "FATIMA", "ARJUN", "MARIA", "YUSUF"]
MON = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct",
       "Nov", "Dec"]


def money(minor: int) -> str:
    return f"{minor // 100:,}.{minor % 100:02d}"


def fmt_date(d: date, style: str) -> str:
    if style == "enbd":
        return f"{d.day:02d} {MON[d.month - 1]} {d.year}"
    if style == "fab":
        return f"{d.day:02d}-{MON[d.month - 1]}-{d.year}"
    if style == "fab2":
        return f"{d.day:02d}-{MON[d.month - 1]}-{d.year % 100:02d}"
    if style == "yearless":
        return f"{d.day:02d}/{d.month:02d}"
    return f"{d.day:02d}/{d.month:02d}/{d.year}"


def make_lines(rng: random.Random, start: date, end: date):
    n = rng.randint(6, 22)
    days = (end - start).days
    lines = []
    for _ in range(n):
        d = start + timedelta(days=rng.randint(1, days - 1))
        kind = rng.random()
        if kind < 0.08:
            lines.append(dict(d=d, desc="PAYMENT RECEIVED - THANK YOU",
                              amt=rng.randint(500, 900000) // 100 * 100,
                              dir="credit"))
        elif kind < 0.14:
            m = rng.choice(MERCHANTS)
            lines.append(dict(d=d, desc=f"{m} REFUND",
                              amt=rng.randint(1000, 40000), dir="credit"))
        elif kind < 0.17:
            lines.append(dict(d=d, desc="CASHBACK CREDIT",
                              amt=rng.randint(100, 9000), dir="credit"))
        elif kind < 0.27:
            ccy, rate = rng.choice(FX)
            fa = rng.randint(500, 60000) if ccy != "INR" else rng.randint(20000, 900000)
            amt = round(fa * rate * 1.0275)
            lines.append(dict(d=d, desc=rng.choice(["AMAZON US SEATTLE US",
                                                    "BOOKING.COM AMSTERDAM",
                                                    "AIRBNB LONDON GB",
                                                    "STEAM GAMES BELLEVUE"]),
                              amt=amt, dir="debit", fa=fa, fc=ccy))
        else:
            big = rng.random() < 0.08
            amt = rng.randint(100000, 2500000) if big else rng.randint(150, 90000)
            lines.append(dict(d=d, desc=rng.choice(MERCHANTS), amt=amt,
                              dir="debit"))
    lines.sort(key=lambda l: l["d"])
    return lines


def render_rows(lines, family: str, rng: random.Random):
    rows = []
    for l in lines:
        post = l["d"] + timedelta(days=rng.choice([0, 1, 1, 2]))
        a = money(l["amt"])
        cr = l["dir"] == "credit"
        fx = f" {l['fc']} {money(l['fa'])}" if l.get("fc") else ""
        # RAKBANK prints the AED amount before the foreign one.
        if family == "rak" and fx:
            amt = a + (" Cr" if cr else "")
            rows.append(f"{fmt_date(l['d'], 'fab2')} {l['desc']} {amt}{fx}")
            continue
        if family == "enbd":
            amt = a + (" Cr" if cr else "")
            row = f"{fmt_date(l['d'], 'enbd')} {fmt_date(post, 'enbd')} {l['desc']}{fx} {amt}"
        elif family == "fab":
            amt = a + (" Cr" if cr else "")
            row = f"{fmt_date(l['d'], 'fab')} {fmt_date(post, 'fab')} {l['desc']}{fx} {amt}"
        elif family == "minus":
            amt = ("-" if cr else "") + a
            row = f"{fmt_date(l['d'], 'slash')} {l['desc']}{fx} {amt}"
        elif family == "yearless":
            amt = f"AED {a} {a}" + (" CR" if cr else "")
            row = f"{fmt_date(l['d'], 'yearless')} {fmt_date(post, 'yearless')} {l['desc']}{fx} {amt}"
        elif family == "rak":
            amt = a + (" Cr" if cr else "")
            row = f"{fmt_date(l['d'], 'fab2')} {l['desc']} {amt}"
        else:
            amt = a + (" CR" if cr else "")
            row = f"{fmt_date(l['d'], 'slash')} {l['desc']}{fx} {amt}"
        rows.append(row)
        # A long merchant now and then wraps onto a second line.
        if rng.random() < 0.07 and family not in ("yearless",):
            rows.append(rng.choice(["DUBAI AE", "ABU DHABI ARE", "SHARJAH AE"]))
    return rows


def build_statement(issuer: str, idx: int, rng: random.Random):
    header, family, src = ISSUERS[issuer]
    end = date(2026, rng.randint(1, 11), rng.choice([5, 12, 20, 25]))
    start = end - timedelta(days=30)
    due = end + timedelta(days=25)
    lines = make_lines(rng, start, end)
    debits = sum(l["amt"] for l in lines if l["dir"] == "debit")
    credits = sum(l["amt"] for l in lines if l["dir"] == "credit")
    opening = rng.randint(0, 800000)
    closing = opening + debits - credits
    if closing < 0:
        opening += -closing + rng.randint(1000, 50000)
        closing = opening + debits - credits
    min_due = max(10000, closing * 5 // 100) if closing > 0 else 0
    last4 = f"{rng.randint(0, 9999):04d}"
    limit = rng.choice([1000000, 2000000, 3500000, 5000000])
    ds = {"enbd": "enbd", "fab": "fab", "rak": "fab2"}.get(family, "slash")
    head = [
        header,
        "Credit Card Statement",
        f"Card Number: 4{rng.randint(100, 999)} {rng.randint(10, 99)}XX XXXX {last4}",
        f"Statement Period: {fmt_date(start, ds)} to {fmt_date(end, ds)}",
        f"Statement Date: {fmt_date(end, ds)}",
        f"Payment Due Date: {fmt_date(due, ds)}",
        f"Credit Limit AED {money(limit)}",
    ]
    # Closing-balance wording seen on real UAE statements.
    due_label = rng.choice(["Total Amount Due", "Statement Balance",
                            "Total Outstanding"]) if family != "enbd" else "Total Amount Due"
    min_label = rng.choice(["Minimum Payment Due", "Minimum Amount Due"])
    prev_label = rng.choice(["Previous Balance", "Previous Statement Balance"])
    if family == "summary_table":
        head += [f"{prev_label} Payments Purchases {due_label} {min_label}",
                 f"{money(opening)} {money(credits)} {money(debits)} {money(closing)} {money(min_due)}"]
    else:
        head += [f"{prev_label} {money(opening)}",
                 f"Payments / Credits {money(credits)}",
                 f"Purchases / Charges {money(debits)}",
                 f"{due_label} AED {money(closing)}",
                 f"{min_label} {money(min_due)}"]
    table_head = {
        "enbd": "Transaction Date Posting Date Description Amount (AED)",
        "fab": "Transaction Date Posting Date Description Amount (AED)",
        "yearless": "Transaction Date Posting Date Description Currency Amount AED Amount",
    }.get(family, "Date Description Amount (AED)")
    rows = render_rows(lines, family, rng)
    body = head + ["", table_head]
    # Long statements break onto a second page that repeats the header.
    if len(rows) > 14:
        body += rows[:12] + ["Page 1 of 2", header, table_head] + rows[12:]
        body += ["", f"Total {money(debits)}", "Page 2 of 2"]
    else:
        body += rows + ["", f"Total {money(debits)}", "Page 1 of 1"]
    name = rng.choice(NAMES)
    dob = date(rng.randint(1970, 2002), rng.randint(1, 12), rng.randint(1, 28))
    mobile = f"05{rng.randint(0, 9)}{rng.randint(1000000, 9999999)}"
    card6 = f"{rng.randint(10, 99)}{last4}"
    rule = PASSWORD_RULES.get(issuer)
    locked = idx % 2 == 1  # half the email statements come locked
    pw = None
    if locked:
        pw = {
            "name4_lower_ddmmyy": f"{name[:4].lower()}{dob:%d%m%y}",
            "name4_caps_ddmm": f"{name[:4].upper()}{dob:%d%m}",
            "name4_lower_ddmm": f"{name[:4].lower()}{dob:%d%m}",
            "ddmmyyyy": f"{dob:%d%m%Y}",
            "ddmmyy": f"{dob:%d%m%y}",
            "yyyy_mobile4": f"{dob.year}{mobile[-4:]}",
            "ddmmyy_card6": f"{dob:%d%m%y}{card6}",
        }.get(rule) or f"PW{rng.randint(100000, 999999)}"
    return {
        "id": f"{issuer}_{idx}",
        "issuer": issuer,
        "parser_key": PARSER_KEY.get(issuer, issuer),
        "layout": family,
        "layout_src": src,
        "text": "\n".join(body),
        "expected": {
            "last4": last4,
            "due_date": due.isoformat(),
            "closing": closing,
            "min_due": min_due,
            "lines": [
                {"d": l["d"].isoformat(), "desc": l["desc"], "amt": l["amt"],
                 "dir": l["dir"], "fa": l.get("fa"), "fc": l.get("fc")}
                for l in lines
            ],
        },
        "password": {
            "locked": locked,
            "rule": rule if locked and rule else ("typed" if locked else None),
            "value": pw,
            "details": {"name": name.title(), "dob": dob.isoformat(),
                        "mobile": mobile, "card6": card6},
        },
    }


# ---- files -------------------------------------------------------------------

def write_pdf(text: str, path: str, password: str | None):
    buf = io.BytesIO()
    c = canvas.Canvas(buf, pagesize=A4)
    w, h = A4
    y = h - 50
    for line in text.split("\n"):
        if line.startswith("Page ") and " of " in line and y < h - 60:
            c.setFont("Helvetica", 9)
            c.drawString(40, y, line)
            c.showPage()
            y = h - 50
            continue
        c.setFont("Helvetica", 9)
        c.drawString(40, y, line)
        y -= 13
        if y < 50:
            c.showPage()
            y = h - 50
    c.save()
    data = buf.getvalue()
    if password:
        r = PdfReader(io.BytesIO(data))
        wr = PdfWriter()
        for p in r.pages:
            wr.add_page(p)
        wr.encrypt(user_password=password, owner_password=None,
                   algorithm="AES-128")
        out = io.BytesIO()
        wr.write(out)
        data = out.getvalue()
    with open(path, "wb") as f:
        f.write(data)


FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"


def split_columns(row: str):
    """Splits a row into the pieces a table would print in separate columns:
    leading dates, the description, trailing amounts. The phone's recogniser
    returns such pieces as separate lines."""
    toks = row.split(" ")
    i = 0
    lead = []
    while i < len(toks) and (any(ch.isdigit() for ch in toks[i]) and
                             ("/" in toks[i] or "-" in toks[i]) and len(toks[i]) <= 11
                             or (i + 2 < len(toks) and toks[i + 1] in MON and toks[i].isdigit())):
        if i + 2 < len(toks) and toks[i + 1] in MON and toks[i].isdigit():
            lead.append(" ".join(toks[i:i + 3]))
            i += 3
        else:
            lead.append(toks[i])
            i += 1
    j = len(toks)
    tail = []
    while j > i:
        t = toks[j - 1]
        if t in ("CR", "Cr", "AED") or any(ch.isdigit() for ch in t) and ("." in t):
            j -= 1
            if t in ("CR", "Cr") and tail:
                tail[0] = tail[0] + " " + t
            elif t in ("CR", "Cr"):
                tail.insert(0, t)
            else:
                tail.insert(0, t)
        else:
            break
    # Join "AED x" pairs and a lone CR onto its amount.
    merged = []
    for t in tail:
        if merged and (t in ("CR", "Cr")):
            merged[-1] += " " + t
        elif merged and merged[-1] == "AED":
            merged[-1] += " " + t
        else:
            merged.append(t)
    desc = " ".join(toks[i:j])
    return lead, desc, merged


def render_page_image(rows: list[str], width=1240):
    font = ImageFont.truetype(FONT, 22)
    line_h = 34
    height = 80 + line_h * len(rows) + 60
    img = Image.new("L", (width, height), 255)
    dr = ImageDraw.Draw(img)
    y = 50
    for row in rows:
        lead, desc, tail = split_columns(row)
        if not lead and not tail:
            dr.text((60, y), row, font=font, fill=0)
        else:
            x = 60
            for t in lead:
                dr.text((x, y), t, font=font, fill=0)
                x += dr.textlength(t, font=font) + 30
            dr.text((max(x, 330), y), desc, font=font, fill=0)
            xr = width - 60
            for t in reversed(tail):
                tw = dr.textlength(t, font=font)
                dr.text((xr - tw, y), t, font=font, fill=0)
                xr -= tw + 40
        y += line_h
    return img


def photo_like(img: Image.Image, rng: random.Random):
    """A phone photo of a printed page: slight tilt, soft focus, uneven
    light, sensor noise and JPEG compression."""
    angle = rng.uniform(-2.2, 2.2)
    out = img.rotate(angle, resample=Image.BICUBIC, expand=True, fillcolor=255)
    out = out.filter(ImageFilter.GaussianBlur(radius=rng.uniform(0.6, 1.1)))
    w, h = out.size
    grad = Image.linear_gradient("L").resize((w, h)).point(lambda v: 255 - v // 6)
    out = Image.composite(out, grad, out.point(lambda v: 255 if v < 200 else 0))
    px = out.load()
    for _ in range(w * h // 60):
        x, y = rng.randrange(w), rng.randrange(h)
        px[x, y] = max(0, min(255, px[x, y] + rng.randint(-60, 60)))
    buf = io.BytesIO()
    out.convert("RGB").save(buf, "JPEG", quality=rng.randint(55, 75))
    return Image.open(io.BytesIO(buf.getvalue())).convert("L"), angle


def tesseract_lines(img: Image.Image):
    """Runs Tesseract and returns its text lines with boxes, the shape the
    phone's recogniser gives (one entry per line it found)."""
    with tempfile.TemporaryDirectory() as tmp:
        p = os.path.join(tmp, "page.png")
        img.save(p)
        tsv = subprocess.run(
            ["tesseract", p, "-", "--psm", "3", "tsv"],
            capture_output=True, text=True, check=True,
        ).stdout
    lines = {}
    for row in tsv.splitlines()[1:]:
        parts = row.split("\t")
        if len(parts) < 12 or parts[0] != "5":
            continue
        word = parts[11].strip()
        if not word:
            continue
        key = (parts[2], parts[3], parts[4])  # block, paragraph, line
        l, t, w, h = (int(parts[6]), int(parts[7]), int(parts[8]), int(parts[9]))
        lines.setdefault(key, []).append((l, t, w, h, word))
    out = []
    for words in lines.values():
        words.sort()
        # Tesseract joins a whole row into one line; the phone's recogniser
        # splits at wide gaps (separate table cells). Split the same way.
        groups = [[words[0]]]
        for wd in words[1:]:
            prev = groups[-1][-1]
            gap = wd[0] - (prev[0] + prev[2])
            if gap > max(prev[3], wd[3]) * 1.6:
                groups.append([wd])
            else:
                groups[-1].append(wd)
        for g in groups:
            left = min(x[0] for x in g)
            top = min(x[1] for x in g)
            right = max(x[0] + x[2] for x in g)
            bottom = max(x[1] + x[3] for x in g)
            if len(g) >= 2:
                # Angle from the first and last word's baselines.
                y0 = g[0][1] + g[0][3]
                y1 = g[-1][1] + g[-1][3]
                dx = (g[-1][0] + g[-1][2]) - g[0][0]
                ang = -math.degrees(math.atan2(y1 - y0, dx)) if dx > 0 else None
            else:
                ang = None
            e = {"t": " ".join(x[4] for x in g), "l": left, "tp": top,
                 "r": right, "b": bottom}
            if ang is not None:
                e["a"] = round(ang, 2)
            out.append(e)
    return out


def main():
    rng = random.Random(SEED)
    os.makedirs(os.path.join(OUT, "pdf"), exist_ok=True)
    os.makedirs(os.path.join(OUT, "ocr"), exist_ok=True)
    statements = []
    for issuer in ISSUERS:
        ocr = {}
        for i in range(PER_ISSUER):
            s = build_statement(issuer, i, rng)
            statements.append(s)
            write_pdf(s["text"], os.path.join(OUT, "pdf", f"{s['id']}.pdf"),
                      s["password"]["value"])
            rows = s["text"].split("\n")
            scan = render_page_image(rows)
            photo, angle = photo_like(scan, rng)
            ocr[s["id"]] = {
                "scan": tesseract_lines(scan),
                "photo": tesseract_lines(photo),
                "photo_tilt": round(angle, 2),
            }
            print(f"{s['id']}: {len(s['expected']['lines'])} lines", file=sys.stderr)
        with open(os.path.join(OUT, "ocr", f"{issuer}.json"), "w") as f:
            json.dump(ocr, f, separators=(",", ":"))
    with open(os.path.join(OUT, "statements.json"), "w") as f:
        json.dump(statements, f, indent=1)


if __name__ == "__main__":
    main()
