"""实验 04：带列级血缘 facet 的 COMPLETE 事件。"""
from ol import (
    NS,
    column_lineage_facet,
    dataset,
    new_run_id,
    schema_facet,
    send,
    sql_facet,
)

RAW = dataset(
    NS,
    "raw_orders",
    schema_facet([("id", "INTEGER"), ("customer_id", "INTEGER"), ("amount", "DECIMAL")]),
)

# 输出侧带上 columnLineage facet：每个输出字段依赖哪些输入字段
OUT = dataset(
    NS,
    "analytics_orders",
    {
        **schema_facet(
            [
                ("order_id", "INTEGER"),
                ("customer_id", "INTEGER"),
                ("total_amount", "DECIMAL"),
            ]
        ),
        **column_lineage_facet(
            {
                "order_id": ["id"],
                "customer_id": ["customer_id"],
                "total_amount": ["amount"],
            },
            source_name="raw_orders",
        ),
    },
)

run = new_run_id()
print(f"runId = {run}")
facets = dict(
    inputs=[RAW],
    outputs=[OUT],
    job_facets=sql_facet(
        "INSERT INTO analytics_orders SELECT id AS order_id, customer_id, amount AS total_amount FROM raw_orders"
    ),
)
send("START", run, "orders_etl", **facets)
send("COMPLETE", run, "orders_etl", **facets)
