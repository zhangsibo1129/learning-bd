# 实验 01：启动、健康检查、UI

**目标**：看清 Marquez 的三个进程（db / api / web）各自干什么，以及端口关系。

## 步骤

### 1. 启动

```bash
cd components/marquez
docker compose up -d
docker compose ps
```

预期：三个容器都是 `running`（db 显示 `healthy`）：

```
NAME          STATUS
marquez-db    Up (healthy)
marquez-api   Up
marquez-web   Up
```

> 如果之后命令"完全没有输出"，先看 `docker compose ps -a`：`marquez-api` 显示 `Exited` 就说明 API 起不来，用 `docker compose logs api` 看原因。

### 2. 健康检查（Admin 端口，容器内 5001）

```bash
curl -s --noproxy '*' http://localhost:15002/healthcheck | jq
```

预期：

```json
{
  "deadlocks": {
    "healthy": true,
    "duration": 0,
    "timestamp": "2026-11-26T15:55:20.353Z"
  },
  "postgresql": {
    "healthy": true,
    "duration": 19,
    "timestamp": "2026-11-26T15:55:20.352Z"
  }
}
```

两个检查都 `healthy` 才说明 API 真正可用：`deadlocks` 是 Dropwizard 的线程检查，`postgresql` 是数据库连通性。

### 3. 业务 API（容器内 5000）

```bash
curl -s --noproxy '*' http://localhost:15001/api/v1/namespaces | jq
```

预期：返回一个对象（不是数组），里面只有内置的 `default` 命名空间：

```json
{
  "namespaces": [
    {
      "name": "default",
      "ownerName": "anonymous",
      "description": "The default global namespace for dataset, job, and run metadata not belonging to a user-specified namespace.",
      "isHidden": false
    }
  ]
}
```

还没有任何血缘事件。

### 4. 确认元数据落在 Postgres

```bash
docker compose exec -T db psql -U marquez -d marquez -c '\dt'
```

预期能看到 `jobs`、`datasets`、`runs`、`job_versions`、`dataset_versions`、`column_lineage`、`flyway_schema_history` 等表（由 API 启动时的 Flyway 迁移自动创建）。

### 5. 打开 UI

```bash
open http://localhost:13010
```

预期：Marquez 首页能打开，菜单里有 Jobs / Datasets / Search。

## 破坏性实验：把数据库停掉

```bash
docker compose stop db
curl -s -o /dev/null -w "%{http_code}\n" --noproxy '*' http://localhost:15001/api/v1/namespaces
```

预期：`500`（实测）。API 进程不会退出，但所有请求都拿不到连接。

恢复：

```bash
docker compose start db
sleep 10
curl -s -o /dev/null -w "%{http_code}\n" --noproxy '*' http://localhost:15001/api/v1/namespaces
```

预期：`200`。数据库恢复后 API 自动重连——**Marquez 没有独立缓存，Postgres 就是它的全部状态**。

## 自检

1. 三个容器各自不可用时会看到什么现象？
2. 为什么健康检查要看 `postgresql`，而不是只看端口通不通？
3. `docker compose down` 和 `docker compose down -v` 对血缘数据有什么区别？
4. 为什么说 Marquez 的"数据库"不是可选项？
