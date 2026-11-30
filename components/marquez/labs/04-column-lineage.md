# 实验 04：列级血缘

**目标**：让 Marquez 记录"输出字段 ← 输入字段"的映射，并学会查询它。

## 步骤

### 1. 发送带 columnLineage facet 的事件

```bash
cd components/marquez/emitters
python3 04_column_lineage.py
```

预期：`START -> 201`、`COMPLETE -> 201`。

事件里 `analytics_orders` 的 dataset facets 多了 `columnLineage`：

```
order_id     <- raw_orders.id
customer_id  <- raw_orders.customer_id
total_amount <- raw_orders.amount
```

### 2. 查列级血缘 API

```bash
curl -s --noproxy '*' -G http://localhost:15001/api/v1/column-lineage \
  --data-urlencode "nodeId=dataset:demo:analytics_orders" \
  | jq -c '[.graph[] | select(.type=="DATASET_FIELD") | {field:.data.field, in:[.inEdges[].destination]}]'
```

预期（顺序可能不同）：

```json
[
  {"field":"customer_id","in":["datasetField:demo:raw_orders:customer_id"]},
  {"field":"order_id","in":["datasetField:demo:raw_orders:id"]},
  {"field":"total_amount","in":["datasetField:demo:raw_orders:amount"]},
  {"field":"amount","in":[]},
  {"field":"customer_id","in":[]},
  {"field":"id","in":[]}
]
```

前 3 条是输出字段（带 `in`），后 3 条是输入字段（没有入边）。

### 3. 与原字段名对照

```bash
curl -s --noproxy '*' http://localhost:15001/api/v1/namespaces/demo/datasets/analytics_orders \
  | jq -c '.fields'
```

预期：

```json
[
  {"name":"order_id","type":"INTEGER","tags":[],"description":null},
  {"name":"customer_id","type":"INTEGER","tags":[],"description":null},
  {"name":"total_amount","type":"DECIMAL","tags":[],"description":null}
]
```

列级血缘的字段名与 schema 字段名必须**精确一致**，Marquez 不做模糊匹配。

### 4. 在 UI 里看

```bash
open http://localhost:13010
```

进入 `analytics_orders` 数据集详情，切到 Column Lineage 视图，能看到字段级上下游。

## 破坏性实验：把源字段名写错

新建一张输出表 `analytics_orders_v2`，故意把 `amount` 写成 `amout`：

```bash
python3 - <<'PY'
import sys
sys.path.insert(0, ".")
from ol import NS, column_lineage_facet, dataset, new_run_id, schema_facet, send, sql_facet

RAW = dataset(NS, "raw_orders",
              schema_facet([("id", "INTEGER"), ("customer_id", "INTEGER"), ("amount", "DECIMAL")]))
OUT = dataset(NS, "analytics_orders_v2", {
    **schema_facet([("order_id", "INTEGER"), ("customer_id", "INTEGER"), ("total_amount", "DECIMAL")]),
    **column_lineage_facet({"order_id": ["id"], "total_amount": ["amout"]}, source_name="raw_orders"),
})
run = new_run_id()
kw = dict(inputs=[RAW], outputs=[OUT],
          job_facets=sql_facet("INSERT INTO analytics_orders_v2 SELECT id AS order_id, customer_id, amount AS total_amount FROM raw_orders"))
send("START", run, "orders_etl_v2", **kw)
send("COMPLETE", run, "orders_etl_v2", **kw)
PY
```

再查 v2 的列级血缘：

```bash
curl -s --noproxy '*' -G http://localhost:15001/api/v1/column-lineage \
  --data-urlencode "nodeId=dataset:demo:analytics_orders_v2" \
  | jq -c '[.graph[] | {id, in:[.inEdges[].destination]}]'
```

预期（输入字段也会作为节点出现）：

```json
[
  {"id":"datasetField:demo:analytics_orders_v2:order_id","in":["datasetField:demo:raw_orders:id"]},
  {"id":"datasetField:demo:raw_orders:id","in":[]}
]
```

`total_amount` 整条映射**消失**了：Marquez 发现 `raw_orders` 的 schema 里没有 `amout` 这个字段，就不记录这条映射，也不会造一个假的 `raw_orders:amout` 节点。

生产影响：拼错字段名不会报错、不会告警，只会让某个字段的血缘无声消失——影响分析（"改这个源字段会影响谁"）就会漏掉这张表。上线前要用真实 schema 校验列级血缘。

> 补充：对**已经存在**的 `analytics_orders` 重发错误映射不会覆盖旧值（Marquez 保留该数据集版本上第一次记录的列级血缘），所以实验用了一张新表 `analytics_orders_v2`。

## 自检

1. 列级血缘放在哪个 facet、哪一侧（输入还是输出）？
2. 为什么改列名会导致列级血缘断裂，而表级血缘不受影响？
3. `inputFields` 里需要哪些信息才能唯一定位一个源字段？
4. 列级血缘对"敏感字段追踪 / 影响分析"有什么用？
