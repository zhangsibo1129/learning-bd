"""实验 02：一条完整事件（START + COMPLETE），产生一条 raw_orders -> analytics_orders 的边。"""
import sys

from ol import NS, dataset, new_run_id, schema_facet, send, sql_facet

RAW = dataset(
    NS,
    "raw_orders",
    schema_facet([("id", "INTEGER"), ("customer_id", "INTEGER"), ("amount", "DECIMAL")]),
)
OUT = dataset(
    NS,
    "analytics_orders",
    schema_facet(
        [
            ("order_id", "INTEGER"),
            ("customer_id", "INTEGER"),
            ("total_amount", "DECIMAL"),
        ]
    ),
)

run = new_run_id()
print(f"runId = {run}")
facets = dict(
    inputs=[RAW],
    outputs=[OUT],
    job_facets=sql_facet(
        "INSERT INTO analytics_orders SELECT id, customer_id, amount FROM raw_orders"
    ),
)
send("START", run, "orders_etl", **facets)
send("COMPLETE", run, "orders_etl", **facets)
