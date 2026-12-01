# 辰光Agent平台 — PRD V2：RBAC 权限控制

> 版本：V2.0 ｜ 日期：2026-12-01 ｜ 状态：待评审
> 上游文档：`docs/PROJECT_SPEC.md`（项目说明书 / V1 需求基线）
> 本文档为**需求对齐文档**，不包含任何实现代码；后端实现参考本文档第七、八、九章。

---

## 一、背景与目标

### 1.1 背景

V1 阶段已完成 RBAC 的**数据层与 CRUD 接口**：

- 表结构：`users / roles / permissions / user_roles / role_permissions`
- 接口：用户/角色/权限的 CRUD、给用户分配角色（`PUT /users/{id}/roles`）、给角色分配权限（`PUT /roles/{id}/permissions`）

但 RBAC 的**执行层完全缺失**：

| 缺口 | 现状证据 |
|------|---------|
| 接口不鉴权 | `get_current_user` 只校验 token 有效 + 账号激活，不检查权限；全部业务接口对任何登录用户开放 |
| 新建用户无权限边界 | 创建用户后无论是否分配角色，均可调用所有接口（用户创建时无默认角色） |
| 前端无收口 | 侧边栏菜单/路由/按钮对所有登录用户一致，`GET /users/me` 不返回角色与权限 |
| 无安全防护规则 | 内置角色/权限可被删除，最后一位超管可被删除，用户可删除自己 |

### 1.2 目标（V2 范围）

1. **操作级权限控制**：以 `模块:操作` 权限点为粒度，对后端全部接口执行权限校验（403 拒绝）。
2. **前端按权限收口**：菜单可见性、路由访问、按钮操作均由当前用户权限点驱动。
3. **超管旁路**：`is_superuser=true` 的用户跳过所有权限检查。
4. **安全基线**：内置角色不可删、权限被角色引用不可删、末位超管保护、禁止删除自己。
5. **种子数据**：内置权限点、内置角色（含权限绑定）、admin 超管账号，保证部署即开箱可用。

### 1.3 非目标（Anti-Goals）

| 项 | 说明 |
|----|------|
| 数据行级权限 | "用户只能看自己创建的 Agent"等行级控制，留 V3 |
| 动态权限点扩展 | 权限点→接口的映射在代码中静态定义；新建的无映射权限点不生效，仅作为预留 |
| 修改/重置密码接口 | 用户改密、管理员重置密码不在本期（前端 Profile 页现状不变） |
| 审计日志接入 | 审计模块仅前端 Mock，权限点预留，后端不实现 |
| 强制首次改密 | admin 初始密码仅提示建议修改，不强制 |
| 权限缓存/TTL | 权限随登录态一次拉取，角色权限变更后需重新登录生效（见 9.3） |

---

## 二、权限模型

### 2.1 判定链

```
请求 → JWT 有效? → 用户存在且 is_active?
      → user.is_superuser == true ? ──是──→ 放行（超管旁路）
      → 权限点集合 P = ⋃(role.permissions.code for role in user.roles)
      → 接口要求的权限点 c ∈ P ? ──否──→ 403「没有权限执行该操作」
```

- 权限点集合经 `User.roles`（selectin）→ `Role.permissions`（selectin）加载，一次 `db.get(User)` 即可得到，无额外查询。
- 用户无角色时 P 为空集：仅可访问匿名接口（登录、验证码、健康检查、`GET /users/me`、个人信息页）。

### 2.2 权限点命名

沿用现有约定：`<模块>:<操作>`，全小写。模块清单：`user / role / perm / agent / model / prompt / knowledge / tool / conversation / analytics / apikey / audit / alert / settings`。

---

## 三、权限点全量定义（权限矩阵）

> 共 **52 个权限点**（强控 40 + 前端预留 12）。分两类：**后端强控**（有后端接口，本期实现鉴权）与**前端预留**（模块接口未实现，本期仅前端菜单/路由/按钮控制，权限点随种子数据入库，供未来后端接入）。

