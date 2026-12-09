"""Builds test/fixtures/sheets/google_export.xlsx: a SYNTHETIC budget workbook
shaped like a real Google Sheets "Download > .xlsx" export of a personal
budget (no real data). What makes it realistic:

* Budget tab: year in a number cell (exported as 2026.0), month headers are
  real dates (=DATE(year, m, 1) shown as "Jan"), Group / Item / Type columns
  with Budget and Actual rows, "GROUP TOTAL" and "TOTAL SPENT" rows.
* Ledger tab: Timestamp, Date, Group, Item, Amount... with two identical
  payments on one day, and a row split down to 0.
* Splits tab: who owes whom (Person, Settled), not spending.
* Adjust tab: a month grid without a Type column (manual top-ups).
* Investments tab: name + AED value list (holdings, not a budget).
* Config tab: hidden.

Run: python3 tool/make_google_sheet_fixture.py
"""
import datetime as dt
from openpyxl import Workbook

wb = Workbook()
led = wb.active
led.title = "Ledger"
led.append(["Timestamp", "Date", "Group", "Item", "Amount", "Comment", "Method", "SplitID", "Source"])
def d(m, day, h=12):
    return dt.datetime(2026, m, day, h, 0)
rows = [
    (d(8, 1), "FIXED", "Rent", 3000),
    (d(8, 2), "FIXED", "Phone bill", 100),
    (d(8, 3), "FLEXIBLE", "Groceries", 250.5),
    (d(8, 3), "FLEXIBLE", "Parking", 4),
    (d(8, 3), "FLEXIBLE", "Parking", 4),  # two real payments, same day
    (d(8, 9), "FLEXIBLE", "Eating out", 120),
    (d(8, 9), "FLEXIBLE", "Eating out", 0),  # split down to nothing
    (d(8, 20), "INCOME", "Salary", 10000),
    (d(9, 1), "FIXED", "Rent", 3000),
    (d(9, 5), "FLEXIBLE", "Groceries", 310),
    (d(9, 30, 23), "FLEXIBLE", "Eating out", 75),
]
for when, g, item, amt in rows:
    led.append([when, when.date(), g, item, amt, "", "", "", "shortcut"])
for r in led.iter_rows(min_row=2, min_col=1, max_col=2):
    for c in r:
        c.number_format = "m/d/yyyy h:mm:ss"

sp = wb.create_sheet("Splits")
sp.append(["Timestamp", "Date", "SplitID", "Person", "Amount", "Particulars", "Settled"])
sp.append([d(8, 9), d(8, 9).date(), "S1", "Alex", 60, "Dinner, Alex owes me", False])
sp.append([d(8, 12), d(8, 12).date(), "S2", "Sam", 25, "Taxi", True])

cfg = wb.create_sheet("Config")
cfg.append(["Groups", "FIXED", "FLEXIBLE"])
cfg.sheet_state = "hidden"

months = list(range(1, 13))
adj = wb.create_sheet("Adjust")
adj.append(["MANUAL ADJUSTMENTS"])
adj.append(["Type the amount you MISSED, not the total."])
adj.append(["Group", "Item", ""] + [dt.date(2026, m, 1) for m in months] + ["Total"])
adj.append(["FLEXIBLE", "Groceries", ""] + [None] * 7 + [999] + [None] * 4 + [999])

b = wb.create_sheet("Budget")
b.append(["BUDGET", 2026.0, "◀ pick year"])
b.append(["Group", "Item", "Type"] + [dt.date(2026, m, 1) for m in months] + ["Total", "Avg"])
for c in b[2][3:15]:
    c.number_format = "mmm"
def line(group, item, budget, actual):
    b.append([group, item, "Budget"] + budget + [sum(budget), sum(budget) / 12])
    b.append(["", "", "Actual"] + actual + [sum(actual), 0])
z = [0] * 12
def act(**by_month):
    a = [0] * 12
    for k, v in by_month.items():
        a[int(k[1:]) - 1] = v
    return a
line("INCOME", "Salary", [10000] * 12, act(m8=10000))
line("FIXED", "Rent", [3000] * 12, act(m8=3000, m9=3000))
line("", "Phone bill", [100] * 6 + [120] * 6, act(m8=100))
line("FLEXIBLE", "Groceries", [800] * 12, act(m8=250.5, m9=310))
line("", "Parking", [50] * 12, act(m8=8))
line("", "Eating out", [400] * 12, act(m8=120, m9=75))
# Kept only on this tab: typed straight into the Actual row, never in Ledger.
line("", "Vitamins", [60] * 12, act(m8=60, m9=60))
b.append([])
b.append(["FIXED", "GROUP TOTAL", "Budget"] + [3100] * 6 + [3120] * 6)
b.append(["", "", "Actual"] + act(m8=3100, m9=3000))
b.append(["FLEXIBLE", "GROUP TOTAL", "Budget"] + [1310] * 12)
b.append([])
b.append(["", "TOTAL SPENT", ""] + act(m8=3538.5, m9=3445))
b.append(["", "SAVED", ""] + act(m8=6461.5))

inv = wb.create_sheet("Investments")
inv.append(["INVESTMENTS"])
inv.append(["Name", "Platform", "Value (AED)"])
inv.append(["Index fund", "Broker A", 12000])
inv.append(["Gold coins", "Jeweller", 4500])
inv.append(["Car loan outstanding", "Bank B", 40000])

wb.save("test/fixtures/sheets/google_export.xlsx")
print("wrote test/fixtures/sheets/google_export.xlsx")
