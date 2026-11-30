# 实验 02：映射与分词

**目标**：搞清 `text` / `keyword` 的区别、分词器实际做了什么，以及动态映射"猜类型"的坑。

## 步骤

### 1. 看分词结果

```bash
./scripts/os.sh POST /_analyze '{"analyzer":"standard","text":"Hello OpenSearch 2.13"}' | jq -c '[.tokens[].token]'
```

预期：

```json
["hello","opensearch","2.13"]
```

再看中文：

```bash
./scripts/os.sh POST /_analyze '{"analyzer":"standard","text":"数据引擎"}' | jq -c '[.tokens[].token]'
```

预期：

```json
["数","据","引","擎"]
```

标准分词器把中文切成单字——所以中文全文检索通常要装 IK 分词插件，否则"数据引擎"只能按单字匹配，相关性很差。

### 2. 观察动态映射

```bash
./scripts/os.sh PUT '/dynamic_demo/_doc/1?refresh=true' '{"hired":"2024-01-01","salary":100,"code":"007"}' | jq -c '{result}'
./scripts/os.sh GET /dynamic_demo/_mapping | jq '.dynamic_demo.mappings.properties'
```

预期：

```json
{
  "code": { "type": "text", "fields": { "keyword": { "type": "keyword", "ignore_above": 256 } } },
  "hired": { "type": "date" },
  "salary": { "type": "long" }
}
```

要点：

- 字符串默认变成 `text` + `.keyword` 子字段（`text` 用于全文检索，`keyword` 用于精确匹配/聚合）
- 看起来像日期的字符串被自动识别成 `date`（`date_detection` 默认开启）
- 整数变成 `long`

## 破坏性实验：往动态映射的 `date` 字段里写非日期

```bash
./scripts/os.sh PUT '/dynamic_demo/_doc/2?refresh=true' '{"hired":"假期","salary":100,"code":"008"}' | jq -c '{status, type:.error.type, reason:.error.reason}'
```

预期（HTTP 400）：

```json
{
  "status": 400,
  "type": "mapper_parsing_exception",
  "reason": "failed to parse field [hired] of type [date] in document with id '2'. Preview of field's value: '假期'"
}
```

同理，`salary` 已经是 `long`，写 `"abc"` 会报：

```json
{
  "type": "mapper_parsing_exception",
  "reason": "failed to parse field [salary] of type [long] in document with id '4'. Preview of field's value: 'abc'"
}
```

更隐蔽的是写 `99.5`：不会报错，`_source` 里仍是 `99.5`，但被索引（用于排序/聚合）的值会被 `coerce` 静默截断成 `99`。

生产影响：动态映射"先写谁谁定类型"。第一条脏数据进来后，类型就定了，后面只能 reindex。**生产必须显式建 mapping**，例如本实验的 employees：

```json
{
  "mappings": {
    "properties": {
      "name":   { "type": "text", "fields": { "keyword": { "type": "keyword" } } },
      "dept":   { "type": "keyword" },
      "title":  { "type": "text" },
      "salary": { "type": "integer" },
      "hired":  { "type": "date" },
      "city":   { "type": "keyword" },
      "skills": { "type": "keyword" }
    }
  }
}
```

## 自检

1. `text` 和 `keyword` 各自适合什么查询？
2. 为什么中文用 `standard` 分词器效果差？怎么解决？
3. 动态映射把 `"2024-01-01"` 和 `"007"` 分别映射成什么？
4. 字段类型定错后为什么不能直接改？正确做法是什么？
5. `ignore_above: 256` 意味着什么？