| 模块 | 权限点 | 说明 | 强控 |
|------|--------|------|:---:|
| 用户管理 | `user:view` | 查看用户列表/详情 | ✅ |
| | `user:create` | 创建用户 | ✅ |
| | `user:edit` | 编辑用户（含启用/禁用） | ✅ |
| | `user:delete` | 删除用户 | ✅ |
| | `user:assign_role` | 给用户分配角色 | ✅ |
| 角色管理 | `role:view` | 查看角色列表/详情 | ✅ |
| | `role:create` | 创建角色 | ✅ |
| | `role:edit` | 编辑角色 | ✅ |
| | `role:delete` | 删除角色 | ✅ |
| | `role:assign_perm` | 给角色分配权限 | ✅ |
| 权限管理 | `perm:view` | 查看权限列表/详情 | ✅ |
| | `perm:create` | 创建权限 | ✅ |
| | `perm:edit` | 编辑权限 | ✅ |
| | `perm:delete` | 删除权限 | ✅ |
| Agent管理 | `agent:view` | 列表/详情/版本查看/监控 | ✅ |
| | `agent:create` | 创建 Agent | ✅ |
| | `agent:edit` | 编辑/启停/回滚版本 | ✅ |
| | `agent:delete` | 删除 Agent | ✅ |
| | `agent:publish` | 发布 Agent | ✅ |
| | `agent:test` | 测试 Agent | ✅ |
| 模型管理 | `model:view` | 列表/详情/供应商列表 | ✅ |
| | `model:create` | 创建模型/供应商 | ✅ |
| | `model:edit` | 编辑/删除标记/连接测试 | ✅ |
| | `model:delete` | 删除模型/供应商 | ✅ |
| Prompt管理 | `prompt:view` | 列表/详情/版本查看 | ✅ |
| | `prompt:create` | 创建 Prompt | ✅ |
| | `prompt:edit` | 编辑/回滚版本 | ✅ |
| | `prompt:delete` | 删除 Prompt | ✅ |
| | `prompt:publish` | 发布 Prompt | ✅ |
| 知识库 | `knowledge:view` | 知识库/文档/分段列表与详情 | ✅ |
| | `knowledge:create` | 创建知识库 | ✅ |
| | `knowledge:edit` | 编辑/更新配置/重试文档 | ✅ |
| | `knowledge:delete` | 删除知识库 | ✅ |
| | `knowledge:upload` | 上传文档 | ✅ |
| | `knowledge:test` | 检索测试 | ✅ |
| 工具管理 | `tool:view` | 列表/详情/调用日志 | ✅ |
| | `tool:create` | 注册工具 | ✅ |
| | `tool:edit` | 编辑/启用禁用 | ✅ |
| | `tool:delete` | 删除工具 | ✅ |
| | `tool:test` | 测试调用 | ✅ |
| 对话日志 | `conversation:view` | 对话列表/详情/链路追踪 | ⬜ 前端预留 |
| | `conversation:annotate` | 对话标注 | ⬜ |
| | `conversation:export` | 导出对话 | ⬜ |
| 数据统计 | `analytics:view` | 用量/费用/评估看板 | ⬜ 前端预留 |
| | `analytics:export` | 导出报表 | ⬜ |
| API Key | `apikey:view` | 查看 API Key | ⬜ |
| | `apikey:manage` | 创建/编辑/吊销 API Key | ⬜ |
| 审计日志 | `audit:view` | 查看审计日志 | ⬜ |
| 告警规则 | `alert:view` | 查看告警规则 | ⬜ |
| | `alert:manage` | 管理告警规则 | ⬜ |
| 系统配置 | `settings:view` | 查看系统配置 | ⬜ |
| | `settings:manage` | 修改系统配置 | ⬜ |

**菜单可见性推导规则**：菜单项 = 该模块的 `*:view` 权限点。拥有 `agent:view` 即见「Agent管理」菜单；写操作由对应按钮权限点独立控制，与菜单可见性解耦。

---

## 四、内置角色与权限集（种子数据）

> 以下为推荐默认集，评审可调整；实现时以本节为准。

