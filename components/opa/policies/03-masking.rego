package equipment.masking

import rego.v1

user := data.users[input.user]

# fail-closed：未知用户默认看到所有敏感列都被掩码。
default masked_columns := ["purchase_cost", "supplier_quote", "profit_margin"]

# 具体掩码列表由 data.masking 按角色配置；没有配置时回落到 default。
masked_columns := data.masking[user.role] if {
	data.masking[user.role]
}
