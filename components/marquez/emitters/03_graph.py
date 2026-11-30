"""实验 03：再加一跳，形成 raw_orders -> orders_etl -> analytics_orders -> daily_agg -> daily_revenue。"""
from ol import NS, dataset, new_run_id, schema_facet, send, sql_facet

IN = dataset(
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
OUT = dataset(NS, "daily_revenue", schema_facet([("dt", "DATE"), ("revenue", "DECIMAL")]))

run = new_run_id()
print(f"runId = {run}")
facets = dict(
    inputs=[IN],
    outputs=[OUT],
    job_facets=sql_facet(
        "INSERT INTO daily_revenue SELECT DATE(created_at), SUM(total_amount) FROM analytics_orders GROUP BY 1"
    ),
)
send("START", run, "daily_agg", **facets)
send("COMPLETE", run, "daily_agg", **facets)
