"""实验 05：多对一 / 一对多的列级血缘。

- 多对一：gross_amount 依赖 amount 和 tax_rate 两个源字段
- 一对多：amount 同时被 net_amount 和 gross_amount 依赖
"""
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
    "raw_orders_v2",
    schema_facet(
        [
            ("id", "INTEGER"),
            ("customer_id", "INTEGER"),
            ("amount", "DECIMAL"),
            ("tax_rate", "DECIMAL"),
        ]
    ),
)

OUT = dataset(
    NS,
    "order_facts",
    {
        **schema_facet(
            [
                ("order_id", "INTEGER"),
                ("customer_id", "INTEGER"),
                ("net_amount", "DECIMAL"),
                ("gross_amount", "DECIMAL"),
            ]
        ),
        **column_lineage_facet(
            {
                "order_id": ["id"],
                "customer_id": ["customer_id"],
                "net_amount": ["amount"],
                "gross_amount": ["amount", "tax_rate"],
            },
            source_name="raw_orders_v2",
        ),
    },
)

run = new_run_id()
print(f"runId = {run}")
facets = dict(
    inputs=[RAW],
    outputs=[OUT],
    job_facets=sql_facet(
        "INSERT INTO order_facts "
        "SELECT id AS order_id, customer_id, amount AS net_amount, "
        "amount * (1 + tax_rate) AS gross_amount FROM raw_orders_v2"
    ),
)
send("START", run, "order_facts_etl", **facets)
send("COMPLETE", run, "order_facts_etl", **facets)
