---
name: travel-roadbook-amap
description: 将已经完成的多日旅行计划 Markdown 制作为响应式旅行 Roadbook，使用高德真实 POI、真实 Driving 路线与静态 geometry，并构建可私下本地使用的单文件 HTML。适用于“旅行计划转 Roadbook／旅行地图网页／交互式旅行手册”；不用于从零规划旅行、推荐目的地、找机票或制作普通地图 Demo。
metadata:
  short-description: 将成熟旅行计划制作成真实高德 Roadbook
---

# Travel Roadbook · AMap

把用户已经规划完成的旅行 Markdown 转换为稳定、可审计的纯 HTML/CSS/JavaScript Roadbook。Markdown 始终是行程事实的唯一来源；高德数据只补充 POI、坐标、驾车距离、时间和道路 geometry。

## Phase 0：任何写入前的硬门槛

先完成以下全部步骤。在此之前不得创建目录、复制模板、写 JSON、生成 `config.js` 或调用批量地图查询。

1. 确定唯一输入 Markdown。若工作目录有多个合理候选且用户没有指定，集中请用户选择并停止；不要猜。
2. 在 Agent 层按 capability 检查高德官方 MCP，而不是依赖 server 名。必须有等效的 POI text search、POI detail、around search 与 Driving route planning 四项能力。
3. 用输入中的一个明确地点做一次最小合法 POI 查询，确认 MCP 网络和鉴权可用；不保存结果，不展开批量查询。
4. 记录以下矩阵，四项都必须为 `✓`：

   ```text
   POI text search           ✓
   POI detail                ✓
   POI around search         ✓
   Driving route planning    ✓
   ```

5. 运行 `scripts/preflight.ps1` 检查 Markdown、UTF-8、多日结构、PowerShell、.NET、Edge/Chrome、JS API 配置、`webapi.amap.com` 网络与目标目录状态。
6. 只有 Agent 层 Phase 0A 和脚本 Phase 0B 都通过，才可运行 `scripts/initialize-project.ps1`。必须同时传入 `-McpCapabilitiesPassed` 与 `-LocalPreflightPassed`。

若任一项失败，输出并停止：

```text
PRECHECK_FAILED

缺失：
- ...

没有创建或修改任何 Roadbook 文件。
```

不要自动安装、配置、申请或填写凭证；只有用户后续明确要求时才协助配置。配置不完整时读取 [references/prerequisites.md](references/prerequisites.md)。

## Runtime pipeline

按顺序执行，不跳过人工确认门槛：