| 角色（code） | 内置 | 权限集 | 定位 |
|---|:---:|---|---|
| `admin` 超级管理员 | ✅ | 全部 52 个权限点 | 与 `is_superuser` 双保险：admin 用户 `is_superuser=true` |
| `ops` 运营 | | 8 模块全部 `view` + `agent:create/edit/delete/publish/test` + `prompt:create/edit/delete/publish` + `knowledge:create/edit/delete/upload/test` + `tool:create/edit/delete/test` + `model:create/edit/delete` + `conversation:view/annotate/export` + `analytics:view/export` | 业务运营：全模块运营权，无系统管理权 |
| `developer` 开发者 | | 全部 `view`（8 模块 + conversation + analytics）+ `agent:create/edit` + `model:create/edit` + `prompt:create/edit` + `knowledge:create/edit/upload` + `tool:create/edit` + `conversation:annotate` | 开发调试：可建可改，不可删，无发布/测试权 |
| `viewer` 只读 | | 8 模块 `view` + `conversation:view` + `analytics:view` | 只读浏览 |

**内置用户**：`admin / admin123`（`is_superuser=true`，登录成功页建议改密，不强制）。

**默认角色**：新建用户不强制分配角色，无角色用户仅有登录、`/users/me`、个人主页访问能力。

---

## 五、后端需求

### 5.1 权限校验依赖（核心）

1. 在依赖注入层新增**权限点校验工厂** `require_permission(code)`：
   - 注入 `get_current_user` 得到用户；
   - `is_superuser` 直接放行；
   - 否则取用户权限点集合，`code` 不在集合中 → 抛业务异常（业务码 403，HTTP 403，message「没有权限执行该操作」）；
   - 权限点常量集中定义在单一模块（如 `src/core/perm_codes.py`），与第三章矩阵一一对应，禁止在接口里散落字符串。
2. 全量接口挂接：按第三章「强控」列，逐接口声明所需权限点。接口→权限点映射总表由实现侧按 `app/docs/10-API接口规范.md` 与本 PRD 第三章生成，纳入代码评审检查项（每个强控接口必须可追溯到权限点）。
3. 匿名接口白名单：`/health`、`/api/v1/auth/login`、`/api/v1/captcha/*` 不鉴权；`GET /api/v1/users/me` 仅需登录（不要求任何权限点）。

### 5.2 `GET /api/v1/users/me` 响应增强

现有 `UserRead`（id/username/email/is_active）扩展为：

```json
{
  "id": 1, "username": "admin", "email": "...", "is_active": true,
  "is_superuser": true,
  "roles": [{"id":1,"code":"admin","name":"超级管理员"}],
  "permissions": [{"code":"agent:view","name":"Agent查看","module":"agent"}]
}
```

- `permissions` 为用户所有角色权限的**并集**；`is_superuser` 时返回全部 52 个权限点。
- 前端登录后调用本接口，作为菜单/路由/按钮收口的唯一数据源。

### 5.3 安全防护规则（Service 层强制）

| # | 规则 | 拒绝行为 |
|---|------|---------|
| R1 | `is_builtin=true` 的角色不可删除 | 业务码 409「内置角色不可删除」 |
| R2 | 被**任意**角色引用的权限不可删除 | 业务码 409「该权限已被 N 个角色引用，请先解除绑定」 |
| R3 | 系统最后一位 `is_superuser` 用户不可删除 | 业务码 409「不能删除最后一位超级管理员」 |
| R4 | `is_superuser` 用户不可被降级（`is_superuser` 置 false） | 业务码 409「最后一位超级管理员不可降级」 |
| R5 | 用户不可删除当前登录用户自己 | 业务码 409「不能删除当前登录用户」 |
| R6 | 内置角色的 `is_builtin` 属性不可变更 | 无接口暴露该字段，天然封闭 |

### 5.4 数据模型与迁移

1. `roles` 表新增字段 `is_builtin BOOLEAN NOT NULL DEFAULT 0`，Alembic 迁移。
2. 种子迁移（幂等，可重复执行）：
   - 插入全部 52 个权限点；
   - 插入 4 个内置角色并按第四章绑定权限；
   - 创建 `admin` 用户（`is_superuser=true`，密码 bcrypt 哈希 `admin123`）。
3. 应用启动 `lifespan` 校验种子完整性（缺权限点/内置角色则补齐，缺 admin 则创建），日志告警。

---

## 六、前端需求

