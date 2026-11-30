# 实验 04：排序、相关性与深分页

**目标**：理解 `_score`、排序分页的限制，以及 `from+size` 为什么不能无限翻。

前置：实验 03 已导入 `employees` 索引。

## 步骤

### 1. 排序 + 常规分页

```bash
cd components/opensearch
./scripts/os.sh POST /employees/_search '{"size":3,"sort":[{"salary":"desc"},"_id"],"_source":["name","salary"]}' \
  | jq -c '[.hits.hits[] | {id:._id, name:._source.name, salary:._source.salary}]'
```

预期：

```json
[{"id":"8","name":"周杰","salary":32000},{"id":"6","name":"赵磊","salary":30000},{"id":"1","name":"张伟","salary":28000}]
```

加 `_id` 作为第二排序键是为了让并列薪资的顺序稳定（否则翻页可能重复/漏数据）。

### 2. 看相关性打分

```bash
./scripts/os.sh POST /employees/_search '{"query":{"match":{"title":"engineer"}},"_source":["name","title"]}' \
  | jq -c '[.hits.hits[] | {name:._source.name, score:._score}]'
```

预期：每条命中都带 `_score`，默认按分数从高到低。一旦显式 `sort` 了业务字段，`_score` 就不再参与排序（`"track_scores": true` 可以让它继续计算）。

## 破坏性实验：`from + size` 超过 10000

```bash
./scripts/os.sh POST /employees/_search '{"from":10000,"size":10,"query":{"match_all":{}}}' \
  | jq -c '{status, type:.error.type, reason:.error.root_cause[0].reason}'
```

预期（HTTP 400）：

```json
{
  "status": 400,
  "type": "search_phase_execution_exception",
  "reason": "Result window is too large, from + size must be less than or equal to: [10000] but was [10010]. See the scroll api for a more efficient way to request large data sets. ..."
}
```

原因：每个分片都要把 `from + size` 条结果取回协调节点再排序，翻到第 1 万条时内存和网络代价不可控，所以默认硬上限 10000（`index.max_result_window`）。

### 用 `search_after` 做深分页

`search_after` 不用 `from`，而是"从上一页最后一条之后继续"：

```bash
# 第一页
./scripts/os.sh POST /employees/_search '{"size":3,"sort":[{"salary":"desc"},"_id"],"_source":["name","salary"]}' \
  | jq -c '[.hits.hits[] | {id:._id, salary:._source.salary}]'

# 第二页：把第一页最后一条的排序值放进 search_after
./scripts/os.sh POST /employees/_search '{"size":3,"sort":[{"salary":"desc"},"_id"],"_source":["name","salary"],"search_after":[30000,"6"]}' \
  | jq -c '[.hits.hits[] | {id:._id, salary:._source.salary}]'
```

预期第二页：

```json
[{"id":"1","salary":28000},{"id":"3","salary":26000},{"id":"5","salary":25000}]
```

要点：`search_after` 必须配合稳定的 `sort`（最后加唯一键如 `_id`），并且**不能跳页**，只能一页页往前。

## 自检

1. `from + size` 为什么有 10000 的限制？
2. `search_after` 相比 `from+size` 的优势和限制？
3. 为什么排序键里要加 `_id` 之类的唯一字段？
4. 显式 `sort` 之后 `_score` 还会计算吗？
5. 还有哪些深分页/导出方案？（scroll、PIT + search_after）
