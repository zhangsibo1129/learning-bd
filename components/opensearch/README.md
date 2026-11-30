# OpenSearch 组件实验包

独立学习用：单节点 OpenSearch 2.13.0，REST API `19200`，可选 Dashboards `15601`。

## 1. 定位卡片

| 问题 | 回答 |
| --- | --- |
| 它是什么 | 分布式搜索与分析引擎：把文档写进倒排索引，按相关性检索、按字段聚合 |
| 解决什么 | 全文检索、日志检索、多维聚合分析、地理位置查询、近实时数据分析 |
| 不解决什么 | 不做事务、不做强一致关系建模、不适合超大规模精确 JOIN、不是主数据存储 |
| 和相邻组件的边界 | 分析型明细/宽表归 StarRocks/ClickHouse；OpenSearch 擅长"搜 + 聚合 + 日志"，通常从 Kafka/对象存储灌入 |

许可证：OpenSearch 是 Apache 2.0（源自 Elasticsearch 7.10.2 的 fork）。Dashboards 默认带安全插件，本实验为简化已关闭。

## 2. 核心抽象

| 概念 | 一句话理解 | 容易误解的点 |
| --- | --- | --- |
| Index | 一类文档的集合（类似"表"） | 索引名不能有大写字母 |
| Document | 一条 JSON（类似"行"） | 写入默认近实时，约 1 秒后才可搜到 |
| Field Mapping | 字段类型定义 | 动态映射会"猜"类型，猜错后很难改 |
| text vs keyword | text 分词可全文搜；keyword 整串精确匹配/聚合 | 用 `term` 查 text 字段常查不到 |
| Analyzer | 分词器（standard / whitespace / 自定义） | 写入和查询都要经过分词，规则不一致就查不到 |
| Shard / Replica | 分片决定并行度；副本决定高可用 | 单节点设副本会一直 yellow |
| `_source` | 原始 JSON | 可以只返回部分字段，减少网络开销 |
| `refresh` | 让写入立即可见 | 生产不要每条都 refresh |

## 3. 快速开始

```bash
cd components/opensearch
docker compose up -d              # 只启动 OpenSearch（镜像已在本地）
docker compose ps

# 健康检查（还没有索引时是 green；建了带副本的索引后会变 yellow，见实验 05）
./scripts/os.sh GET /_cluster/health | jq

# 看索引列表
./scripts/os.sh GET '/_cat/indices?v'
```

- REST API：`http://localhost:19200`
- 安全插件已关闭（`DISABLE_SECURITY_PLUGIN=true`），无需账号密码，仅供本机学习
- 可选 Dashboards：先 `docker pull opensearchproject/opensearch-dashboards:2.13.0`，再 `docker compose --profile dashboards up -d`，访问 `http://localhost:15601`

## 4. 实验清单（按顺序做）

| 实验 | 主题 | 关键收获 |
| --- | --- | --- |
| [01](labs/01-start-and-crud.md) | 启动、索引与文档 CRUD | REST 语义、`_source`、refresh |
| [02](labs/02-mapping-and-analysis.md) | 映射与分词 | text/keyword、`_analyze`、动态映射陷阱 |
| [03](labs/03-query-and-aggregation.md) | 查询与聚合 | match/term、bool、terms/range 聚合 |
| [04](labs/04-pagination-and-relevance.md) | 分页与相关性 | `_score`、窗口上限、`search_after` |
| [05](labs/05-shards-and-health.md) | 分片、副本与健康 | yellow 的成因、allocation explain |

每个实验固定写法：目标 → 命令 → **预期现象** → 破坏性实验 → 自检问题。

## 5. 排障清单

| 现象 | 优先检查 |
| --- | --- |
| 容器反复重启，日志 `max virtual memory areas vm.max_map_count` | Linux 宿主需要 `sysctl -w vm.max_map_count=262144`；Docker Desktop 一般无需改 |
| `curl` 报 502 / 空响应 | 系统代理拦截 localhost：用 `./scripts/os.sh`（已 `--noproxy '*'`）或 `curl --noproxy '*'` |
| 写入成功但搜不到 | 还没 refresh（默认 1s）；实验里用 `?refresh=true` |
| `index_not_found_exception` | 索引名拼错或还没创建 |
| 聚合报 `Fielddata is disabled on text fields` | 对 text 字段聚合前要加 `.keyword` 子字段或改 mapping |
| `Result window is too large` | `from + size > 10000`，改用 `search_after` |
| 集群一直 yellow | 单节点下副本无处分配，属正常；把副本设为 0 会变 green |
| 想清空重来 | `docker compose down -v`（会删掉所有索引） |

## 6. 完成标准

能不看文档回答：

- text 和 keyword 的区别？为什么 `term` 查 text 常常无结果？
- 动态映射把 `"007"` 认成什么类型？会带来什么后果？
- 为什么单节点集群默认 yellow？怎么变 green？
- `from + size` 为什么有上限？深分页怎么做？
- 索引、分片、副本三者关系？