### 6.1 权限数据流

```
登录成功
  → GET /users/me（真实后端模式；Mock 模式由 mockAuthService 返回固定全量权限）
  → localStorage: cg_perms (string[]) + cg_is_superuser (bool)
  → 应用初始化时（刷新页面）读取 localStorage 恢复
退出登录 / 401 → 清除
```

1. 新增工具 `hasPerm(code: string): boolean`：`cg_is_superuser === true || code ∈ cg_perms`。
2. 权限缓存失效策略：token 过期（401 跳登录）自然清除；角色权限变更后，旧权限需**重新登录**生效（与 1.3 非目标一致）。

### 6.2 路由与菜单收口

1. `App.tsx` 每个受保护路由增加 `meta={{ perm: '<模块>:view' }}`；`AuthGuard` 在现有登录检查后追加 `hasPerm(routePerm)` 校验，不通过 → 渲染 `/403` 页面（新增）。
2. 路由 `perm` 映射：

| 路由 | 权限点 | 路由 | 权限点 |
|------|--------|------|--------|
| `/agents/*` | `agent:view` | `/knowledge/*` | `knowledge:view` |
| `/models/*` | `model:view` | `/tools/*` | `tool:view` |
| `/prompts/*` | `prompt:view` | `/conversations/*` | `conversation:view` |
| `/analytics/*` | `analytics:view` | `/system/users` | `user:view` |
| （Profile/Settings/Dashboard） | 仅需登录 | `/system/roles` | `role:view` |
| | | `/system/permissions` | `perm:view` |
| | | `/system/api-keys` | `apikey:view` |
| | | `/system/audit` | `audit:view` |
| | | `/system/alerts` | `alert:view` |
| | | `/system/settings` | `settings:view` |

3. `DashboardLayout.tsx` 侧边栏菜单项同样配置 `perm`，`hasPerm` 为 false 的菜单项**隐藏**（非置灰）；「系统管理」子菜单在无任何子项可见时整组隐藏。

### 6.3 按钮级操作收口

规则：操作按钮 `disabled={!hasPerm('X')}` 且 tooltip 提示「无权限」；危险操作（删除）在确认弹窗文案中不再重复提示。各模块对照：

| 页面 | 按钮 → 权限点 |
|------|---------------|
| Agent 列表/详情 | 创建→`agent:create`；编辑→`agent:edit`；删除→`agent:delete`；发布/启停/回滚→`agent:edit`（发布为 `agent:publish`）；测试→`agent:test` |
| 模型 列表/详情 | 创建/供应商创建→`model:create`；编辑/连接测试→`model:edit`；删除→`model:delete` |
| Prompt 列表/详情 | 创建→`prompt:create`；编辑/回滚→`prompt:edit`；删除→`prompt:delete`；发布→`prompt:publish` |
| 知识库 列表/详情 | 创建→`knowledge:create`；编辑配置/重试文档→`knowledge:edit`；删除→`knowledge:delete`；上传文档→`knowledge:upload`；检索测试→`knowledge:test` |
| 工具 列表/详情 | 创建→`tool:create`；编辑/启停→`tool:edit`；删除→`tool:delete`；测试→`tool:test` |
| 用户管理 | 创建→`user:create`；编辑/启停→`user:edit`；删除→`user:delete`；分配角色→`user:assign_role` |
| 角色管理 | 创建→`role:create`；编辑→`role:edit`；删除→`role:delete`；分配权限→`role:assign_perm` |
| 权限管理 | 创建→`perm:create`；编辑→`perm:edit`；删除→`perm:delete` |
| 对话日志 | 标注→`conversation:annotate`；导出→`conversation:export`（Mock 态，接口不接） |
| 数据统计 | 导出→`analytics:export`（Mock 态） |
| API Key | 创建/编辑/吊销→`apikey:manage`（Mock 态） |
| 告警规则 | 管理→`alert:manage`（Mock 态） |
| 系统设置 | 保存→`settings:manage`（Mock 态） |

> 注：个人主页（`/profile`、`/settings`）操作自身资料，仅需登录，无权限点。

### 6.4 错误处理

