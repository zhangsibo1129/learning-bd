# 实验 02：表级与列级血缘

**目标**：建立两跳血缘链路，理解表级边与列级映射的存储位置，并观察列名不匹配时的静默丢失。

依赖实验 01 已创建 `equipment` 表。

> 实验 01～03 的创建命令都只需执行一次。重复执行会返回 `409 Entity already exists`（`jq` 取字段得到 null），属正常现象；用 GET 校验或 `./scripts/om.sh clean` 重来。

## 1. 创建下游两张表

```bash
./scripts/om.sh api POST /api/v1/tables "$(cat data/02-table-equipment-clean.json)" \
  | jq '{fullyQualifiedName}'
./scripts/om.sh api POST /api/v1/tables "$(cat data/02-table-fault-summary.json)" \
  | jq '{fullyQualifiedName}'
```

## 2. 写入第一跳血缘：equipment → equipment_clean

血缘接口是 `PUT /api/v1/lineage`，`fromEntity` 与 `toEntity` 用实体 id（不是 FQN）。

```bash
B=equipment_platform_pg.equipment.public
EQ=$(./scripts/om.sh api GET "/api/v1/tables/name/$B.equipment" | jq -r .id)
CLEAN=$(./scripts/om.sh api GET "/api/v1/tables/name/$B.equipment_clean" | jq -r .id)

./scripts/om.sh api PUT /api/v1/lineage "$(cat <<JSON
{
  "edge": {
    "fromEntity": {"id": "$EQ", "type": "table"},
    "toEntity": {"id": "$CLEAN", "type": "table"},
    "lineageDetails": {
      "sqlQuery": "INSERT INTO equipment_clean SELECT equipment_id,name,factory_id,status FROM equipment",
      "columnsLineage": [
        {"fromColumns": ["$B.equipment.equipment_id"], "toColumn": "$B.equipment_clean.equipment_id"},
        {"fromColumns": ["$B.equipment.name"], "toColumn": "$B.equipment_clean.name"},
        {"fromColumns": ["$B.equipment.factory_id"], "toColumn": "$B.equipment_clean.factory_id"},
        {"fromColumns": ["$B.equipment.status"], "toColumn": "$B.equipment_clean.status"}
      ]
    }
  }
}
JSON
)"
```

预期：HTTP 200，响应体为空（写入成功不等于返回实体）。

## 3. 写入第二跳血缘：equipment_clean → equipment_fault_summary

```bash
SUM=$(./scripts/om.sh api GET "/api/v1/tables/name/$B.equipment_fault_summary" | jq -r .id)

./scripts/om.sh api PUT /api/v1/lineage "$(cat <<JSON
{
  "edge": {
    "fromEntity": {"id": "$CLEAN", "type": "table"},
    "toEntity": {"id": "$SUM", "type": "table"},
    "lineageDetails": {
      "sqlQuery": "INSERT INTO equipment_fault_summary SELECT factory_id, COUNT(*) equipment_count, SUM(CASE WHEN status='FAULT' THEN 1 ELSE 0 END) fault_count FROM equipment_clean GROUP BY factory_id",
      "columnsLineage": [
        {"fromColumns": ["$B.equipment_clean.factory_id"], "toColumn": "$B.equipment_fault_summary.factory_id"},
        {"fromColumns": ["$B.equipment_clean.equipment_id"], "toColumn": "$B.equipment_fault_summary.equipment_count"},
        {"fromColumns": ["$B.equipment_clean.status"], "toColumn": "$B.equipment_fault_summary.fault_count"}
      ]
    }
  }
}
JSON
)"
```

## 4. 查看表级血缘图

```bash
./scripts/om.sh api GET "/api/v1/lineage/getLineage?fqn=$B.equipment_fault_summary&type=table&upstreamDepth=3&downstreamDepth=0" \
  | jq '{nodes: (.nodes | keys), upstreamEdges: (.upstreamEdges | keys)}'
```

预期：

- `nodes` 包含 `equipment`、`equipment_clean`、`equipment_fault_summary` 三个 FQN；
- `upstreamEdges` 是对象，key 形如 `上游FQN--->下游FQN`。

`upstreamDepth` 控制向上追溯的跳数，`downstreamDepth` 控制向下。

## 5. 查看列级血缘

表级图不直接返回列映射，需要按边查询：

```bash
./scripts/om.sh api GET "/api/v1/lineage/getLineageEdge/$CLEAN/$SUM" \
  | jq '.edge | {sqlQuery, columns: [.columnsLineage[] | {from: .fromColumns, to: .toColumn}]}'
```

预期 `fault_count` 的来源是 `equipment_clean.status`，`equipment_count` 的来源是 `equipment_clean.equipment_id`。

这体现了聚合血缘的特点：**一个目标列可以来自多个源列，一个源列也可以流向多个目标列**。

## 破坏性实验：列名写错

```bash
./scripts/om.sh api PUT /api/v1/lineage "$(cat <<JSON
{
  "edge": {
    "fromEntity": {"id": "$CLEAN", "type": "table"},
    "toEntity": {"id": "$SUM", "type": "table"},
    "lineageDetails": {
      "sqlQuery": "bad column test",
      "columnsLineage": [
        {"fromColumns": ["$B.equipment_clean.statusX"], "toColumn": "$B.equipment_fault_summary.fault_count"}
      ]
    }
  }
}
JSON
)"
./scripts/om.sh api GET "/api/v1/lineage/getLineageEdge/$CLEAN/$SUM" | jq '.edge | {sqlQuery, columnsLineage}'
```

预期：

```json
{
  "sqlQuery": "bad column test",
  "columnsLineage": []
}
```

表级边仍然存在，但列级映射被整条清空——**不会报错**。生产接入时必须校验列 FQN，否则血缘"看起来有，实际没有列级信息"。

恢复正确映射：重新执行第 3 步。

## 自检

1. 为什么 `fromEntity` 用 id，而不是直接用 FQN？
2. 表级血缘与列级血缘分别存在哪里？
3. 列名写错时为什么没有报错？如何在上线前发现？
4. 聚合查询中一个目标列对应多个源列，`columnsLineage` 如何表达？
