# 实验 01：启动与数据集建模

**目标**：理解 Entity / URN / Aspect 三个概念，并用 OpenAPI 写入第一张设备表的元数据。

## 1. 启动并等待就绪

```bash
docker compose up -d
./scripts/dh.sh health
```

预期返回一段 JSON，包含：

```json
"versions": { "acryldata/datahub": { "version": "v1.9.1" } }
```

启动顺序是 MySQL / Kafka / OpenSearch → `system-update`（建库、建索引、建 Topic，执行完即退出）→ GMS → Frontend。首次启动通常 3～5 分钟。

```bash
docker compose ps
```

应看到 `datahub-system-update` 状态为 `Exited (0)`，其余为 `healthy`。

## 2. 理解 URN

本实验统一使用：

```text
urn:li:dataset:(urn:li:dataPlatform:postgres,equipment_platform.public.<表名>,PROD)
```

三段分别是：实体类型、平台 URN + 表标识、环境（PROD）。

平台实体不需要手工创建：`postgres` 是 DataHub 内置平台，开箱即用。可以先确认：

```bash
./scripts/dh.sh api GET '/openapi/v2/entity/dataplatform/urn%3Ali%3AdataPlatform%3Apostgres/dataplatforminfo'
```

预期：

```json
{"value":{"name":"postgres","datasetNameDelimiter":".","type":"RELATIONAL_DB","displayName":"PostgreSQL"}}
```

## 3. 写入设备表

```bash
./scripts/dh.sh ingest data/01-dataset-equipment.json
```

预期：

```text
ingested 2 aspect(s), 0 failed
```

`data/01-dataset-equipment.json` 里是两个 aspect：`datasetProperties` 与 `schemaMetadata`。注意 `datasetProperties` 带 `__type` 字段，这是 Pegasus 多态序列化的要求。

> 重复执行时已存在的 aspect 会显示 `skipped (already exists)`，属正常，不会报错。

## 4. 用 GraphQL 读回

```bash
B=equipment_platform.public
./scripts/dh.sh gql "query { dataset(urn: \"urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment,PROD)\") { name properties { name description } schemaMetadata { fields { fieldPath nativeDataType } } } }" \
  | jq '.data.dataset | {name, description: .properties.description, columns: [.schemaMetadata.fields[] | "\(.fieldPath):\(.nativeDataType)"]}'
```

预期 6 个字段：`equipment_id`、`name`、`model`、`factory_id`、`status`、`purchase_cost`。

## 破坏性实验：改掉 aspect 的 `__type`

```bash
sed 's/"__type": "DatasetProperties"/"__type": "WrongType"/' data/01-dataset-equipment.json > /tmp/bad-dataset.json
./scripts/dh.sh ingest /tmp/bad-dataset.json
```

预期 `datasetProperties` 写入失败：

```text
FAIL dataset/datasetProperties: HTTP Error 400: Bad Request {"error":"Malformed request body"}
ingested 1 aspect(s), 1 failed
```

`schemaMetadata` 仍然成功，因为它的请求是裸 aspect、不依赖这个字段。这解释了为什么 Aspect 是**独立写入**的：一个失败不影响其他。

## 自检

1. URN 的三段分别是什么？为什么平台也要用 URN？
2. Aspect 与实体是什么关系？为什么一次写入只提交一个 aspect？
3. 为什么写入后立刻用 GraphQL 查就能查到，而搜索接口可能要等几秒？
4. `__type` 去掉后为什么只有 `datasetProperties` 失败？
