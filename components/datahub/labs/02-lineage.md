# 实验 02：表级与列级血缘

**目标**：建立两跳血缘，区分表级边与列级映射，并观察 DataHub 对字段 URN 不做存在性校验的后果。

依赖实验 01 已完成。

## 1. 创建下游两张表

```bash
./scripts/dh.sh ingest data/02-datasets-downstream.json
```

预期 `ingested 4 aspect(s), 0 failed`（两张表各 2 个 aspect）。

## 2. 写入血缘

```bash
./scripts/dh.sh ingest data/02-lineage.json
```

预期 `ingested 2 aspect(s), 0 failed`。

`data/02-lineage.json` 里每条记录是一个 `upstreamLineage` aspect：

- `upstreams`：表级上游 + 转换类型 `TRANSFORMED`；
- `fineGrainedLineages`：列级映射，`upstreams` / `downstreams` 用 schemaField URN。

## 3. 查表级血缘

```bash
B=equipment_platform.public
./scripts/dh.sh lineage "urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment_clean,PROD)" DOWNSTREAM
```

预期：

```json
{
  "total": 1,
  "relationships": [
    {"type": "DownstreamOf", "degree": 1, "entity": {"name": "equipment_fault_summary"}}
  ]
}
```

> 血缘图是异步构建的：刚写入时可能返回 `total: 0`，等待十几秒再查即可。

再查两跳：

```bash
./scripts/dh.sh lineage "urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment,PROD)" DOWNSTREAM
```

DataHub 的 `dataset.lineage` 默认返回一跳；要两跳需要 `searchAcrossLineage`，但它依赖搜索侧的血缘图索引，手工写入后常常滞后。本实验用一跳查询逐层遍历。

## 4. 查列级血缘

```bash
U=$(python3 -c 'import urllib.parse;print(urllib.parse.quote("urn:li:dataset:(urn:li:dataPlatform:postgres,equipment_platform.public.equipment_fault_summary,PROD)",safe=""))')
./scripts/dh.sh api GET "/openapi/v2/entity/dataset/$U/upstreamlineage" \
  | jq '.value | {
      upstreams: [.upstreams[].dataset],
      columns: [.fineGrainedLineages[] | {
        from: [.upstreams[] | split(",")[-1] | sub("\\)$"; "")],
        to:   [.downstreams[] | split(",")[-1] | sub("\\)$"; "")]
      }]
    }'
```

预期：

```json
{
  "upstreams": ["urn:li:dataset:(urn:li:dataPlatform:postgres,equipment_platform.public.equipment_clean,PROD)"],
  "columns": [
    {"from": ["factory_id"],     "to": ["factory_id"]},
    {"from": ["equipment_id"],   "to": ["equipment_count"]},
    {"from": ["status"],         "to": ["fault_count"]}
  ]
}
```

三条映射分别对应：分组维度直接透传、`COUNT(*)` 从主键派生、`SUM(CASE WHEN status='FAULT')` 条件聚合。

原始输出中的 `from` / `to` 是完整 schemaField URN；`jq` 里 `split(",")[-1] | sub("\\)$"; "")` 只是把字段名截出来便于阅读。

## 破坏性实验：字段 URN 写错也能写入

```bash
U=$(python3 -c 'import urllib.parse;print(urllib.parse.quote("urn:li:dataset:(urn:li:dataPlatform:postgres,equipment_platform.public.equipment,PROD)",safe=""))')
./scripts/dh.sh api POST "/openapi/v2/entity/dataset/$U/upstreamlineage?async=false" "$(cat <<'JSON'
{
  "upstreams": [{
    "dataset": "urn:li:dataset:(urn:li:dataPlatform:postgres,equipment_platform.public.equipment_clean,PROD)",
    "type": "TRANSFORMED",
    "auditStamp": {"time": 0, "actor": "urn:li:corpuser:datahub"}
  }],
  "fineGrainedLineages": [{
    "upstreamType": "FIELD_SET",
    "downstreamType": "FIELD",
    "upstreams": ["urn:li:schemaField:(urn:li:dataset:(urn:li:dataPlatform:postgres,equipment_platform.public.equipment_clean,PROD),not_exist)"],
    "downstreams": ["urn:li:schemaField:(urn:li:dataset:(urn:li:dataPlatform:postgres,equipment_platform.public.equipment,PROD),equipment_id)"],
    "confidenceScore": 1.0
  }]
}
JSON
)"
```

预期 **HTTP 200**，`not_exist` 会被原样保存。DataHub 不校验 schemaField URN 指向的字段是否真实存在，于是血缘图上会出现"幽灵字段"。

清理（重新写入正确方向前先删掉错误边）：

```bash
./scripts/dh.sh api DELETE "/openapi/v2/entity/dataset/$U/upstreamlineage"
./scripts/dh.sh ingest data/02-lineage.json
```

## 自检

1. `upstreams` 与 `fineGrainedLineages` 分别描述什么？
2. 为什么列级映射用 `urn:li:schemaField:(<datasetUrn>,<field>)` 而不是普通字符串？
3. 误写字段 URN 会造成什么下游影响？接入采集器时如何预防？
4. 为什么手工写入后 `searchAcrossLineage` 可能查不到？
