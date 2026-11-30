# 实验 02：第一条血缘事件

**目标**：发一条 START + COMPLETE，理解 Run 的状态、以及血缘边是在什么时候产生的。

## 步骤

### 1. 发送事件

```bash
cd components/marquez/emitters
python3 01_minimal.py
```

预期（Marquez 接收成功，返回 201 且 body 为空，所以后面只有一个空格）：

```
runId = 8f09b838-...
START    -> 201 
COMPLETE -> 201 
```

### 2. 查 Namespace 与 Job

```bash
curl -s --noproxy '*' http://localhost:15001/api/v1/namespaces | jq -c '[.namespaces[].name]'
curl -s --noproxy '*' http://localhost:15001/api/v1/namespaces/demo/jobs \
  | jq -c '.jobs[] | {name, state: .latestRun.state}'
```

预期：

```
["default","demo"]
{"name":"orders_etl","state":"COMPLETED"}
```

注意：事件里发的是 `COMPLETE`，Marquez 落库的状态是 `COMPLETED`。

### 3. 查 Dataset

```bash
curl -s --noproxy '*' "http://localhost:15001/api/v1/namespaces/demo/datasets?limit=10" \
  | jq -c '[.datasets[].name]'
```

预期：

```
["analytics_orders","raw_orders"]
```

### 4. 查这次运行的完整记录

```bash
curl -s --noproxy '*' http://localhost:15001/api/v1/namespaces/demo/jobs/orders_etl/runs \
  | jq -c '.runs[0] | {id, state, createdAt, endedAt}'
```

预期：`state` 为 `COMPLETED`，`endedAt` 不为 `null`。

### 5. 查血缘边

```bash
curl -s --noproxy '*' -G http://localhost:15001/api/v1/lineage \
  --data-urlencode "nodeId=dataset:demo:raw_orders" \
  --data-urlencode "depth=0" \
  | jq -c '{nodes:(.graph|map(.id)|sort), edges:([.graph[].inEdges[] | .origin+" -> "+.destination]|unique)}'
```

预期：

```json
{
  "nodes": ["dataset:demo:analytics_orders","dataset:demo:raw_orders","job:demo:orders_etl"],
  "edges": ["dataset:demo:raw_orders -> job:demo:orders_etl","job:demo:orders_etl -> dataset:demo:analytics_orders"]
}
```

Marquez 的血缘图返回的是**节点数组**（`graph`），边挂在节点的 `inEdges` / `outEdges` 里，没有独立的边列表——所以上面的 jq 把 `inEdges` 汇总去重。

## 破坏性实验：只发 START 不发终态

```bash
python3 02_start_only.py
```

再看作业的最新运行：

```bash
curl -s --noproxy '*' http://localhost:15001/api/v1/namespaces/demo/jobs/orders_etl \
  | jq -c '.latestRun | {id, state, endedAt}'
```

预期：`state` 是 `RUNNING`，`endedAt` 是 `null`。

再确认血缘边数量没变：

```bash
curl -s --noproxy '*' -G http://localhost:15001/api/v1/lineage \
  --data-urlencode "nodeId=dataset:demo:raw_orders" \
  --data-urlencode "depth=0" \
  | jq '[.graph[].inEdges[] | .origin+ .destination] | unique | length'
```

预期仍是 `2`。Marquez 只在运行进入终态（COMPLETED/FAILED/ABORTED）时固化输入输出的血缘关系；一个永远 RUNNING 的 run 不会新增边。

生产影响：如果采集端只发 START（进程崩溃、网络断开、为了省事件只发首条），血缘图会缺边，且该运行永远不会结束。**终态事件必须发。**

## 自检

1. START 和 COMPLETE 用的 `runId` 为什么必须相同？
2. 血缘边由哪个事件产生？为什么这样设计？
3. `latestRun` 停留在 RUNNING 会造成什么排障困难？
4. 事件类型 `COMPLETE` 和运行状态 `COMPLETED` 是同一个东西吗？
