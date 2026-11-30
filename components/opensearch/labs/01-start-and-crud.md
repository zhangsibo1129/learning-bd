# 实验 01：启动、索引与文档 CRUD

**目标**：用 REST 走一遍"建索引 → 写文档 → 读 → 改 → 删"，并理解"写入后为什么不立即可搜"。

## 步骤

### 1. 启动并确认版本

```bash
cd components/opensearch
docker compose up -d
sleep 5
./scripts/os.sh GET / | jq '{distribution:.version.distribution, version:.version.number}'
```

预期：

```json
{ "distribution": "opensearch", "version": "2.13.0" }
```

### 2. 健康检查与索引列表

```bash
./scripts/os.sh GET /_cluster/health | jq '{status, number_of_nodes}'
curl -sS --noproxy '*' "http://localhost:19200/_cat/indices?v"
```

预期：`status` 为 `green`，`number_of_nodes` 为 1；此刻还没有用户索引，`_cat/indices` 只有表头或系统索引。

### 3. 建索引

```bash
./scripts/os.sh PUT /demo '{"settings":{"number_of_shards":1,"number_of_replicas":1}}' | jq
```

预期：

```json
{ "acknowledged": true, "shards_acknowledged": true, "index": "demo" }
```

再看健康：

```bash
./scripts/os.sh GET /_cluster/health | jq '{status, unassigned_shards}'
```

预期：`status` 变成 `yellow`，`unassigned_shards` 为 1——单节点没有第二台机器放副本（实验 05 展开）。

### 4. 写一条文档

```bash
./scripts/os.sh PUT '/demo/_doc/1?refresh=true' '{"title":"hello opensearch","views":1}' | jq '{result, _version, _shards}'
```

预期：

```json
{
  "result": "created",
  "_version": 1,
  "_shards": { "total": 2, "successful": 1, "failed": 0 }
}
```

`total=2` 是主分片 + 副本，`successful=1` 说明副本还没分配成功，但**写入不算失败**（`failed=0`）。

### 5. 读、改、删

```bash
./scripts/os.sh GET /demo/_doc/1 | jq '{_id, found, _source}'
./scripts/os.sh POST /demo/_update/1 '{"doc":{"views":3}}' | jq '{result, _version}'
./scripts/os.sh DELETE '/demo/_doc/1?refresh=true' | jq '{result, _version}'
```

预期：读取 `found=true`；更新 `result=updated` 且 `_version` 变为 2；删除 `result=deleted`、`_version` 变为 3。

## 破坏性实验：关掉自动刷新，看"写入后搜不到"

```bash
# 1) 暂停自动 refresh
./scripts/os.sh PUT /demo/_settings '{"index":{"refresh_interval":"-1"}}'
```

输出：`{"acknowledged":true}`

```bash
# 2) 写入但不加 refresh=true
./scripts/os.sh PUT /demo/_doc/2 '{"title":"not visible yet","views":0}'
# 3) 立刻搜
./scripts/os.sh POST /demo/_search '{"query":{"match":{"title":"visible"}}}' | jq '.hits.total.value'
```

预期：搜索结果为 `0`——文档写进去了，但还在内存 buffer 里，没变成可搜索的 segment。

```bash
# 4) 手动 refresh 后再搜
./scripts/os.sh POST /demo/_refresh
./scripts/os.sh POST /demo/_search '{"query":{"match":{"title":"visible"}}}' | jq '.hits.total.value'
# 5) 恢复自动刷新
./scripts/os.sh PUT /demo/_settings '{"index":{"refresh_interval":"1s"}}'
```

预期：变成 `1`。

生产影响：逐条 `refresh=true` 会不断生成小 segment，写入吞吐骤降；批量导入时应关闭 refresh，导完再手动 refresh（或等自动刷新）。

## 自检

1. `PUT /demo/_doc/1` 和 `POST /demo/_doc` 有什么区别？
2. `_shards.successful` 小于 `total` 为什么不报错？
3. 为什么刚写完的文档可能搜不到？`refresh` 是什么？
4. 删除文档后 `_version` 为什么继续增长？
