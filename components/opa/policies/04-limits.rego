package equipment.limits

import rego.v1

# 未加载 data.limits 时上限为 0，仍然拒绝，避免“配置丢失即放行”。
default max_batch := 0

default allow := false

max_batch := data.limits.max_batch if {
	data.limits.max_batch
}

allow if {
	input.count <= max_batch
}

deny_reason := sprintf("批量条数 %d 超过上限 %d", [input.count, max_batch]) if {
	allow == false
}
