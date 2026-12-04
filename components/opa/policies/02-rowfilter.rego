package equipment.rowfilter

import rego.v1

user := data.users[input.user]

# fail-closed：默认不返回任何行。
default filter := {"match_none": true}

# 管理员可以看全部工厂。
filter := {"all": true} if {
	user.role == "admin"
}

# 其他角色只能看自己所属工厂。
filter := {"factory_id": user.factory_id} if {
	user.role != "admin"
	user.factory_id != "*"
}
