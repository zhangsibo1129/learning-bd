# 实验 03：分类、标签与术语

**目标**：把治理元数据挂到表和列上，理解 Classification / Tag / Glossary / Term 的区别，以及"打标签"不等于"做权限"。

依赖实验 01 的 `equipment` 表。

> 分类、标签、术语重复创建同样返回 `409 Entity already exists`；已有数据时直接跳到 PATCH 和查询步骤。

## 1. 创建分类与标签

分类是容器，标签是分类下的具体条目。

```bash
./scripts/om.sh api POST /api/v1/classifications \
  '{"name":"Confidential","description":"敏感信息分级"}' | jq '{fullyQualifiedName}'

./scripts/om.sh api POST /api/v1/tags \
  '{"classification":"Confidential","name":"Cost","description":"成本、采购价格等敏感字段"}' \
  | jq '{fullyQualifiedName, classification: .classification.name}'
```

预期标签 FQN 为 `Confidential.Cost`。

## 2. 给列打标签

`purchase_cost` 是设备表的第 6 列（数组下标 5）。打标签使用 JSON Patch：

```bash
TID=$(./scripts/om.sh api GET '/api/v1/tables/name/equipment_platform_pg.equipment.public.equipment' | jq -r .id)

./scripts/om.sh api PATCH "/api/v1/tables/$TID" "$(cat <<'JSON'
[
  {
    "op": "add",
    "path": "/columns/5/tags/-",
    "value": {
      "tagFQN": "Confidential.Cost",
      "source": "Classification",
      "labelType": "Manual",
      "state": "Confirmed"
    }
  }
]
JSON
)" | jq '{version, tags: [.columns[] | select(.name == "purchase_cost") | .tags[]?.tagFQN]}'
```

预期：

```json
{
  "version": 0.2,
  "tags": ["Confidential.Cost"]
}
```

`om.sh` 对 PATCH 自动使用 `Content-Type: application/json-patch+json`，这是 OpenMetadata 的习惯要求。

## 3. 创建术语表与术语

标签用于分类分级，术语表用于统一业务口径，两者是不同体系。

```bash
./scripts/om.sh api POST /api/v1/glossaries \
  '{"name":"Manufacturing","description":"制造业务统一术语"}' | jq '{fullyQualifiedName}'

./scripts/om.sh api POST /api/v1/glossaryTerms \
  '{"glossary":"Manufacturing","name":"EquipmentStatus","description":"设备运行状态：RUNNING/IDLE/FAULT/MAINTENANCE","synonyms":["设备状态"]}' \
  | jq '{fullyQualifiedName, synonyms}'
```

预期术语 FQN：`Manufacturing.EquipmentStatus`。

## 4. 把术语关联到资产

OpenMetadata 1.13 的术语关联走独立接口，不是给表 PATCH `glossaryTerms` 字段（表实体没有这个字段）。

```bash
TERM=$(./scripts/om.sh api GET '/api/v1/glossaryTerms/name/Manufacturing.EquipmentStatus' | jq -r .id)

./scripts/om.sh api PUT "/api/v1/glossaryTerms/$TERM/assets/add" \
  "{\"dryRun\":false,\"assets\":[{\"id\":\"$TID\",\"type\":\"table\"}]}" \
  | jq '{dryRun, status, numberOfRowsPassed}'

./scripts/om.sh api GET "/api/v1/glossaryTerms/$TERM/assets" \
  | jq '{total: .paging.total, assets: [.data[].fullyQualifiedName]}'
```

预期：

```json
{
  "total": 1,
  "assets": ["equipment_platform_pg.equipment.public.equipment"]
}
```

## 破坏性实验：漏掉 dryRun=false

```bash
./scripts/om.sh api PUT "/api/v1/glossaryTerms/$TERM/assets/remove" \
  "{\"assets\":[{\"id\":\"$TID\",\"type\":\"table\"}]}" | jq '{dryRun, status}'
```

`assets/add` 和 `assets/remove` **默认 `dryRun=true`**，只做校验不落库。如果以为调用成功就完成了关联，实际资产上什么都不会变。

本实验显式传 `dryRun:false` 才会真正生效；去掉这个字段再执行 add，然后把 assets 查一次，会发现结果没变。

## 5. 与权限的边界

标签和术语只描述元数据：

- 打 `Confidential.Cost` **不会**阻止任何人查询这张表；
- 真正的访问控制仍由 OpenFGA（对象级）与 OPA/Ranger（行/列）执行；
- 标签的正确用法是给策略引擎提供输入，例如"带 PII 标签的列在生产环境脱敏"。

## 自检

1. Classification 和 Tag 是什么关系？
2. 标签、术语分别解决什么问题？为什么不能互相替代？
3. 为什么给列打标签不能阻止数据访问？
4. `assets/add` 默认 dryRun 会造成什么误判？
