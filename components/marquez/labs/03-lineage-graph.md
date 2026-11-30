# 实验 03：多跳血缘图

**目标**：串起一条两跳链路，理解 `depth` 参数和节点命名。

链路：

```
raw_orders --orders_etl--> analytics_orders --daily_agg--> daily_revenue
```

## 步骤

### 1

### . 补上第二跳

```bash
cd components/marquez/emitters
python3 03_graph.py
```

预期：`START -> 201`、`COMPLETE -> 201`。

### 2. 从中间节点往外扩

```bash
curl -s --noproxy '*' -G http://localhost:15001/api/v1/lineage \
  --data-urlencode "nodeId=dataset:demo:analytics_orders" \
  --data-urlencode "depth=0" \
  | jq -c '[.graph[].id] | sort'
```

预期（只有直接相邻的一圈）：

```json
["dataset:demo:analytics_orders","dataset:demo:raw_orders","job:demo:orders_etl"]
```

### 3. 把 depth 加到 1

```bash
curl -s --noproxy '*' -G http://localhost:15001/api/v1/lineage \
  --data-urlencode "nodeId=dataset:demo:analytics_orders" \
  --data-urlencode "depth=1" \
  | jq -c '[.graph[].id] | sort'
```

预期（多出下游一跳）：

```json
["dataset:demo:analytics_orders","dataset:demo:daily_revenue","dataset:demo:raw_orders","job:demo:daily_agg","job:demo:orders_etl"]
```

实测结论：`depth=0` = 直接相邻；`depth=1` = 再往外扩一层（相对于"0 跳起步"多一层）。本例图很小，`depth=1` 与 `depth=2` 结果相同。

### 4. 看完整边列表

```bash
curl -s --noproxy '*' -G http://localhost:15001/api/v1/lineage \
  --data-urlencode "nodeId=dataset:demo:raw_orders" \
  --data-urlencode "depth=1" \
  | jq -c '[.graph[].inEdges[] | .origin+" -> "+.destination] | unique | sort'
```

预期：

```json
[
  "dataset:demo:analytics_orders -> job:demo:daily_agg",
  "dataset:demo:raw_orders -> job:demo:orders_etl",
  "job:demo:daily_agg -> dataset:demo:daily_revenue",
  "job:demo:orders_etl -> dataset:demo:analytics_orders"
]
```

### 5. 用 UI 看

```bash
open http://localhost:13010
```

在 Search 里搜 `analytics_orders`，打开数据集详情，能看到上游 / 下游、对应 job 以及 job 上的 SQL。

## 破坏性实验：把输入写进另一个 Namespace

Marquez 的节点身份是 `namespace + name`。下面把第二跳的输入改成 `demo2`，模拟"采集端把数据源配错了"：

```bash
python3 - <<'PY'
import sys
sys.path.insert(0, ".")
from ol import NS, dataset, new_run_id, send, sql_facet

inp = dataset("demo2", "analytics_orders")   # 写错：多了个 demo2
out = dataset(NS, "daily_revenue")
run = new_run_id()
kw = dict(inputs=[inp], outputs=[out],
          job_facets=sql_facet("INSERT INTO daily_revenue SELECT ... FROM analytics_orders"))
send("START", run, "daily_agg_bad_ns", **kw)
send("COMPLETE", run, "daily_agg_bad_ns", **kw)
PY
```

查 `daily_revenue` 的直接上游：

```bash
curl -s --noproxy '*' -G http://localhost:15001/api/v1/lineage \
  --data-urlencode "nodeId=dataset:demo:daily_revenue" \
  --data-urlencode "depth=0" \
  | jq -c '[.graph[].id] | sort'
```

预期：

```json
["dataset:demo2:analytics_orders","dataset:demo:daily_revenue","job:demo:daily_agg_bad_ns"]
```

注意：`dataset:demo:analytics_orders` **不在**里面了，最新一次写入把 `daily_revenue` 的上游换成了 `demo2:analytics_orders`——链路断成两段。UI 上看起来就像"这张表突然换了个上游"。

修复方式不是改数据，而是统一采集端的 namespace 约定（例如都用 `postgres://prod-db:5432`），并修正 job 配置后重新上报。

## 自检

1. `depth=0` 和 `depth=1` 的区别是什么？
2. 为什么 namespace 写错不会报错，而是静默改接上游？
3. 节点 id 的格式是什么？
4. 一个 dataset 的上游 / 下游分别是什么意思？