`ApiClient` 增加 **HTTP 403** 分支：弹出 toast「没有权限执行该操作」，**不**跳转登录（与 401 分支解耦）。业务码 403 同此处理。Mock 模式下 403 不出现，无需模拟。

---

## 七、API 变更清单（实现核对用）

| 变更 | 内容 |
|------|------|
| **改** | `GET /api/v1/users/me` 响应增加 `is_superuser / roles / permissions`（5.2） |
| **改** | 全部强控接口挂 `require_permission`（5.1），无签名变化 |
| **改** | 用户/角色/权限 Service 增加 5.3 防护规则 |
| **新增字段** | `roles.is_builtin`（5.4） |
| **新增迁移** | ① `is_builtin` 列 ② 种子数据（权限点/内置角色/admin） |
| **不新增接口** | 权限树不做独立接口，角色分配权限页沿用 `GET /permissions/` 全量列表 + 前端按模块分组 |

---

## 八、验收标准（关键场景）

| # | 场景 | 预期 |
|---|------|------|
| A1 | 创建无角色用户 → 登录 → 前端 | 仅见工作台/个人信息/设置；直接访问 `/agents` 落 `/403` 页 |
| A2 | 无角色用户直接调用 `POST /api/v1/agents` | HTTP 403「没有权限执行该操作」 |
| A3 | 分配 `viewer` 角色 → 重新登录 | 8 模块菜单可见，创建/编辑/删除/测试按钮全部 disabled |
| A4 | `ops` 角色用户 | 按第四章权限集：可删 Agent、可发布 Prompt、不见任何「系统管理」菜单 |
| A5 | admin（`is_superuser`） | 全部菜单与按钮可用；`/users/me` 返回 52 个权限点 |
| A6 | 删除内置角色 `admin` | 409「内置角色不可删除」 |
| A7 | 删除被角色引用的权限 | 409「该权限已被 N 个角色引用…」 |
| A8 | 删除唯一超管用户 / 降级其 `is_superuser` | 409（R3/R4） |
| A9 | 用户删除自己 | 409（R5） |
| A10 | 权限变更后不重新登录 | 旧权限继续生效（已知限制，非缺陷） |
| A11 | 全新环境 `alembic upgrade head` + 启动 | admin/admin123 可登录，种子完整（启动校验日志无告警） |

---

## 九、风险与假设

| # | 项 | 说明 |
|---|----|------|
| 9.1 | 权限并集语义 | 多角色取并集（union）；不提供"角色互斥"能力 |
| 9.2 | 权限点静态化 | 新建权限点无接口映射即无效；矩阵（第三章）为唯一事实源，增删权限点须同步改代码并评审 |
| 9.3 | 缓存粒度 | 权限快照存于前端 localStorage，生命周期=登录会话；管理动作（改角色权限）需目标用户重新登录生效 |
| 9.4 | 前端预留权限点 | conversation/analytics/apikey/audit/alert/settings 后端未实现，本期仅前端控制；后续模块落地时直接挂接同名权限点 |
| 9.5 | Mock 模式 | Mock 模式默认返回全量权限，权限 UI 收口仅在真实后端模式可完整验证；联调用 `VITE_USE_MOCK=false` |
| 9.6 | 超管旁路绕过内置保护 | R1–R5 在 Service 层执行，**超管同样受限**（内置角色/末位超管保护对 `is_superuser` 也生效），仅接口级权限点检查被旁路 |

---

## 十、交付物与验收顺序

1. 后端：`require_permission` + 权限点常量模块 + 全量接口挂接（A2/A5）
2. 后端：`/users/me` 增强 + 种子迁移 + 防护规则（A6–A9、A11）
3. 前端：权限数据流 + 路由/菜单/按钮收口 + 403 页（A1、A3、A4）
4. 联调：`VITE_USE_MOCK=false` 全场景回归（A1–A11）

## 十一、变更记录

| 版本 | 日期 | 说明 |
|------|------|------|
| V1 | 2026-03-19 | RBAC 数据层 + 用户/角色/权限 CRUD（见 PROJECT_SPEC.md） |
| V2 | 2026-12-01 | 本文档：操作级权限点矩阵、前后端鉴权执行、内置角色与种子数据、安全防护规则 |
