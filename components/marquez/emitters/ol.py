"""OpenLineage 事件构造与发送（指向本机 Marquez）。"""
import json
import urllib.parse
import urllib.request
import uuid
from datetime import datetime, timezone

# Marquez 的 OpenLineage 接收端点（宿主端口 15001）
DEFAULT_URL = "http://localhost:15001/api/v1/lineage"
PRODUCER = "https://example.org/learning-bd"
RUN_EVENT_SCHEMA = "https://openlineage.io/spec/2-0-2/OpenLineage.json#/$defs/RunEvent"

# 本实验统一用不带冒号的 namespace，避免 nodeId 解析歧义
NS = "demo"


def now() -> str:
    return datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")


def new_run_id() -> str:
    return str(uuid.uuid4())


def post(event: dict, url: str = DEFAULT_URL) -> tuple[int, str]:
    data = json.dumps(event, ensure_ascii=False).encode()
    req = urllib.request.Request(
        url, data=data, headers={"Content-Type": "application/json"}
    )
    # 本机地址绕过系统代理，避免 localhost 请求被代理拦截
    host = urllib.parse.urlparse(url).hostname
    if host in ("localhost", "127.0.0.1"):
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        with opener.open(req, timeout=10) as resp:
            return resp.status, resp.read().decode()
    with urllib.request.urlopen(req, timeout=10) as resp:
        return resp.status, resp.read().decode()


def event(
    event_type: str,
    run_id: str,
    job: str,
    inputs: list | None = None,
    outputs: list | None = None,
    run_facets: dict | None = None,
    job_facets: dict | None = None,
    namespace: str = NS,
) -> dict:
    return {
        "eventType": event_type,
        "eventTime": now(),
        "run": {"runId": run_id, "facets": run_facets or {}},
        "job": {"namespace": namespace, "name": job, "facets": job_facets or {}},
        "inputs": inputs or [],
        "outputs": outputs or [],
        "producer": PRODUCER,
        "schemaURL": RUN_EVENT_SCHEMA,
    }


def dataset(namespace: str, name: str, facets: dict | None = None) -> dict:
    return {"namespace": namespace, "name": name, "facets": facets or {}}


def schema_facet(fields: list[tuple[str, str]]) -> dict:
    return {
        "schema": {
            "_producer": PRODUCER,
            "_schemaURL": "https://openlineage.io/spec/facets/1-0-0/SchemaDatasetFacet.json",
            "fields": [{"name": n, "type": t} for n, t in fields],
        }
    }


def sql_facet(query: str, dialect: str = "postgres") -> dict:
    return {
        "sql": {
            "_producer": PRODUCER,
            "_schemaURL": "https://openlineage.io/spec/facets/1-0-0/SQLJobFacet.json",
            "query": query,
            "dialect": dialect,
        }
    }


def column_lineage_facet(mapping: dict[str, list[str]], source_name: str) -> dict:
    """mapping: 输出字段 -> 依赖的源字段列表。"""
    fields = {}
    for out_field, deps in mapping.items():
        fields[out_field] = {
            "inputFields": [
                {"namespace": NS, "name": source_name, "field": dep} for dep in deps
            ],
            "transformationType": "DIRECT",
            "transformationDescription": f"{out_field} 来自 {source_name}",
        }
    return {
        "columnLineage": {
            "_producer": PRODUCER,
            "_schemaURL": "https://openlineage.io/spec/facets/1-1-0/ColumnLineageDatasetFacet.json",
            "fields": fields,
        }
    }


def error_message_facet(message: str) -> dict:
    return {
        "errorMessage": {
            "_producer": PRODUCER,
            "_schemaURL": "https://openlineage.io/spec/facets/1-0-1/ErrorMessageRunFacet.json",
            "message": message,
            "programmingLanguage": "PYTHON",
        }
    }


def send(event_type: str, run_id: str, job: str, **kwargs) -> None:
    ev = event(event_type, run_id, job, **kwargs)
    status, body = post(ev)
    print(f"{event_type:<8} -> {status} {body}")
