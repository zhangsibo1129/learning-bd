# 实验 04：搜索与影响分析

**目标**：用目录搜索定位资产，用血缘反查影响范围，并验证搜索索引是派生数据。

依赖实验 01～03 已完成。

## 1. 搜索数据集

```bash
./scripts/dh.sh search equipment
```

预期 `total = 3`：`equipment`、`equipment_clean`、`equipment_fault_summary`。

## 2. 中文搜索为什么没有结果

```bash
./scripts/dh.sh search 故障
./scripts/dh.sh search 设备
```

预期都是 `total = 0`，尽管 `equipment_fault_summary` 的描述里就有"故障"。

原因：DataHub 默认的搜索索引使用面向英文的分词，中文不会被切成有意义的词项。要支持中文需要自定义 analyzer（IK 等）并重建索引。本实验的检索一律用英文表名。

## 3. 影响分析：从上游一路往下

变更 `equipment.status` 会影响谁？逐层查：

```bash
B=equipment_platform.public

# 第一跳
./scripts/dh.sh lineage "urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment,PROD)" DOWNSTREAM

# 第二跳
./scripts/dh.sh lineage "urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment_clean,PROD)" DOWNSTREAM
```

预期第一跳是 `equipment_clean`，第二跳是 `equipment_fault_summary`。

再确认列级影响：

```bash
U=$(python3 -c 'import urllib.parse;print(urllib.parse.quote("urn:li:dataset:(urn:li:dataPlatform:postgres,equipment_platform.public.equipment_fault_summary,PROD)",safe=""))')
./scripts/dh.sh api GET "/openapi/v2/entity/dataset/$U/upstreamlineage" \
  | jq '.value.fineGrainedLineages[] | select(.downstreams[0] | contains("fault_count")) | {from: .upstreams, to: .downstreams}'
```

预期来源是 `equipment_clean.status`，即"改设备状态口径会影响故障数"。

## 破坏性实验：删除中间表

```bash
B=equipment_platform.public
U=$(python3 -c "import urllib.parse;print(urllib.parse.quote('urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment_clean,PROD)',safe=''))")

./scripts/dh.sh api DELETE "/openapi/v2/entity/dataset/$U"
sleep 8
./scripts/dh.sh search equipment
./scripts/dh.sh lineage "urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment,PROD)" DOWNSTREAM
```

预期：

- 搜索 `total` 从 3 降到 2；
- `equipment` 的下游查询返回空，血缘链断裂。

恢复：

```bash
./scripts/dh.sh ingest data/02-datasets-downstream.json
./scripts/dh.sh ingest data/02-lineage.json
```

注意：删除是硬删除，重建后必须重新写入血缘 aspect。

这说明搜索索引只是元数据的**投影**：删实体时索引跟着删，但索引本身不是真相；`GMS + MySQL` 才是。

## 自检

1. 搜索索引与元数据服务之间是什么关系？为什么不能拿 ES 当唯一存储？
2. 中文搜索为空的根因是什么？有哪两种解决方向？
3. 为什么 `dataset.lineage` 只返回一跳？两跳怎么做？
4. 删除中间表后，哪些关系会消失，哪些还在？
