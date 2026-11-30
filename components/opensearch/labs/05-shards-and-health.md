# 实验 05：分片、副本与集群健康

**目标**：弄清单节点为什么是 yellow、副本到底占什么资源、什么时候会变 red。

前置：已完成实验 01–03（当前有 `demo`、`dynamic_demo`、`employees` 三个索引，默认 1 分片 1 副本）。

## 步骤

### 1. 看集群健康

```bash
cd components/opensearch
./scripts/os.sh GET /_cluster/health | jq '{status, number_of_nodes, unassigned_shards}'
```

预期：`status` 为 `yellow`，`number_of_nodes` 为 1，`unassigned_shards` 为 3（每个索引各有一个副本无处安放）。

### 2. 看分片明细

```bash
curl -sS --noproxy '*' "http://localhost:19200/_cat/shards/employees?v&h=index,shard,prirep,state,node"
```

预期：

```
index     shard prirep state      node
employees 0     p      STARTED    c36b0717946b
employees 0     r      UNASSIGNED
```

`p` = primary（已分配，STARTED），`r` = replica（未分配）。**数据是全的**，只是没有冗余。

### 3. 让 OpenSearch 自己解释

```bash
curl -sS --noproxy '*' -X GET "http://localhost:19200/_cluster/allocation/explain" \
  -H 'Content-Type: application/json' \
  -d '{"index":"employees","shard":0,"primary":false}' \
  | jq -r '.node_allocation_decisions[] | .node_name, (.deciders[] | select(.decision=="NO") | "  - " + .decider + ": " + .explanation)'
```

预期关键行：

```
  - same_shard: a copy of this shard is already allocated to this node [[employees][0], node[...], [P], s[STARTED], a[id=...]]
```

即：主分片已经在这台机器上，副本不允许和主分片放同一个节点。

## 破坏性实验：副本数 0 / 1 / 2

### 设为 0：变 green

```bash
./scripts/os.sh PUT /_all/_settings '{"number_of_replicas":0}' | jq -c .
sleep 3
./scripts/os.sh GET /_cluster/health | jq -c '{status, unassigned_shards}'
```

预期：`{"status":"green","unassigned_shards":0}`。单节点集群想要 green，只能不要副本——但也就失去了故障冗余。

### 设为 1：回到 yellow

```bash
./scripts/os.sh PUT /_all/_settings '{"number_of_replicas":1}' | jq -c .
sleep 2
./scripts/os.sh GET /_cluster/health | jq -c '{status, unassigned_shards}'
```

预期：`{"status":"yellow","unassigned_shards":3}`（3 个索引各 1 个副本）。

### 设为 2：还是 yellow，但更难恢复

```bash
./scripts/os.sh PUT /_all/_settings '{"number_of_replicas":2}' | jq -c .
sleep 2
curl -sS --noproxy '*' "http://localhost:19200/_cat/shards/employees?v&h=index,shard,prirep,state"
```

预期：`employees` 的 2 个副本都是 `UNASSIGNED`，cluster 仍是 `yellow`——**副本缺失不影响读，也不会变 red**。

### 什么情况才会 red？

主分片（p）不可用才会 red。例如：唯一的节点挂掉、磁盘写满导致分片分配失败、`index.blocks.read_only` 等。yellow = 数据可用但缺冗余，red = 有数据不可用。

## 收尾

```bash
# 学习环境恢复成单副本或 0 副本都行；要彻底清空：
# docker compose down -v
```

## 自检

1. yellow 和 red 的本质区别是什么？
2. 副本为什么不能和主分片放在同一节点？
3. 单节点集群设 1 个副本，写入会失败吗？为什么？
4. 生产环境至少需要几个节点才能让 1 副本生效？
5. 分片数建索引后还能改吗？副本数呢？
