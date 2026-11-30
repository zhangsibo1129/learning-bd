"""实验 02 破坏性实验：只发 START，不发终态。"""
import sys

from ol import NS, dataset, new_run_id, send

run = new_run_id()
print(f"runId = {run}（只发 START，不发 COMPLETE）")
send("START", run, "orders_etl", inputs=[dataset(NS, "raw_orders")], outputs=[dataset(NS, "analytics_orders")])
