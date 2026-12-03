"""
Weekly household counts for all 102 weeks.
Shows where enrollment levels off, which decides the baseline window.

Put this next to verify_p2_large.py and run the same way:
    python weekly_check.py > weekly.txt
"""
import pandas as pd

# If your CSVs are in a 'dataset' subfolder, change this to "dataset/"
PREFIX = "dataset/"

PATH = PREFIX + "transaction_data.csv"

# Column names are mixed case in this file, so match them case-insensitively.
header = pd.read_csv(PATH, nrows=0).columns
want = ["household_key", "basket_id", "sales_value", "week_no"]
cols = [c for c in header if c.lower() in want]

tx = pd.read_csv(PATH, usecols=cols)
tx.columns = [c.upper() for c in tx.columns]

wkly = tx.groupby("WEEK_NO").agg(
    households=("HOUSEHOLD_KEY", "nunique"),
    baskets=("BASKET_ID", "nunique"),
    spend=("SALES_VALUE", "sum"),
)
wkly["spend_per_hh"] = (wkly["spend"] / wkly["households"]).round(2)
wkly["spend"] = wkly["spend"].round(0)

print("All 102 weeks:")
print(wkly.to_string())
