package equipment.authz

import rego.v1

# 未知用户一律拒绝（fail-closed）。
default allow := false

user := data.users[input.user]

# 管理员不受工厂边界限制。
allow if {
	user.role == "admin"
}

# 任意角色都可以读自己所属工厂的设备。
allow if {
	input.action == "read"
	user.factory_id != "*"
	user.factory_id == input.resource.factory_id
}

# 只有维护员可以写自己所属工厂的设备。
allow if {
	input.action == "write"
	user.role == "maintainer"
	user.factory_id == input.resource.factory_id
}

# allow 有 default，即使值为 false 也是“已定义”。
# 这里显式写 allow == false，与 not allow（否定“为真”）等价，但意图更直白。
deny_reason contains msg if {
	allow == false
	msg := sprintf("user=%v action=%v factory=%v 被拒绝", [input.user, input.action, input.resource.factory_id])
}
