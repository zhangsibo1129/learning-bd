# 实验 04：搜索与影响分析

**目标**：用目录搜索定位数据资产，用血缘反向估算变更影响，并验证搜索索引是派生数据而不是权威存储。

依赖实验 01～03 已完成。

## 1. 全文搜索表

```bash
./scripts/om.sh api GET '/api/v1/search/query?q=equipment&index=table_search_index&from=0&size=10' \
  | jq '{total: .hits.total.value, names: [.hits.hits[]._source.fullyQualifiedName]}'
```

预期 `total = 3`，命中 `equipment`、`equipment_clean`、`equipment_fault_summary`。

中文描述也能搜到（匹配表描述）：

```bash
Q=$(python3 -c 'import urllib.parse;print(urllib.parse.quote("故障"))')
./scripts/om.sh api GET "/api/v1/search/query?q=$Q&index=table_search_index" \
  | jq '{names: [.hits.hits[]._source.fullyQualifiedName]}'
```

预期只命中 `equipment_fault_summary`（描述为"按工厂聚合的设备数量与故障数量"）。

## 2. 搜索列

```bash
./scripts/om.sh api GET '/api/v1/search/query?q=purchase_cost&index=column_search_index' \
  | jq '{names: [.hits.hits[]._source.fullyQualifiedName]}'
```

列索引独立于表索引，适合"我只知道字段名，想知道它在哪些表里"的场景。

## 3. 按标签过滤

先取标签过滤条件，再用 `query_filter` 传给搜索接口：

```bash
QF=$(python3 -c 'import json,urllib.parse;print(urllib.parse.quote(json.dumps({"query":{"bool":{"must":[{"term":{"tags.tagFQN":"Confidential.Cost"}}]}}})))')

./scripts/om.sh api GET "/api/v1/search/query?q=*&index=column_search_index&query_filter=$QF" \
  | jq '{names: [.hits.hits[]._source.fullyQualifiedName]}'
```

预期只返回 `equipment.purchase_cost`。

这说明标签已经同步进搜索索引，可以支撑"找出所有敏感字段"这类治理查询。

## 4. 影响分析：从下游表反查列映射

`getLineage` 只展开表级图，列级映射要按边查询。两步组合：

```bash
B=equipment_platform_pg.equipment.public
CLEAN=$(./scripts/om.sh api GET "/api/v1/tables/name/$B.equipment_clean" | jq -r .id)

# 第一步：找到所有下游表
./scripts/om.sh api GET "/api/v1/lineage/getLineage?fqn=$B.equipment_clean&type=table&upstreamDepth=0&downstreamDepth=2" \
  | jq '.downstreamEdges | keys'

# 第二步：对每条边看列映射
SUM=$(./scripts/om.sh api GET "/api/v1/tables/name/$B.equipment_fault_summary" | jq -r .id)
./scripts/om.sh api GET "/api/v1/lineage/getLineageEdge/$CLEAN/$SUM" \
  | jq '.edge.columnsLineage[] | {from: .fromColumns, to: .toColumn}'
```

预期能看到 `equipment_clean.status → equipment_fault_summary.fault_count`，即"改状态口径会影响故障汇总"。

注意：OpenMetadata 1.13 没有独立的列实体路由（`/api/v1/lineage/column/...` 返回 404），列级影响分析必须"表级展开 + 列映射查询"组合完成。

## 破坏性实验：硬删除后索引消失

```bash
SUM=$(./scripts/om.sh api GET "/api/v1/tables/name/$B.equipment_fault_summary" | jq -r .id)

./scripts/om.sh api DELETE "/api/v1/tables/$SUM?hardDelete=true" >/dev/null
sleep 5

./scripts/om.sh api GET '/api/v1/search/query?q=equipment&index=table_search_index' \
  | jq '{total: .hits.total.value, names: [.hits.hits[]._source.fullyQualifiedName]}'
```

预期 `total` 从 3 变成 2，`equipment_fault_summary` 从搜索中消失。同时它的血缘关系也一并失效。

这说明：**搜索索引只是元数据服务的派生副本，权威数据在 PostgreSQL + 实体存储中**。索引可以重建，不能拿索引当数据源。

如果要验证软删除，用 `hardDelete=false`：实体被标记 `deleted=true`，仍能在索引里看到，但不应作为正常资产统计。

## 恢复实验环境

```bash
./scripts/om.sh api POST /api/v1/tables "$(cat data/02-table-fault-summary.json)" | jq '{fullyQualifiedName}'
```

重建表后需要重新执行实验 02 第 3 步恢复血缘。

## 自检

1. 为什么搜索索引不是权威存储？删索引和删元数据分别会发生什么？
2. 标签过滤搜索依赖什么同步机制？
3. 列级影响分析为什么不能用单个接口完成？
4. 软删除与硬删除在索引里的表现有什么不同？
