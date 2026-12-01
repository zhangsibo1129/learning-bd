# StarRocks 组件实验包

独立学习用：`starrocks/allin1-ubuntu:3.3.3` 单节点 FE + BE，MySQL 协议端口 `19030`，FE HTTP 端口 `18030`。

## 1. 定位卡片

| 问题 | 回答 |
| --- | --- |
| 它是什么 | 兼容 MySQL 协议的分布式 OLAP 数据库，擅长列式存储、JOIN 与聚合 |
| 解决什么 | 大规模结构化分析、多维统计、报表查询、外部表联邦查询 |
| 不解决什么 | 不替代业务 OLTP 库，不作为对象状态的唯一权威存储，不做全文检索 |
| 和相邻组件的边界 | Iceberg 管湖仓表格式，StarRocks 查询 Iceberg/自有分析表；OpenSearch 负责全文检索 |

许可证：Apache-2.0，可商业使用。固定版本同时提供 `linux/amd64` 和 `linux/arm64` 镜像。

## 2. 核心抽象

| 概念 | 一句话理解 | 容易误解的点 |
| --- | --- | --- |
| FE | 负责 SQL 解析、优化、调度和元数据 | 不是实际存数据的地方 |
| BE | 负责存储数据并执行查询片段 | BE 必须先注册且 `Alive=true` |
| Database / Table | 与传统关系数据库类似 | 建表必须考虑 key model 和分桶 |
| DUPLICATE KEY | 保留明细，按 key 排序，不聚合相同 key | 相同 key 的多行不会自动合并 |
| AGGREGATE KEY | 相同 key 的 value 列按规则聚合 | 不适合任意明细更新 |
| UNIQUE / PRIMARY KEY | 支持 key 上的更新语义 | 仍不同于 PostgreSQL 的 OLTP 事务模型 |
| DISTRIBUTED BY | 数据按哪个 key 哈希分桶 | 分桶键会影响 JOIN 和查询并行度 |
| replication_num | 每份数据的副本数 | 单 BE 必须设为 1，否则无法满足副本数 |
| 分区 | 按范围/列表裁剪扫描数据 | 查询条件必须能推导出分区范围 |
| 物化视图 | 预先计算并保存查询结果 | 有刷新延迟，不是实时事务视图 |

## 3. 快速开始

```bash
cd components/starrocks
docker compose up -d --wait
./scripts/sr.sh health
./scripts/sr.sh load
```

样本来自仓库根目录 `data/generated/`，不会在组件目录复制一份。

| 地址 | 用途 |
| --- | --- |
| `127.0.0.1:19030` | MySQL 协议，执行 SQL |
| `127.0.0.1:18030` | FE HTTP |
| `127.0.0.1:18040` | BE HTTP，本实验用于 Stream Load |

| 文件 | 行数 | 映射后的表 |
| --- | ---: | --- |
| `factory.csv` | 5 | `lab.factory` |
| `equipment.csv` | 1000 | `lab.equipment` |
| `work_order.csv` | 10000 | `lab.work_order` |

常用命令：

```bash
./scripts/sr.sh sql "SELECT COUNT(*) FROM lab.equipment"
echo "SELECT * FROM lab.factory" | ./scripts/sr.sh sql
./scripts/sr.sh refresh-mv  # 刷新并等待实验 04 的物化视图
./scripts/sr.sh reset     # 删除 lab 库并重新加载
./scripts/sr.sh clean     # 删除容器和数据卷
```

## 4. 实验清单（按顺序做）

| 实验 | 主题 | 关键收获 |
| --- | --- | --- |
| [01](labs/01-start-and-model.md) | 启动、建表与加载 | FE/BE、DUPLICATE KEY、分桶、Stream Load |
| [02](labs/02-join-and-metrics.md) | JOIN 与设备指标 | 多表关联、COUNT DISTINCT、JOIN 放大 |
| [03](labs/03-temperature-24h.md) | 24 小时温度窗口 | 时间范围、AVG、窗口口径 |
| [04](labs/04-partition-and-mv.md) | 分区与物化视图 | 分区裁剪、预聚合、刷新 |

每个实验固定写法：目标 → 命令 → **预期现象** → 破坏性实验 → 自检问题。

## 5. 与 Iceberg 的关系

本实验包先验证 StarRocks 自身的 OLAP 能力，**暂不包含 Iceberg 外部 Catalog 实验**。

原因：当前 `components/iceberg` 只有 SQL 客户端，没有可被 StarRocks 连接的 REST Catalog 服务。后续需要先部署 Iceberg REST Catalog（并配置 RustFS/S3 warehouse），再在 StarRocks 中创建 `iceberg` Catalog，才能验证：

```sql
CREATE EXTERNAL CATALOG iceberg
PROPERTIES (
  "type" = "iceberg",
  "iceberg.catalog.type" = "rest",
  "iceberg.catalog.uri" = "<rest-catalog-url>"
);
```

因此 Phase 4 的“外部 Catalog 挂载 Iceberg”仍属于后续集成项，不能因为本实验包跑通就视为已验收。

## 6. 排障清单

| 现象 | 优先检查 |
| --- | --- |
| `docker compose up` 拉镜像失败 | 本机网络可使用代理：`HTTPS_PROXY=http://127.0.0.1:7890 docker compose up -d` |
| 容器启动后 health 仍失败 | `docker compose logs --tail=100 starrocks`；确认 FE/BE 均启动，Docker Desktop 内存建议至少 4GB |
| `Can't connect to MySQL server` | 等 `./scripts/sr.sh health` 成功；确认连接 `127.0.0.1:19030`，不是默认 3306 |
| `replication_num` 导致建表失败 | 单 BE 环境必须设置 `"replication_num" = "1"` |
| Stream Load 401 | 使用 Basic `root:`，空密码；不要省略 Authorization |
| Stream Load 行数不对 | 检查 `skip_header=1`、列顺序、CSV 编码和 `max_filter_ratio=0`；脚本会先去除 CRLF 中的 `\r` |
| 中文乱码或状态匹配失败 | 使用 `./scripts/sr.sh sql`（已指定 utf8mb4）；用 `HEX(status)` 检查是否混入不可见字符 |
| 查询慢或扫描全部数据 | 用 `EXPLAIN` 查看是否发生分区裁剪，检查过滤条件类型 |
| 想彻底重来 | `./scripts/sr.sh clean` 会删除 FE/BE 数据卷 |

## 7. 完成标准

能不看文档回答：

- FE 和 BE 分别负责什么？
- DUPLICATE KEY 为什么不会自动去重？
- 为什么单 BE 必须 `replication_num=1`？
- JOIN 后为什么设备数会从 1000 变成 10000？
- 分区裁剪和物化视图分别优化了什么？
- 为什么 StarRocks 不应成为对象状态的唯一权威存储？
