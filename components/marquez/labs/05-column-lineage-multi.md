# 实验 05：多对一 / 一对多的列级血缘

**目标**：理解 `inputFields` 是数组——一个输出字段可以依赖多个源字段，同一个源字段也可以被多个输出字段引用。

## 概念

| 形态 | 含义 | 本实验例子 |
| --- | --- | --- |
| 多对一 | 多个源字段 → 一个输出字段 | `gross_amount ← amount + tax_rate` |
| 一对多 | 一个源字段 → 多个输出字段 | `amount → net_amount`、`amount → gross_amount` |

注意：这里说的是**字段基数**，不是表数量。多对一既可以来自同一张表，也可以跨表；本实验用同一张输入表，便于聚焦 facet 结构。

## 步骤

### 1. 发送事件

```bash
cd components/marquez/emitters
python3 05_column_lineage_multi.py
```

预期：

```
runId = ...
START    -> 201 
COMPLETE -> 201 
```

事件里 `order_facts` 的 `columnLineage` 映射是：

```
order_id      <- raw_orders_v2.id
customer_id   <- raw_orders_v2.customer_id
net_amount    <- raw_orders_v2.amount
gross_amount  <- raw_orders_v2.amount + raw_orders_v2.tax_rate
```

`gross_amount` 的 `inputFields` 有两个元素，这就是多对一；`amount` 同时出现在 `net_amount` 和 `gross_amount` 的 `inputFields` 里，这就是一对多。

### 2. 查列级血缘

```bash
curl -s --noproxy '*' -G http://localhost:15001/api/v1/column-lineage \
  --data-urlencode "nodeId=dataset:demo:order_facts" \
  | jq -c '[.graph[] | select(.type=="DATASET_FIELD") | {field:.data.field, in:[.inEdges[].destination]}]'
```

预期（顺序可能不同）：

```json
[
  {"field":"customer_id","in":["datasetField:demo:raw_orders_v2:customer_id"]},
  {"field":"gross_amount","in":["datasetField:demo:raw_orders_v2:amount","datasetField:demo:raw_orders_v2:tax_rate"]},
  {"field":"net_amount","in":["datasetField:demo:raw_orders_v2:amount"]},
  {"field":"order_id","in":["datasetField:demo:raw_orders_v2:id"]},
  {"field":"amount","in":[]},
  {"field":"customer_id","in":[]},
  {"field":"id","in":[]},
  {"field":"tax_rate","in":[]}
]
```

### 3. 怎么读这个结果

- `gross_amount` 的 `in` 有 **2 个元素**：`amount` 和 `tax_rate`，这就是多对一。
- `amount` 同时出现在 `net_amount` 和 `gross_amount` 的 `in` 里：同一个源字段被两个输出字段依赖，这就是一对多。
- 后面 4 条 `in: []` 是输入字段节点（`amount`、`customer_id`、`id`、`tax_rate`），它们是边的起点。

### 4. 在 UI 里看

```bash
open http://localhost:13010
```

进入 `order_facts` 数据集详情，切到 Column Lineage 视图：`gross_amount` 会有两条入边，`amount` 会同时连向 `net_amount` 和 `gross_amount`。

## 破坏性实验：多对一漏写一个源字段

用一张新输出表 `order_facts_partial`，把 `gross_amount` 的依赖从 `amount + tax_rate` 改成只有 `amount`：

```bash
cd components/marquez/emitters
python3 - <<'PY'
import sys
sys.path.insert(0, ".")
from ol import NS, column_lineage_facet, dataset, new_run_id, schema_facet, send, sql_facet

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
    "order_facts_partial",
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
                "gross_amount": ["amount"],
            },
            source_name="raw_orders_v2",
        ),
    },
)
run = new_run_id()
kw = dict(
    inputs=[RAW],
    outputs=[OUT],
    job_facets=sql_facet(
        "INSERT INTO order_facts_partial "
        "SELECT id AS order_id, customer_id, amount AS net_amount, "
        "amount AS gross_amount FROM raw_orders_v2"
    ),
)
send("START", run, "order_facts_partial_etl", **kw)
send("COMPLETE", run, "order_facts_partial_etl", **kw)
PY
```

再查：

```bash
curl -s --noproxy '*' -G http://localhost:15001/api/v1/column-lineage \
  --data-urlencode "nodeId=dataset:demo:order_facts_partial" \
  | jq -c '[.graph[] | select(.type=="DATASET_FIELD") | {field:.data.field, in:[.inEdges[].destination]}]'
```

预期：

```json
[
  {"field":"customer_id","in":["datasetField:demo:raw_orders_v2:customer_id"]},
  {"field":"gross_amount","in":["datasetField:demo:raw_orders_v2:amount"]},
  {"field":"net_amount","in":["datasetField:demo:raw_orders_v2:amount"]},
  {"field":"order_id","in":["datasetField:demo:raw_orders_v2:id"]},
  {"field":"amount","in":[]},
  {"field":"customer_id","in":[]},
  {"field":"id","in":[]}
]
```

`gross_amount` 只剩一条入边，`tax_rate` 节点整个消失——没有报错，也没有告警。

生产影响：多对一漏写一个源字段，血缘看起来仍然“正常”，但 `tax_rate → gross_amount` 这条依赖已经丢了。做“改这个字段会影响谁”的分析时会漏掉 `gross_amount`，敏感字段追踪也会断在这里。

> 注意：对已经存在的 `order_facts` 重发不同的映射不会覆盖旧列级血缘（Marquez 保留该数据集版本上第一次记录的映射），所以这里用了一张新表 `order_facts_partial`。

## 常见误区

- **多对一 ≠ 多张输入表**。它描述的是一个输出字段的 `inputFields` 有多个元素；这些元素可以来自同一张表，也可以来自不同表。
- **一对多 ≠ 重复边**。Marquez 不会为同一个源字段造多条重复边，而是让同一个源字段出现在多个输出字段的 `inputFields` 里。
- **不要拆成多条单源映射**。一个输出字段依赖两个源字段时，必须把它们放进同一个 `inputFields` 数组；拆开会漏依赖。

## 自检

1. 多对一在 `columnLineage` facet 里体现为哪个字段的长度？
2. 一对多在查询结果里怎么识别？
3. 跨表多对一时，`inputFields` 的每个元素需要哪些信息？
4. 多对一漏写一个源字段，Marquez 会报错吗？会有什么后果？