1. **Source audit**：完整读完 Markdown 后再总结 dayCount、日期、住宿、Driving days、branches、conditional/adaptive/optional 项与未解析地点。读取 [references/source-contract.md](references/source-contract.md)。草稿不是成熟计划时报告 `SOURCE_NOT_FINAL` 并停止，不补写旅行内容。
2. **Parse itinerary**：生成 `data/itinerary.json`；这是原文的结构化表达，不是重规划。只要 optional、fallback 或 alternative 改变某 Day 的 Driving connectivity／route-key 集合，就必须建模为可选择的 Branch；不改变道路集合的散步、适应性停留等仍可保留为普通条件项。使用 [references/data-model.md](references/data-model.md)。
3. **Resolve POIs**：先查可复用缓存，再按 text search → detail → 必要时 around search 消歧。读取 [references/amap-poi-workflow.md](references/amap-poi-workflow.md)。禁止猜坐标。分别记录用户行程语义 `displayCategory` 与车辆实际导航设施 `routingFacilityCategory`；需要 Flight/Rail 示意线的端点即使不显示 Marker，也必须有真实高德坐标。
4. **User resolution gate**：先收集所有同名、入口、停车、proxy、命名道路与 branch 默认值问题，再一次性请用户确认。未确认项不能标记为 confirmed；确认完成后，相应 approval/confirmation warning 必须改为 `resolved`，不能继续作为 active warning。
5. **Build routes**：按真实交通方式生成 segments；只有 `driving` 有 route key。Markdown 明确要求“经／走／沿／穿越／必须走”某条命名道路时，必须用 Driving steps、已确认高德 routing anchor 或用户确认形成验证证据；无法验证时 fail closed。读取 [references/route-semantics.md](references/route-semantics.md)。
6. **AMap Driving**：为所有已确认 driving 端点调用 MCP，记录 `LEAST_TIME`、距离、纯驾驶时间、steps 与来源。外部结果不得重排原日程。
7. **Capture geometry**：运行 `scripts/capture-geometry.ps1`，由 PowerShell/.NET + Edge/Chrome 自动提取 `AMap.Driving routes[0].steps[].path`。读取 [references/geometry-workflow.md](references/geometry-workflow.md)。不允许直线或估算 geometry。
8. **Generate Roadbook**：复用 `assets/template/`；不要从零重写 UI。旅行标题、日期、天数、统计、branch、地图上下文和输出文件名全部来自 itinerary 数据。
9. **Validate**：先运行 `scripts/validate-data.ps1 -Stage Release`，再按 [references/validation.md](references/validation.md) 做交互与响应式 QA。存在 branch 时必须逐个切换验证。
10. **Build single HTML**：默认运行 `build-single.ps1 -Profile Share`，只内嵌运行时数据；开发审计时显式使用 `-Profile Audit`。两种 Profile 共用同一 `app.js`，并分别用 `scripts/validate-build.ps1 -Profile Share|Audit` 验证。普通输出位于 `dist/<动态旅行名> Roadbook.html`，Audit 输出使用清晰的 `-Audit` 后缀。
11. **Browser QA**：实际检查 320、360、390、430、768、1024、1440、1920 宽度的核心断点；使用页面的 `window.__ROADBOOK_TEST__.getSnapshot()` 和 `window.RoadbookDev.getGeometryStatus()` 验证可观察状态。
12. **Final report**：报告输入 fingerprint、POI/route/geometry 数量、人工确认、branch 默认值、QA、单文件路径与限制。只有 geometry 完整且所有 release gate 通过时才能说“finished”。

## 不可破坏的约束

- 不改写、删减、增补或重排 Markdown 的旅行事实；不把高德候选当作用户决定。
- 不用模型记忆、网页搜索、其他地图、地理中心或手工估算补坐标。
- 不让 Walking、Flight、Rail、景区车复用 Driving。Flight/Rail 只能是明确标注的 schematic；其真实高德端点坐标不等于真实航线／轨道 geometry。
- 每个 driving usage 显式保存 segment 的 `executionConditional`；Branch 使用独立的 `activationConditional`。Selected Branch 的路线 certainty 只看前者，Overview 才综合两者、方案角色与默认方案。旧 `branch.executionConditional` 只允许兼容读取。
- 任意 Day 都可有任意数量 branches。没有原文默认值时先确认；不得擅自选 A。branch 切换同步 Roadbook、schedule、metrics、POI、Marker、Polyline、route status 与 fit view。
- 静态 geometry 优先于 localStorage 和在线补齐；Release 必须 `expected == withGeometry`、`missing = 0`、`complete = true`。不完整时报告 `BUILD_BLOCKED_GEOMETRY_INCOMPLETE`。
- 保持纯静态 HTML/CSS/JavaScript 和 PowerShell/.NET；不引入 Node、npm、Vite、React、数据库、后端框架或运行时 GitHub 依赖。
- 不提交 `config.js`、`dist/`、密钥或私有单文件。公开部署前读取 [references/security.md](references/security.md)。
- 默认不执行 git commit/push，也不覆盖未知目录或未知文件。

## 失败处理

读取 [references/failure-modes.md](references/failure-modes.md)，使用其中稳定错误码、原因和下一步。真实数据失败时保留已验证的 Roadbook 内容和 warning，但绝不以假地图元素伪装完成。

## 模板维护

普通运行只复制并使用稳定模板。只有用户明确要求修改 Roadbook 设计或模板本身时，才读取 [references/ui-spec.md](references/ui-spec.md) 并改动 `assets/template/`；改完必须重跑通用性扫描、secret scan、桌面/移动 QA 和独立构建测试。
