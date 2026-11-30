# 实验 03：查询与聚合

**目标**：用真实数据搞清 `match` 与 `term` 的差别、bool 组合，以及按 keyword 字段做聚合。

## 步骤

### 1. 建索引并批量导入

```bash
cd components/opensearch
./scripts/os.sh PUT /employees '{"settings":{"number_of_shards":1,"number_of_replicas":1},"mappings":{"properties":{"name":{"type":"text","fields":{"keyword":{"type":"keyword"}}},"dept":{"type":"keyword"},"title":{"type":"text"},"salary":{"type":"integer"},"hired":{"type":"date"},"city":{"type":"keyword"},"skills":{"type":"keyword"}}}}' | jq -c .

curl -sS --noproxy '*' -X POST "http://localhost:19200/employees/_bulk?refresh=true" \
  -H 'Content-Type: application/x-ndjson' \
  --data-binary @data/employees.ndjson | jq -c '{errors, items:(.items|length)}'
```

预期：

```json
{"acknowledged":true,"index":"employees"}
{"errors":false,"items":10}
```

### 2. `term` 查 keyword：精确匹配

```bash
./scripts/os.sh POST /employees/_search '{"query":{"term":{"dept":"engineering"}},"_source":["name","dept"]}' \
  | jq -c '{total:.hits.total.value, names:[.hits.hits[]._source.name]}'
```

预期：

```json
{"total":4,"names":["张伟","李娜","赵磊","吴敏"]}
```

### 3. `term` 查 text：查不到

```bash
./scripts/os.sh POST /employees/_search '{"query":{"term":{"title":"backend engineer"}}}' | jq -c '{total:.hits.total.value}'
```

预期：`{"total":0}`

原因：`title` 被 `standard` 分词成 `backend`、`engineer` 两个 token，而 `term` 不会对查询词分词，它拿整串 `"backend engineer"` 去倒排索引里找，自然没有。

### 4. `match` 查 text：会分词

```bash
./scripts/os.sh POST /employees/_search '{"query":{"match":{"title":"backend engineer"}},"_source":["name","title"]}' \
  | jq -c '{total:.hits.total.value, names:[.hits.hits[]._source.name]}'
```

预期：

```json
{"total":6,"names":["张伟","吴敏","李娜","王强","郑爽","赵磊"]}
```

注意：`match` 默认是 **OR**，`engineer` 命中了所有工程师岗位。要"两个词都包含"：

```bash
./scripts/os.sh POST /employees/_search '{"query":{"match":{"title":{"query":"backend engineer","operator":"and"}}}}' \
  | jq -c '{total:.hits.total.value, names:[.hits.hits[]._source.name]}'
```

预期：`{"total":2,"names":["张伟","吴敏"]}`

### 5. 聚合：按部门统计平均薪资

```bash
./scripts/os.sh POST /employees/_search '{"size":0,"aggs":{"by_dept":{"terms":{"field":"dept"},"aggs":{"avg_salary":{"avg":{"field":"salary"}}}}}}' \
  | jq -c '.aggregations.by_dept.buckets[] | {key, doc_count, avg:.avg_salary.value}'
```

预期：

```
{"key":"engineering","doc_count":4,"avg":26000.0}
{"key":"data","doc_count":3,"avg":25333.333333333332}
{"key":"design","doc_count":1,"avg":17000.0}
{"key":"operations","doc_count":1,"avg":15000.0}
{"key":"product","doc_count":1,"avg":25000.0}
```

### 6. 范围聚合：薪资分档

```bash
./scripts/os.sh POST /employees/_search '{"size":0,"aggs":{"bands":{"range":{"field":"salary","ranges":[{"to":20000},{"from":20000,"to":28000},{"from":28000}]}}}}' \
  | jq -c '.aggregations.bands.buckets[] | {key, doc_count}'
```

预期：

```
{"key":"*-20000.0","doc_count":3}
{"key":"20000.0-28000.0","doc_count":4}
{"key":"28000.0-*","doc_count":3}
```

## 破坏性实验：对 text 字段做聚合

```bash
./scripts/os.sh POST /employees/_search '{"size":0,"aggs":{"t":{"terms":{"field":"title"}}}}' \
  | jq -r '.error.root_cause[0].reason'
```

预期（HTTP 400）：

```
Text fields are not optimised for operations that require per-document field data like aggregations and sorting, so these operations are disabled by default. Please use a keyword field instead. ...
```

改成 `title.keyword`（本实验 mapping 里没建这个子字段，所以更典型的写法是对 `dept` 这类 keyword 聚合）。要点：**聚合/排序要落在 `keyword`、数值或日期字段上**，`text` 字段的倒排索引不保存正排信息。

## 自检

1. `term` 和 `match` 的核心区别是什么？
2. `match` 的默认布尔语义是什么？怎么改成 AND？
3. 为什么对 `dept` 用 `term` 能命中，对 `title` 不行？
4. 聚合为什么不能直接用在 `text` 字段？两种解决办法？
5. `"size":0` 在聚合里起什么作用？
