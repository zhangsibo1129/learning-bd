# 实验 03：标签、术语与域

**目标**：把治理元数据挂到资产上，并理解为什么"写 aspect 成功"不等于"治理金标生效"。

依赖实验 01 已完成。

## 1. 创建标签、术语节点、术语与域

```bash
./scripts/dh.sh ingest data/03-governance.json
```

预期 `ingested 4 aspect(s), 0 failed`，分别创建：

| URN | aspect |
| --- | --- |
| `urn:li:tag:Confidential.Cost` | `tagProperties` |
| `urn:li:glossaryNode:Manufacturing` | `glossaryNodeInfo` |
| `urn:li:glossaryTerm:Manufacturing.EquipmentStatus` | `glossaryTermInfo` |
| `urn:li:domain:Manufacturing` | `domainProperties` |

> 重复执行会显示 `0 aspect(s), 4 skipped (already exists)`：OpenAPI 的 POST 是 CREATE 语义，`dh.sh` 把"已存在"当作幂等成功处理，不会清掉已有数据。

## 2. 打标签、关联术语、设置域

DataHub 对这三类操作有专门的 GraphQL mutation，直接写 aspect 可能不生效（见破坏性实验）。

```bash
B=equipment_platform.public

./scripts/dh.sh tag 'urn:li:tag:Confidential.Cost' \
  "urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment,PROD)"

./scripts/dh.sh term 'urn:li:glossaryTerm:Manufacturing.EquipmentStatus' \
  "urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment_fault_summary,PROD)"

./scripts/dh.sh domain 'urn:li:domain:Manufacturing' \
  "urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment_fault_summary,PROD)"
```

预期三次都返回 `{"data":{"addTag":true}}`、`{"data":{"addTerm":true}}`、`{"data":{"setDomain":true}}`。

## 3. 验证

```bash
./scripts/dh.sh gql "query { dataset(urn: \"urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment,PROD)\") { tags { tags { tag { urn name } } } } }"
./scripts/dh.sh gql "query { dataset(urn: \"urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment_fault_summary,PROD)\") { glossaryTerms { terms { term { urn name } } } domain { domain { urn } } } }"
```

预期分别能看到 `Confidential.Cost` 与 `Manufacturing.EquipmentStatus`、`Manufacturing`。

## 破坏性实验：直接写 `globalTags` 会清掉已有标签

```bash
B=equipment_platform.public
U=$(python3 -c "import urllib.parse;print(urllib.parse.quote('urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment,PROD)',safe=''))")

# 先确认当前有标签
./scripts/dh.sh gql "query { dataset(urn: \"urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment,PROD)\") { tags { tags { tag { name } } } } }"

# 再用空数组直接写 aspect
./scripts/dh.sh api POST "/openapi/v2/entity/dataset/$U/globaltags?async=false" '{"tags":[]}'
sleep 4
./scripts/dh.sh gql "query { dataset(urn: \"urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment,PROD)\") { tags { tags { tag { name } } } } }"
```

预期第一次能查到 `Confidential.Cost`，第二次变成 `{"tags":null}`：**接口返回 HTTP 200 `{}`，但标签被清空**。

这说明 `globalTags` 这类 aspect 必须通过语义化 mutation 维护，随手用 REST 覆盖会造成治理数据丢失。

恢复：

```bash
./scripts/dh.sh tag 'urn:li:tag:Confidential.Cost' \
  "urn:li:dataset:(urn:li:dataPlatform:postgres,$B.equipment,PROD)"
```

## 4. 与权限的边界

标签、术语、域都只是**元数据描述**：

- 打 `Confidential.Cost` 不会阻止任何人查询或下载该表；
- 真正的访问控制由 OpenFGA / OPA 执行；
- 标签的价值是把"哪个字段敏感"这个事实固定下来，供策略引擎或审批流程消费。

## 自检

1. Tag、GlossaryTerm、Domain 三者的职责有什么区别？
2. 为什么直接写 `globalTags` 会"成功但无效"？
3. 打标签能阻止数据被查询吗？为什么不能？
4. 如果要把标签同步给 OPA/OpenFGA，应该在哪一层做？
