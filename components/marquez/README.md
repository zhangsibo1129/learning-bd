# Marquez 组件实验包

独立学习用：Postgres + Marquez API + Marquez Web，宿主机端口 API `15001`、Admin `15002`、UI `13010`。

> Marquez 是 OpenLineage 的**参考服务端**：接收 OpenLineage 事件，落库到 Postgres，提供血缘 API 和可视化 UI。
> 事件格式本身见 [components/openlineage](../openlineage)。

## 1. 定位卡片

| 问题 | 回答 |
| --- | --- |
| 它是什么 | 元数据/血缘服务端：存储 OpenLineage 事件，维护 Job/Dataset/Run，提供血缘查询与 UI |
| 解决什么 | 血缘不再是一次性日志，而是可查询的图："这张表从哪来、到哪去、谁在写、字段怎么映射" |
| 不解决什么 | 不做数据质量、不做调度、不采集血缘（采集靠各引擎的 OpenLineage 集成或客户端库） |
| 和相邻组件的边界 | OpenLineage 定义"说什么"；Marquez 负责"存 + 查 + 看"；OpenFGA 负责"谁能看" |

## 2. 核心抽象

| 概念 | 一句话理解 | 容易误解的点 |
| --- | --- | --- |
| Namespace | Job/Dataset 的命名空间（通常对应数据源或团队） | 不同 Namespace 的同名表是两张不同的表 |
| Job | 作业定义：`namespace + name` | 改 SQL facet 会生成新的 Job Version，不是新 Job |
| Dataset | 数据集：`namespace + name` | 表、文件、Kafka topic 都算 Dataset |
| Run | 一次执行：`runId + state` | 事件类型是 COMPLETE/FAIL，落库状态是 `COMPLETED`/`FAILED`（多个 D） |
| Edge | 血缘边：Job 与 Dataset 的输入/输出关系 | 边由 COMPLETE 事件生成，START 不产生边 |
| Column Lineage | 字段级映射：输出字段 ← 输入字段 | 需要在事件里带 `columnLineage` facet |
| Job Version | 因 facets 变化产生的版本号 | 版本变化会影响按版本查询血缘 |

## 3. 快速开始

```bash
cd components/marquez

# 0. 镜像（Docker Desktop 拉取可能超时，建议手动执行一次）
docker pull marquezproject/marquez:latest
docker pull marquezproject/marquez-web:latest

# 1. 启动 db + api + web
docker compose up -d
docker compose ps

# 2. 验证 API（内置只有一个 default 命名空间）
curl -s http://localhost:15001/api/v1/namespaces | jq -r '.namespaces[].name'

# 3. 打开 UI
open http://localhost:13010
```

- API：`http://localhost:15001/api/v1/...`（容器内 5000）
- Admin/健康检查：`http://localhost:15002/healthcheck`（容器内 5001）
- UI：`http://localhost:13010`（容器内 3000）
- 数据库：Postgres 16，库/用户/密码均为 `marquez`

> 端口说明：macOS 的 AirPlay 接收器占用 5000，本机 3000 常被其他工具占用，所以宿主端口做了偏移。

## 4. 实验清单（按顺序做）

| 实验 | 主题 | 关键收获 |
| --- | --- | --- |
| [01](labs/01-start-and-ui.md) | 启动、健康检查、UI | 三个进程的分工与端口 |
| [02](labs/02-first-event.md) | 第一条血缘事件 | START/COMPLETE、Run 状态、边从哪来 |
| [03](labs/03-lineage-graph.md) | 多跳血缘图 | `lineage` API、depth、节点命名 |
| [04](labs/04-column-lineage.md) | 列级血缘 | `columnLineage` facet 与查询 |
| [05](labs/05-column-lineage-multi.md) | 多对一 / 一对多列级血缘 | `inputFields` 数组与字段基数 |

每个实验固定写法：目标 → 命令 → **预期现象** → 破坏性实验 → 自检问题。

## 5. 排障清单

| 现象 | 优先检查 |
| --- | --- |
| API 连不上 | `docker compose ps`；API 要等 db healthy 后才启动，首次启动还需跑迁移 |
| `relation "jobs" does not exist` | 迁移没执行：`docker compose run --rm api db migrate` |
| api 容器 `Exited (1)`，日志 `Connection to localhost:5432 refused` | 镜像内 `marquez.dev.yml` 用 `POSTGRES_HOST`/`POSTGRES_PORT` 拼 JDBC URL，不是 `POSTGRES_URL`；确认 `POSTGRES_HOST=db` |
| 日志出现 `platform (linux/amd64) does not match ... linux/arm64` | 镜像只有 amd64，Apple Silicon 上走模拟，启动会慢几十秒，功能正常 |
| API 返回 500 | `docker compose logs api` 看 Postgres 连接串（`POSTGRES_URL`） |
| UI 打不开或空白 | `docker compose logs web`；确认 `MARQUEZ_HOST=api`、`MARQUEZ_PORT=5000` |
| 事件被接收但图里没有 | 只有 COMPLETE 事件生成边；检查事件是否 COMPLETE、输出是否同 Namespace |
| `nodeId` 查不到 | 格式是 `dataset:<namespace>:<name>`，namespace 里不要带冒号（本实验统一用 `demo`） |
| 中文乱码 | 事件带 `ensure_ascii=False`，UI 和 curl 都按 UTF-8 处理 |
| 想清空重来 | `docker compose down -v` 后重新 `up -d` |

## 6. 完成标准

能不看文档回答：

- Marquez 与 OpenLineage 各自负责什么？
- 为什么 START 事件不产生血缘边？
- Job 与 Job Version 的区别？
- 列级血缘存在哪里、怎么查？
- 为什么 Namespace 设计错了会导致"同一个表"分成两个节点？
