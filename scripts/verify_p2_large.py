"""
P2 verification — transaction_data.csv and causal_data.csv
Run from the folder containing the dunnhumby CSVs:
    python verify_p2_large.py
Prints summary statistics only. Paste the output back into the chat.
"""
import pandas as pd

# ---------- transaction_data ----------
print("=" * 60)
print("TRANSACTION_DATA")
print("=" * 60)

tx = pd.read_csv("dataset/transaction_data.csv")
tx.columns = [c.upper() for c in tx.columns]

print("rows:", len(tx))
print("columns:", list(tx.columns))
print("distinct households:", tx["HOUSEHOLD_KEY"].nunique())
print("distinct baskets:", tx["BASKET_ID"].nunique())
print("distinct products:", tx["PRODUCT_ID"].nunique())
print("distinct stores:", tx["STORE_ID"].nunique())
print("day range:", tx["DAY"].min(), "-", tx["DAY"].max())
print("week range:", tx["WEEK_NO"].min(), "-", tx["WEEK_NO"].max())

print("\nsales_value: min %.2f median %.2f mean %.2f max %.2f"
      % (tx["SALES_VALUE"].min(), tx["SALES_VALUE"].median(),
         tx["SALES_VALUE"].mean(), tx["SALES_VALUE"].max()))
print("negative or zero sales_value rows:", (tx["SALES_VALUE"] <= 0).sum())
print("negative quantity rows:", (tx["QUANTITY"] < 0).sum())
print("quantity: median %s max %s" % (tx["QUANTITY"].median(), tx["QUANTITY"].max()))

# how long is each household active
wk = tx.groupby("HOUSEHOLD_KEY")["WEEK_NO"]
active = wk.nunique()
print("\nactive weeks per household: min %d median %d mean %.1f max %d"
      % (active.min(), active.median(), active.mean(), active.max()))
print("households active in <26 weeks:", (active < 26).sum())
print("households active in 90+ weeks:", (active >= 90).sum())

span = (wk.max() - wk.min())
print("week span (last-first) per household: median %d" % span.median())

# weekly totals - for seasonality
wkly = tx.groupby("WEEK_NO").agg(
    spend=("SALES_VALUE", "sum"),
    baskets=("BASKET_ID", "nunique"),
    hh=("HOUSEHOLD_KEY", "nunique"),
)
print("\nweekly spend: min %.0f median %.0f max %.0f"
      % (wkly["spend"].min(), wkly["spend"].median(), wkly["spend"].max()))
print("weekly active households: min %d median %d max %d"
      % (wkly["hh"].min(), wkly["hh"].median(), wkly["hh"].max()))
print("\nfirst 6 weeks:")
print(wkly.head(6).to_string())
print("last 6 weeks:")
print(wkly.tail(6).to_string())

# pre-campaign baseline check (campaigns start day 224 ~ week 33)
pre = tx[tx["DAY"] < 224]
print("\npre-campaign window (day < 224):")
print("  rows: %d  households: %d  weeks: %d"
      % (len(pre), pre["HOUSEHOLD_KEY"].nunique(), pre["WEEK_NO"].nunique()))

# discount columns
for c in ["RETAIL_DISC", "COUPON_DISC", "COUPON_MATCH_DISC"]:
    if c in tx.columns:
        nz = (tx[c] != 0).sum()
        print("%s: nonzero %d (%.1f%%)  min %.2f max %.2f"
              % (c, nz, 100 * nz / len(tx), tx[c].min(), tx[c].max()))

# ---------- causal_data ----------
print("\n" + "=" * 60)
print("CAUSAL_DATA")
print("=" * 60)

cs = pd.read_csv("dataset/causal_data.csv")
cs.columns = [c.upper() for c in cs.columns]

print("rows:", len(cs))
print("columns:", list(cs.columns))
print("distinct products:", cs["PRODUCT_ID"].nunique())
print("distinct stores:", cs["STORE_ID"].nunique())
print("week range:", cs["WEEK_NO"].min(), "-", cs["WEEK_NO"].max())

print("\ndisplay value counts:")
print(cs["DISPLAY"].astype(str).value_counts().head(12).to_string())
print("\nmailer value counts:")
print(cs["MAILER"].astype(str).value_counts().head(12).to_string())

# treatment switching: does a product-store pair change promo status over time?
cs["ON_DISPLAY"] = cs["DISPLAY"].astype(str) != "0"
cs["ON_MAILER"] = cs["MAILER"].astype(str) != "0"
ps = cs.groupby(["PRODUCT_ID", "STORE_ID"]).agg(
    weeks=("WEEK_NO", "nunique"),
    disp=("ON_DISPLAY", "nunique"),
    mail=("ON_MAILER", "nunique"),
)
print("\nproduct-store pairs:", len(ps))
print("pairs observed in 10+ weeks:", (ps["weeks"] >= 10).sum())
print("pairs that SWITCH display status:", (ps["disp"] > 1).sum())
print("pairs that SWITCH mailer status:", (ps["mail"] > 1).sum())
print("pairs with 10+ weeks AND a display switch:",
      ((ps["weeks"] >= 10) & (ps["disp"] > 1)).sum())

# overlap with transactions
tx_ps = set(zip(tx["PRODUCT_ID"], tx["STORE_ID"]))
cs_ps = set(zip(cs["PRODUCT_ID"], cs["STORE_ID"]))
print("\nproduct-store pairs in transactions:", len(tx_ps))
print("pairs in causal_data:", len(cs_ps))
print("overlap:", len(tx_ps & cs_ps))
