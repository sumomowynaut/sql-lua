MODS["session"] = (function()
local _M = {}
local engine = myRequire("sql_engine")
local Q = myRequire("questions")
local D = myRequire("data_tables")

local M = {}

local NULL = D.NULL

-- 称号阈值
local TITLES = {
  { min = 42, name = "星辰与深渊的誊录者" },
  { min = 25, name = "协会档案官" },
  { min = 11, name = "委托书手" },
  { min = 1,  name = "台账见习" },
  { min = 0,  name = "见习誊录员" },
}

local function titleFor(passedCount)
  for _, t in ipairs(TITLES) do
    if passedCount >= t.min then return t.name end
  end
  return TITLES[#TITLES].name
end

M.TITLES = TITLES

--[[ 新建会话 ]]
function M.new()
  return {
    index = 1,          -- 当前题序号 1..42
    passed = {},        -- qid -> true
    revealed = {},      -- qid -> true
    previewCount = 0,   -- 自测次数（不持久化）
    submitCount = 0,    -- 提交次数（不持久化）
    lastRef = nil,      -- 上次操作结果
  }
end

--[[ 从存档恢复；saveTable 可为 nil ]]
function M.load(saveTable)
  local s = M.new()
  if type(saveTable) ~= "table" then return s end

  if type(saveTable.index) == "number" then
    local i = math.floor(saveTable.index)
    if i >= 1 and i <= Q.count then s.index = i end
  end
  if type(saveTable.passed) == "table" then
    for _, qid in ipairs(Q.order) do
      if saveTable.passed[qid] == true then s.passed[qid] = true end
    end
  end
  if type(saveTable.revealed) == "table" then
    for _, qid in ipairs(Q.order) do
      if saveTable.revealed[qid] == true then s.revealed[qid] = true end
    end
  end
  return s
end

--[[ 导出存档 ]]
function M.export(s)
  local passed, revealed = {}, {}
  for _, qid in ipairs(Q.order) do
    if s.passed[qid] then passed[qid] = true end
    if s.revealed[qid] then revealed[qid] = true end
  end
  return {
    index = s.index,
    passed = passed,
    revealed = revealed,
  }
end

function M.current(s)
  return Q.at(s.index)
end

function M.goTo(s, index)
  if type(index) ~= "number" then return false end
  local i = math.floor(index)
  if i < 1 or i > Q.count then return false end
  s.index = i
  s.lastRef = nil
  return true
end

function M.next(s)
  if s.index < Q.count then
    s.index = s.index + 1
    s.lastRef = nil
    return true
  end
  return false
end

function M.prev(s)
  if s.index > 1 then
    s.index = s.index - 1
    s.lastRef = nil
    return true
  end
  return false
end

--[[ 进度统计 ]]
function M.progress(s)
  local passedCount = 0
  for _, qid in ipairs(Q.order) do
    if s.passed[qid] then passedCount = passedCount + 1 end
  end
  local revealedCount = 0
  for _, qid in ipairs(Q.order) do
    if s.revealed[qid] then revealedCount = revealedCount + 1 end
  end
  return {
    index = s.index,
    total = Q.count,
    passedCount = passedCount,
    revealedCount = revealedCount,
    title = titleFor(passedCount),
    allPassed = (passedCount == Q.count),
  }
end

--[[ 取本题用到的表，供 UI 外显 ]]
function M.tablesOf(q)
  local out = {}
  if not q or type(q.tables) ~= "table" then return out end
  for _, name in ipairs(q.tables) do
    local t = D.get(name)
    if t then out[#out + 1] = t end
  end
  return out
end

--[[ 自测运行：只跑不计分。A7：只有这里 +1 ]]
function M.run(s, sql)
  local q = M.current(s)
  if not q then
    return { mode = "preview", status = "error",
             error = { code = "E999", msg = "找不到当前题" } }
  end

  s.previewCount = s.previewCount + 1

  local r = engine.run(sql, D.byName)

  local out = {
    mode = "preview",
    scored = false,
    sql = sql,
    status = r.ok and "ok" or "error",
    qid = q.id,
  }

  if not r.ok then
    out.error = r
    out.text = engine.friendly(r)
    s.lastRef = out
    return out
  end

  out.result = r
  out.colTypes = M.colTypesOf(q, r)
  out.table = engine.fmt_result(r, out.colTypes, 8)
  out.summary = ("%d 列 x %d 行"):format(#r.cols, #r.rows)

  local exp = M.expectedOf(q)
  if exp then
    local ok, diff = engine.judge(r, exp, q.ordered)
    out.matchesExpected = ok
    out.diff = diff
  end

  s.lastRef = out
  return out
end

--[[ 提交判题：计分。A7：这里不再调 run()，避免 previewCount 被污染 ]]
function M.submit(s, sql)
  local q = M.current(s)
  if not q then
    return { mode = "submit", status = "error", scored = true, pass = false,
             verdict = "找不到当前题" }
  end

  s.submitCount = s.submitCount + 1

  local r = engine.run(sql, D.byName)

  local out = {
    mode = "submit",
    scored = true,
    sql = sql,
    status = r.ok and "ok" or "error",
    qid = q.id,
  }

  if not r.ok then
    out.error = r
    out.text = engine.friendly(r)
    out.pass = false
    out.verdict = "运行失败，未计分（可继续自测）"
    s.lastRef = out
    return out
  end

  out.result = r
  out.colTypes = M.colTypesOf(q, r)
  out.table = engine.fmt_result(r, out.colTypes, 8)
  out.summary = ("%d 列 x %d 行"):format(#r.cols, #r.rows)

  local exp = M.expectedOf(q)
  if not exp then
    out.pass = false
    out.verdict = "本题缺少判定基准"
    s.lastRef = out
    return out
  end

  local ok, diff = engine.judge(r, exp, q.ordered)
  out.matchesExpected = ok
  out.diff = diff
  out.pass = ok

  if ok then
    local first = not s.passed[q.id]
    s.passed[q.id] = true
    out.firstPass = first
    out.verdict = first and "通过（首次）" or "通过"
  else
    -- A8：未通过时 diff 是玩家最需要的信息，不被其它提示盖掉
    out.verdict = "未通过 | " .. tostring(diff or "结果不一致")
  end

  s.lastRef = out
  return out
end

--[[ 看参考答案 ]]
function M.reveal(s)
  local q = M.current(s)
  if not q then
    return { mode = "reveal", refSql = nil, text = "找不到当前题" }
  end
  s.revealed[q.id] = true
  return {
    mode = "reveal",
    qid = q.id,
    refSql = q.refSql,
    text = q.refSql,
  }
end

--[[ 期望值：从题结构取（题里已是 data_tables.NULL 哨兵） ]]
function M.expectedOf(q)
  if not q or type(q.expected) ~= "table" then return nil end
  return q.expected
end

--[[ 推断结果列的类型，供显示补零 ]]
function M.colTypesOf(q, r)
  local types = {}
  local used = M.tablesOf(q)
  for i, cname in ipairs(r.cols) do
    local found = nil
    for _, t in ipairs(used) do
      local idx = D.colIndex(t, cname)
      if idx and t.types and t.types[idx] then
        found = t.types[idx]
        break
      end
    end
    types[i] = found
  end
  return types
end

--[[
  面板渲染：把操作结果变成玩家看到的文本。
  文本视窗有长度上限，所以结果表格已在引擎侧截断为前 8 行。
]]
function M.panel(out)
  if type(out) ~= "table" then return "" end
  local L = {}

  if out.mode == "preview" then
    L[#L + 1] = "【自测运行】不计分 · 可反复运行"
  elseif out.mode == "submit" then
    L[#L + 1] = "【提交判题】" .. tostring(out.verdict or "")
  elseif out.mode == "reveal" then
    L[#L + 1] = "【参考答案】随时可看 · 不扣分"
  end

  L[#L + 1] = "────────────────────────"

  if out.mode == "reveal" then
    if out.refSql then
      L[#L + 1] = out.refSql
    else
      L[#L + 1] = "（本题暂无参考答案）"
    end
    return table.concat(L, "\n")
  end

  if out.status == "error" then
    L[#L + 1] = "运行没有成功："
    L[#L + 1] = tostring(out.text or "")
    if out.error and out.error.code then
      L[#L + 1] = "（错误码 " .. tostring(out.error.code) .. "，不计分、不扣次数）"
    end
    return table.concat(L, "\n")
  end

  L[#L + 1] = "你的结果（" .. tostring(out.summary or "") .. "）"
  L[#L + 1] = tostring(out.table or "")
  L[#L + 1] = "────────────────────────"

  if out.matchesExpected == true then
    L[#L + 1] = "对照：与示例输出一致"
  elseif out.matchesExpected == false then
    L[#L + 1] = "对照：" .. tostring(out.diff or "与示例输出不一致")
  end

  if out.mode == "preview" then
    L[#L + 1] = "────────────────────────"
    L[#L + 1] = "[ 继续修改 ]  [ 提交判题 ]  [ 看参考答案 ]"
  elseif out.mode == "submit" then
    if out.pass then
      L[#L + 1] = "√ 通过" .. (out.firstPass and "（已记录）" or "")
    else
      L[#L + 1] = "未通过。不扣血、不重开；改完再试，或点「看参考答案」。"
    end
  end

  return table.concat(L, "\n")
end

--[[ 顶部信息条 ]]
function M.header(s)
  local q = M.current(s)
  local p = M.progress(s)
  local chapterName = ""
  if q then
    for _, c in ipairs(Q.CHAPTERS) do
      if c.id == q.chapter then chapterName = c.name break end
    end
  end
  return {
    level = ("第 %d/%d 关"):format(p.index, p.total),
    chapter = chapterName,
    title = q and q.title or "",
    kp = q and q.kp or "",
    progress = ("已通过 %d / %d · %s"):format(p.passedCount, p.total, p.title),
  }
end

return M

end)()

-- ===== data: font_fix =====
-- ============================================================
-- 字号修正表（由 tools/gen_font_fix.py 生成，勿手改）
--
-- 背景：真机导入 GIA 后，所有文本控件都被按 20 号字渲染，
--       行高不够导致文字被竖直压扁、并出现滚动条。
-- 做法：启动时按本表把每个文本控件的 fontSize 强制改回设计值。
--       fontSize 是官方文档列明的「可写」字段（Tweenable）。
-- ============================================================
local FONT_BY_SIZE = {
  [12] = {
    "dt_r0_c0", "dt_r0_c1", "dt_r0_c2", "dt_r0_c3", "dt_r0_c4", "dt_r0_c5",
    "dt_r0_c6", "dt_r0_c7", "dt_r0_c8", "dt_r1_c0", "dt_r1_c1", "dt_r1_c2",
    "dt_r1_c3", "dt_r1_c4", "dt_r1_c5", "dt_r1_c6", "dt_r1_c7", "dt_r1_c8",
    "dt_r2_c0", "dt_r2_c1", "dt_r2_c2", "dt_r2_c3", "dt_r2_c4", "dt_r2_c5",
    "dt_r2_c6", "dt_r2_c7", "dt_r2_c8", "dt_r3_c0", "dt_r3_c1", "dt_r3_c2",
    "dt_r3_c3", "dt_r3_c4", "dt_r3_c5", "dt_r3_c6", "dt_r3_c7", "dt_r3_c8",
    "dt_r4_c0", "dt_r4_c1", "dt_r4_c2", "dt_r4_c3", "dt_r4_c4", "dt_r4_c5",
    "dt_r4_c6", "dt_r4_c7", "dt_r4_c8", "dt_r5_c0", "dt_r5_c1", "dt_r5_c2",
    "dt_r5_c3", "dt_r5_c4", "dt_r5_c5", "dt_r5_c6", "dt_r5_c7", "dt_r5_c8",
    "dt_r6_c0", "dt_r6_c1", "dt_r6_c2", "dt_r6_c3", "dt_r6_c4", "dt_r6_c5",
    "dt_r6_c6", "dt_r6_c7", "dt_r6_c8", "dt_r7_c0", "dt_r7_c1", "dt_r7_c2",
    "dt_r7_c3", "dt_r7_c4", "dt_r7_c5", "dt_r7_c6", "dt_r7_c7", "dt_r7_c8",
    "dt_r8_c0", "dt_r8_c1", "dt_r8_c2", "dt_r8_c3", "dt_r8_c4", "dt_r8_c5",
    "dt_r8_c6", "dt_r8_c7", "dt_r8_c8", "dt_r9_c0", "dt_r9_c1", "dt_r9_c2",
    "dt_r9_c3", "dt_r9_c4", "dt_r9_c5", "dt_r9_c6", "dt_r9_c7", "dt_r9_c8",
    "rt_r0_c0", "rt_r0_c1", "rt_r0_c2", "rt_r0_c3", "rt_r0_c4", "rt_r0_c5",
    "rt_r0_c6", "rt_r0_c7", "rt_r0_c8", "rt_r1_c0", "rt_r1_c1", "rt_r1_c2",
    "rt_r1_c3", "rt_r1_c4", "rt_r1_c5", "rt_r1_c6", "rt_r1_c7", "rt_r1_c8",
    "rt_r2_c0", "rt_r2_c1", "rt_r2_c2", "rt_r2_c3", "rt_r2_c4", "rt_r2_c5",
    "rt_r2_c6", "rt_r2_c7", "rt_r2_c8", "rt_r3_c0", "rt_r3_c1", "rt_r3_c2",
    "rt_r3_c3", "rt_r3_c4", "rt_r3_c5", "rt_r3_c6", "rt_r3_c7", "rt_r3_c8",
    "rt_r4_c0", "rt_r4_c1", "rt_r4_c2", "rt_r4_c3", "rt_r4_c4", "rt_r4_c5",
    "rt_r4_c6", "rt_r4_c7", "rt_r4_c8", "rt_r5_c0", "rt_r5_c1", "rt_r5_c2",
    "rt_r5_c3", "rt_r5_c4", "rt_r5_c5", "rt_r5_c6", "rt_r5_c7", "rt_r5_c8",
    "rt_r6_c0", "rt_r6_c1", "rt_r6_c2", "rt_r6_c3", "rt_r6_c4", "rt_r6_c5",
    "rt_r6_c6", "rt_r6_c7", "rt_r6_c8", "rt_r7_c0", "rt_r7_c1", "rt_r7_c2",
    "rt_r7_c3", "rt_r7_c4", "rt_r7_c5", "rt_r7_c6", "rt_r7_c7", "rt_r7_c8",
    "rt_r8_c0", "rt_r8_c1", "rt_r8_c2", "rt_r8_c3", "rt_r8_c4", "rt_r8_c5",
    "rt_r8_c6", "rt_r8_c7", "rt_r8_c8", "光标提示", "词块_%月%_文字", "词块_2026-08-01_文字",
    "词块_2026-09-01_文字", "词块_25岁以下_文字", "词块_25岁及以上_文字", "词块_female_文字", "词块_male_文字", "词块_少年_文字",
    "词块_未知_文字", "词块_璃月_文字", "词块_稻妻_文字", "词块_蒙德_文字", "词块_资深_文字", "词块_青年_文字",
    "词块标签",
  },
  [13] = {
    "Tab任务_文字", "Tab数据表_文字", "Tab知识_文字", "Tab结果_文字", "剧情引子", "小贴士",
    "结果摘要", "进度", "键_%_文字", "键_'_文字", "键_(_文字", "键_)_文字",
    "键_*_文字", "键_,_文字", "键_-_文字", "键_._文字", "键_/_文字", "键_0_文字",
    "键_1_文字", "键_2_文字", "键_3_文字", "键_4_文字", "键_5_文字", "键_6_文字",
    "键_7_文字", "键_8_文字", "键_9_文字", "键_;_文字", "键_<_文字", "键_=_文字",
    "键_>_文字", "键_AND_文字", "键_ASC_文字", "键_AS_文字", "键_Aa_文字", "键_BETWEEN_文字",
    "键_COUNT(*)_文字", "键_DESC_文字", "键_DISTINCT_文字", "键_FROM_文字", "键_GROUP BY_文字", "键_HAVING_文字",
    "键_IN_文字", "键_IS NULL_文字", "键_JOIN_文字", "键_LEFT JOIN_文字", "键_LIKE_文字", "键_LIMIT_文字",
    "键_NOT_文字", "键_ON_文字", "键_ORDER BY_文字", "键_OR_文字", "键_SELECT_文字", "键_WHERE_文字",
    "键___文字", "键_全清_文字", "键_删右_文字", "键_右_文字", "键_左_文字", "键_空格_文字",
    "键_退格_文字",
  },
  [14] = {
    "下一关按钮_文字", "任务描述", "任务标签", "提交判题_文字", "插入骨架_文字", "数据表名",
    "目录按钮_文字", "看参考答案_文字", "知识点标题", "知识点正文", "知识点编号", "章节名",
    "结果提示", "结果标题", "自测运行_文字", "语法模板",
  },
  [15] = {
    "关卡_01_文字", "关卡_02_文字", "关卡_03_文字", "关卡_04_文字", "关卡_05_文字", "关卡_06_文字",
    "关卡_07_文字", "关卡_08_文字", "关卡_09_文字", "关卡_10_文字", "关卡_11_文字", "关卡_12_文字",
    "关卡_13_文字", "关卡_14_文字", "关卡_15_文字", "关卡_16_文字", "关卡_17_文字", "关卡_18_文字",
    "关卡_19_文字", "关卡_20_文字", "关卡_21_文字", "关卡_22_文字", "关卡_23_文字", "关卡_24_文字",
    "关卡_25_文字", "关卡_26_文字", "关卡_27_文字", "关卡_28_文字", "关卡_29_文字", "关卡_30_文字",
    "关卡_31_文字", "关卡_32_文字", "关卡_33_文字", "关卡_34_文字", "关卡_35_文字", "关卡_36_文字",
    "关卡_37_文字", "关卡_38_文字", "关卡_39_文字", "关卡_40_文字", "关卡_41_文字", "关卡_42_文字",
    "关卡号", "目录关闭_文字", "键_A_文字", "键_B_文字", "键_C_文字", "键_D_文字",
    "键_E_文字", "键_F_文字", "键_G_文字", "键_H_文字", "键_I_文字", "键_J_文字",
    "键_K_文字", "键_L_文字", "键_M_文字", "键_N_文字", "键_O_文字", "键_P_文字",
    "键_Q_文字", "键_R_文字", "键_S_文字", "键_T_文字", "键_U_文字", "键_V_文字",
    "键_W_文字", "键_X_文字", "键_Y_文字", "键_Z_文字",
  },
  [17] = {
    "SQL输入框",
  },
  [20] = {
    "目录标题",
  },
}

_G.__FONT_BY_SIZE = FONT_BY_SIZE

-- ===== module: main（挂载脚本主体）=====
local Session = MODS["session"]
local Questions = MODS["questions"]
local DataTables = MODS["data_tables"]
local Engine = MODS["sql_engine"]


-- ============================================================
-- 状态
-- ============================================================
local S           -- 会话
local uiReady = false

-- 表格网格尺寸（必须与 gen_ui_server.py 一致）
local TABLE_COLS = 9
local TABLE_ROWS = 10     -- 表头 + 9 行
local RESULT_ROWS = 9     -- 表头 + 8 行

-- 大小写状态（Aa 键切换）
local upperCase = true

-- 光标位置（UTF-8 字节偏移，nil = 末尾）与光标符
local cursorPos = 0
local CURSOR_CHAR = "▏"

-- 前向声明（renderQuestion 在它们之前定义）
local catVisible = false
local refreshCatalogButtons = nil
local registerClick = nil
local setupManualClick = nil
local renderInput = nil        -- 渲染输入框（含光标）
local clearInput = nil
local insertText = nil
local backspace = nil
local deleteForward = nil
local cursorLeft = nil
local cursorRight = nil
local toggleCase = nil
local insertSkeleton = nil
local switchLeftTab = nil      -- Tab 切换
local switchRightTab = nil
local applyTabs = nil

-- 自定义变量名（存档字符串由服务端写入，客户端只读）
local VAR_SAVE = "SqlLedger_Save"
-- 客户端 → 服务端的存档上报信号名（服务端节点图需监听同名信号）
local SIGNAL_SAVE = "SqlLedger_Save"

-- ============================================================
-- 控件查找
-- ============================================================
-- 客户端控件模板的模板索引（真机导入后可能被重映射，需按真机校准）
-- 优先从脚本变量 RootPrefabIndex 读，便于不改编代码就换索引
local PREFAB_ROOT = 1073742502

local instRoot = nil
local ctrlCache = {}

-- 本次会话的挂载形态诊断
local MOUNT_MODE = "unknown"   -- "instantiated" | "canvas"

local function findRoot()
  if instRoot and instRoot.alive then return instRoot end

  -- 形态 A：先尝试官方推荐的「实例化客户端控件模板」
  -- 官方：game.InstantiateClientUIControl(controlPrefabIndex, parent)
  --       parent 必须是「存为模板的客户端控件的父节点」
  local okI, inst = pcall(function()
    -- 找一个可作为父节点的 UI 根
    local okR, roots = pcall(game.GetClientUIRoots)
    local parent = (okR and type(roots) == "table" and roots[1]) or nil
    if not parent then return nil end
    local idx = PREFAB_ROOT
    if script.GetParam then
      local okp, v = pcall(script.GetParam, script, "RootPrefabIndex")
      if okp and type(v) == "number" and v > 0 then idx = v end
    end
    return game.InstantiateClientUIControl(idx, parent)
  end)

  if okI and inst then
    instRoot = inst
    MOUNT_MODE = "instantiated"
    print("[委托簿] 形态 A：已实例化客户端控件模板（索引 " .. tostring(PREFAB_ROOT) .. "）")
    return inst
  end

  -- 形态 B：直接取画布根（GetClientUIRoots 返回「画布中的默认容器节点」）
  local ok2, roots = pcall(game.GetClientUIRoots)
  if ok2 and type(roots) == "table" and roots[1] then
    instRoot = roots[1]
    MOUNT_MODE = "canvas"
    print("[委托簿] 形态 B：使用画布根（GetClientUIRoots）")
    return roots[1]
  end

  return nil
end

-- 强制刷新一次绘制：尝试让容器重新激活，触发渲染管线
local function pokeRender()
  local root = findRoot()
  if not root then return end
  -- 官方：SetActive 会改变激活状态并启停脚本；用 SetVisible 只改可见性，更安全
  pcall(function()
    local vis = root.visible
    root:SetVisible(false)
    root:SetVisible(true)
  end)
  -- 也试一次子控件的可见性翻转
  local okC, kids = pcall(function() return root:GetChildren() end)
  if okC and type(kids) == "table" then
    for _, ch in ipairs(kids) do
      pcall(function()
        ch:SetVisible(false)
        ch:SetVisible(true)
      end)
    end
  end
  print("[委托簿] 已尝试刷新绘制")
end
-- 实例化客户端控件模板。
-- 官方约束：只有「存为模板的客户端控件的父节点」可被 InstantiateClientUIControl 动态创建。
-- 这里优先挂到 game 提供的 UI 根；没有根时退到 script.object。
local function ensureInstantiated()
  if findRoot() then return true end

  local idx = PREFAB_ROOT
  if script.GetParam then
    local okp, fromVar = pcall(script.GetParam, script, "RootPrefabIndex")
    if okp and type(fromVar) == "number" and fromVar > 0 then idx = fromVar end
  end

  -- 找一个可挂载的父节点
  local parent = nil
  local okR, roots = pcall(game.GetClientUIRoots)
  if okR and type(roots) == "table" and roots[1] then
    parent = roots[1]
  end
  if not parent then
    local okO, obj = pcall(function() return script.object end)
    if okO and obj then parent = obj end
  end
  if not parent then
    printerr("[委托簿] 没有可用的挂载父节点，无法实例化")
    return false
  end

  local ok, inst = pcall(game.InstantiateClientUIControl, idx, parent)
  if not ok or not inst then
    printerr(("[委托簿] 实例化失败（模板索引 %d）：%s"):format(idx, tostring(inst)))
    return false
  end
  instRoot = inst
  print(("[委托簿] 已实例化客户端控件模板，索引 %d"):format(idx))
  return true
end

-- 递归按名字查找子控件（跨层级）
local function deepFind(node, target, depth)
  if not node then return nil end
  depth = depth or 0
  if depth > 6 then return nil end

  local okN, nm = pcall(function() return node.name end)
  if okN and nm == target then return node end

  local okC, kids = pcall(function() return node:GetChildren() end)
  if not okC or type(kids) ~= "table" then return nil end
  for _, ch in ipairs(kids) do
    local hit = deepFind(ch, target, depth + 1)
    if hit then return hit end
  end
  return nil
end

local function find(name)
  if ctrlCache[name] then return ctrlCache[name] end
  local root = findRoot()
  if not root then return nil end

  -- 先试直接子控件（快），再递归
  local ok, c = pcall(function() return root:FindChild(name) end)
  if ok and c then ctrlCache[name] = c; return c end

  local hit = deepFind(root, name, 0)
  if hit then ctrlCache[name] = hit end
  return hit
end

-- 深度查找（跨层）
local function findByPath(path)
  local root = findRoot()
  if not root then return nil end
  local c = root.FindChild(path)
  if c then return c end
  return nil
end

local function setText(name, text)
  local c = find(name)
  if c then c.text = tostring(text or "") end
end

--[[
  字号修正。

  真机问题：GIA 导出时把所有文本控件的字号写死成 20 号，
  而行高只有 12，于是文字被竖直压扁、并出现滚动条。

  官方 API 文档里 `fontSize` 是「可写」字段（Tweenable），
  所以这里在启动时按设计表把每个控件的字号改回来，
  不需要重新导入 GIA，也不需要改控件属性面板。

  表由 tools/gen_font_fix.py 从存档生成，跟 UI 一起更新。
]]
local function applyFontSizes()
  local table_ok, FONT_BY_SIZE = pcall(require, "font_fix")
  if not table_ok or type(FONT_BY_SIZE) ~= "table" then
    -- bundle 内联模式下 font_fix 直接是全局表
    FONT_BY_SIZE = _G.__FONT_BY_SIZE
  end
  if type(FONT_BY_SIZE) ~= "table" then
    printerr("[委托簿] 字号表缺失，跳过字号修正")
    return 0
  end

  local fixed, missing = 0, 0
  for size, names in pairs(FONT_BY_SIZE) do
    for _, nm in ipairs(names) do
      local c = find(nm)
      if c then
        local ok = pcall(function() c.fontSize = size end)
        if ok then
          fixed = fixed + 1
          -- 同时关掉自适应，避免它再按框高把字号缩回去
          pcall(function() c.adaptiveFontSize = false end)
          pcall(function() c.minimumFontSize = size end)
        end
      else
        missing = missing + 1
      end
    end
  end
  print(("[委托簿] 字号修正：已设置 %d 个控件，未找到 %d 个"):format(fixed, missing))
  return fixed
end

local function getText(name)
  local c = find(name)
  if c then return tostring(c.text or "") end
  return ""
end

--[[
  B1 修复：结果提示框改成两种形态，靠运行时几何切换。

  原因：控件原本钉死在 y=32、高 192、顶对齐，顶边正好压在 rt 表格表头行
  （y 65..85）上，只要写进一个字就盖住列名——成功路径的「√ 与示例输出一致」
  和提交路径的「√ 通过」都会压住表头。

  两种形态（y / 高度相对「结果区」中心坐标系，结果区高 234、半高 117）：
    · 有结果表格 → 收窄成表格下沿的一行结论条（y=-102，高 26，垂直居中）
      表格本身占 32..204，结论条落在 206..232，正好在面板底边 234 之上
    · 无表格（报错 / 参考答案 / 空输入）→ 恢复整块滚动区（y=-11，高 192，顶对齐）
]]
local HINT_Y_TALL, HINT_H_TALL = -11, 192
local HINT_Y_LINE, HINT_H_LINE = -102, 26

local function setHintBox(compact)
  local c = find("结果提示")
  if not c then return end
  pcall(function()
    c.anchoredPositionY = compact and HINT_Y_LINE or HINT_Y_TALL
    c.sizeDeltaY       = compact and HINT_H_LINE or HINT_H_TALL
  end)
  pcall(function()
    if Enum and Enum.TextVerticalAlignment then
      c.verticalAlignment = compact and Enum.TextVerticalAlignment.Middle
                                    or Enum.TextVerticalAlignment.Top
    end
  end)
end

-- 写结果提示；compact=true 表示当前有结果表格，收成表格下方一行
local function hint(text, compact)
  setHintBox(compact and true or false)
  setText("结果提示", text)
end

--[[
  清理 markdown 标记：文本视窗不支持富文本，**粗体** 和 `代码` 必须剥掉，
  否则玩家会看到字面的星号和反引号。
]]
local function cleanMd(s)
  if type(s) ~= "string" then return "" end
  local t = s
  t = t:gsub("%*%*(.-)%*%*", "%1")   -- **bold** -> bold
  t = t:gsub("`(.-)`", "%1")         -- `code` -> code
  t = t:gsub("^%s+", ""):gsub("%s+$", "")
  return t
end


-- ============================================================
-- 数据表渲染（等宽文本表格，带竖线边框）
-- ============================================================
-- 中文按 2 个显示宽度计算，保证列对齐
local function dispLen(s)
  local n = 0
  local i = 1
  while i <= #s do
    local b = s:byte(i)
    local step = 1
    if b >= 0xF0 then step = 4
    elseif b >= 0xE0 then step = 3
    elseif b >= 0xC0 then step = 2 end
    n = n + (step > 1 and 2 or 1)
    i = i + step
  end
  return n
end

-- 右对齐补空格（数值列用）
local function padLeft(s, w)
  local d = dispLen(s)
  if d >= w then return s end
  return string.rep(" ", w - d) .. s
end

-- 左对齐补空格（文本列用）
local function padRight(s, w)
  local d = dispLen(s)
  if d >= w then return s end
  return s .. string.rep(" ", w - d)
end

--[[
  真表格渲染：把数据写进独立单元格控件（{prefix}_r{行}_c{列}）。
  千星字体非等宽，靠空格对齐必然错位，所以必须每格一个控件。
  行 0 = 表头。多余的格子清空。
  对齐：全部左对齐（玩家反馈混排显乱）。
]]
local function fillGrid(prefix, cols, rows, nCols, nRows, types)
  types = types or {}
  for r = 0, nRows - 1 do
    for c = 0, nCols - 1 do
      local name = ("%s_r%d_c%d"):format(prefix, r, c)
      local cell = find(name)
      if cell then
        local txt = ""
        if c < nCols then
          if r == 0 then
            txt = cols[c + 1] or ""
          elseif r <= #rows then
            local v = rows[r][c + 1]
            if v == DataTables.NULL then
              txt = "NULL"
            elseif type(v) == "number" then
              if v == math.floor(v) and math.abs(v) < 1e15 then
                txt = string.format("%d", v)
              else
                txt = string.format("%.2f", v)
              end
            elseif v == nil then
              txt = ""
            else
              txt = tostring(v)
            end
          end
        end
        cell.text = txt
        -- 全部左对齐，保持列内视觉一致
        pcall(function()
          cell.horizontalAlignment = Enum.TextHorizontalAlignment.Left
        end)
      end
    end
  end
end

-- 清空整张网格
local function clearGrid(prefix, nCols, nRows)
  for r = 0, nRows - 1 do
    for c = 0, nCols - 1 do
      local cell = find(("%s_r%d_c%d"):format(prefix, r, c))
      if cell then cell.text = "" end
    end
  end
end

-- ============================================================
-- 渲染当前题
-- ============================================================
local function renderQuestion()
  local q = Session.current(S)
  if not q then return end

  local h = Session.header(S)
  setText("关卡号", h.level)
  setText("章节名", h.chapter)
  setText("进度", h.progress)

  setText("知识点编号", q.kp)
  setText("知识点标题", cleanMd(q.kpTitle))
  setText("知识点正文", cleanMd(q.kpText))
  setText("语法模板", q.kpSyntax)
  setText("小贴士", cleanMd(q.kpTip))

  -- 剧情引子与任务：剥掉 markdown，并限制行数避免压到下方
  -- 剧情引子与任务：只剥 markdown，不截断（截断会让右侧留大片空白）
  setText("剧情引子", cleanMd(q.story))
  setText("任务描述", cleanMd(q.task))

  -- 数据表：本题用到的表（写入真表格网格 dt_r{r}_c{c}）
  local tbls = Session.tablesOf(q)
  if #tbls > 0 then
    local names = {}
    for _, t in ipairs(tbls) do names[#names + 1] = t.name .. " · " .. t.cn end
    setText("数据表名", table.concat(names, "　"))
    local t = tbls[1]
    local okF, errF = pcall(fillGrid, "dt", t.cols or {}, t.rows or {},
                            TABLE_COLS, TABLE_ROWS, t.types)
    if not okF then
      printerr("[委托簿] fillGrid 失败：" .. tostring(errF))
    else
      -- 诊断：确认第一格是否拿到
      local probe = find("dt_r0_c0")
      print(("[委托簿] 数据表填充：%s，表头首格=%s"):format(
        t.name or "?", probe and tostring(probe.text) or "找不到控件"))
    end
  else
    setText("数据表名", "")
    clearGrid("dt", TABLE_COLS, TABLE_ROWS)
  end

  setText("结果标题", "结果区")
  setText("结果摘要", "")
  hint("用下方键盘拼一条 SQL，点「自测运行」看看结果。", false)
  clearGrid("rt", TABLE_COLS, RESULT_ROWS)
  -- 换题时回到「数据表」Tab，方便先看题目数据
  if switchRightTab then switchRightTab("table") end


  -- 输入框：进入关卡时**留空**，不预填答案
  -- （玩家反馈：预填骨架等于直接给了答案；想看骨架可点「插入骨架」）
  S.sqlBuffer = ""
  cursorPos = 0
  renderInput()

  -- 目录开着时同步刷新
  if catVisible and refreshCatalogButtons then
    refreshCatalogButtons()
  end
end

-- ============================================================
-- 操作：自测 / 提交 / 参考答案 / 清空
-- ============================================================
local function readSql()
  -- 从缓冲区读（去掉光标符），保证判题看到的是纯净 SQL
  local raw = S and S.sqlBuffer
  if raw then return raw end
  local inp = find("SQL输入框")
  if not inp then return "" end
  return (tostring(inp.text or ""):gsub(CURSOR_CHAR, ""))
end

local function applyResult(out)
  -- 结果要显示，自动切到「结果」Tab
  if switchRightTab then switchRightTab("result") end

  if out.mode == "preview" then
    setText("结果标题", "自测运行 · 不计分")
  elseif out.mode == "submit" then
    setText("结果标题", "提交判题")
  elseif out.mode == "reveal" then
    setText("结果标题", "参考答案")
  end

  if out.mode == "reveal" then
    setText("结果摘要", "随时可看 · 不扣分")
    hint(tostring(out.refSql or "（本题暂无参考答案）"), false)
    clearGrid("rt", TABLE_COLS, RESULT_ROWS)
    return
  end

  if out.status == "error" then
    setText("结果摘要", "错误码 " .. tostring(out.error and out.error.code or ""))
    clearGrid("rt", TABLE_COLS, RESULT_ROWS)
    hint(Session.panel(out), false)
    return
  end

  setText("结果摘要", tostring(out.summary or ""))

  -- 有结果集就填表格，否则显示文字面板
  local res = out.result
  if res and res.rows and #res.rows > 0 then
    local cols = res.cols or {}
    fillGrid("rt", cols, res.rows, TABLE_COLS, RESULT_ROWS, out.colTypes)
    -- 表格填好后，提示行显示判定结论（在表格下方，两行不冲突）
    local tail = ""
    if out.mode == "submit" then
      if out.pass then
        tail = "√ 通过！" .. (out.verdict or "")
      else
        tail = "× 未通过　" .. tostring(out.verdict or (out.diff and out.diff.reason) or "")
      end
    elseif out.matchesExpected ~= nil then
      tail = out.matchesExpected and "√ 与示例输出一致（未计分）"
                                or "× 与示例输出不一致（未计分）"
    end
    if #res.rows > RESULT_ROWS - 1 then
      tail = tail .. ("　… 共 %d 行，仅显示前 %d 行"):format(#res.rows, RESULT_ROWS - 1)
    end
    -- compact=true：有表格时把提示收成表格下方一行，避免压住表头
    hint(tail, true)
  else
    clearGrid("rt", TABLE_COLS, RESULT_ROWS)
    hint(Session.panel(out), false)
  end

  -- 进度更新
  setText("进度", Session.header(S).progress)
end


--[[ 调试入口：直接执行一条 SQL 并显示结果 ]]
function RunSql(sql)
  if not uiReady then return "not ready" end
  if not sql or sql == "" then return "empty" end
  local out = Session.run(S, tostring(sql))
  applyResult(out)
  return "ok"
end

local function onRun()
  if not uiReady then return end
  local sql = readSql()
  if sql == "" then
    setText("结果标题", "自测运行 · 不计分")
    setText("结果摘要", "")
    clearGrid("rt", TABLE_COLS, RESULT_ROWS)
    hint("先在输入框里写一条 SQL。", false)
    return
  end
  local out = Session.run(S, sql)
  applyResult(out)
end

local function onReveal()
  if not uiReady then return end
  local out = Session.reveal(S)
  applyResult(out)
end

local function onClear()
  if not uiReady then return end
  clearInput()
  clearGrid("rt", TABLE_COLS, RESULT_ROWS)
  hint("输入框已清空。", false)
end

local function onNext()
  if not uiReady then return end
  Session.next(S)
  renderQuestion()
end

local function onPrev()
  if not uiReady then return end
  Session.prev(S)
  renderQuestion()
end

-- 目录浮层开关
local function setCatalogVisible(v)
  local cat = find("目录浮层")
  if not cat then
    printerr("[委托簿] 找不到目录浮层")
    return
  end
  catVisible = v and true or false
  -- 必须用 SetActive：停用时控件不接收任何事件；
  -- 只用 visible 在模拟器里挡不住点击。
  pcall(function() cat:SetActive(catVisible) end)
  pcall(function() cat.visible = catVisible end)
end

-- 刷新目录里 42 个关卡按钮：已通过用绿底，当前关用金边
local C_OKBG   = Color(36, 78, 56, 255)
local C_CURBG  = Color(80, 66, 30, 255)
local C_BTNKEY = Color(36, 59, 87, 255)

local function refreshCatalogButtonsImpl()
  local p = Session.progress(S)
  setText("目录标题", ("委托目录　已通过 %d / %d　%s"):format(
    p.passedCount, p.total, p.title))

  for i = 1, 42 do
    local b = find(("关卡_%02d"):format(i))
    if b then
      local qid = Questions.order[i]
      local mark = S.passed[qid] and "√ " or ""
      local label = ("%s第%d关"):format(mark, i)

      pcall(function()
        local kids = b:GetChildren()
        for _, k in ipairs(kids) do
          local nm = tostring(k.name or "")
          if nm:find("文字") then
            k.text = label
          elseif nm:find("_底") then
            if S.passed[qid] then
              k.imageColor = C_OKBG
            elseif i == S.index then
              k.imageColor = C_CURBG
            else
              k.imageColor = C_BTNKEY
            end
          end
        end
      end)
    end
  end
end

refreshCatalogButtons = refreshCatalogButtonsImpl

-- ============================================================
-- Tab 切换：左栏「知识点 / 任务」，右栏「数据表 / 结果」
-- 内容区只有 268px，四块内容放不下，用 Tab 共享同一块区域
-- ============================================================
local activeLeftTab = "kp"      -- "kp" | "task"
local activeRightTab = "table"  -- "table" | "result"

-- 设置控件显示/隐藏（visible + SetActive 双保险）
local function showCtrl(name, on)
  local c = find(name)
  if not c then return end
  pcall(function() c.visible = on end)
  pcall(function() c:SetActive(on) end)
end

-- 刷新 Tab 按钮外观：选中=深蓝底金字，未选=暗底灰字
local function paintTab(name, on)
  local b = find(name)
  if not b then return end
  pcall(function()
    local kids = b:GetChildren()
    for _, k in ipairs(kids) do
      local nm = tostring(k.name or "")
      if nm:find("_底") then
        k.imageColor = on and C_BTNDARK or C_BTNKEY
      elseif nm:find("_文字") then
        k.fontColor = on and C_GOLD2 or C_DIM
      end
    end
  end)
end

applyTabs = function()
  showCtrl("知识点卡", activeLeftTab == "kp")
  showCtrl("任务区", activeLeftTab == "task")
  paintTab("Tab知识", activeLeftTab == "kp")
  paintTab("Tab任务", activeLeftTab == "task")

  showCtrl("数据表区", activeRightTab == "table")
  showCtrl("结果区", activeRightTab == "result")
  paintTab("Tab数据表", activeRightTab == "table")
  paintTab("Tab结果", activeRightTab == "result")
end

switchLeftTab = function(which)
  activeLeftTab = which
  applyTabs()
end

switchRightTab = function(which)
  activeRightTab = which
  applyTabs()
end

local function onCatalog()
  local willShow = not catVisible
  setCatalogVisible(willShow)
  if willShow then refreshCatalogButtons() end
end

-- 跳到第 i 题
local function gotoLevel(i)
  if Session.goTo(S, i) then
    setCatalogVisible(false)
    renderQuestion()
  end
end

-- ============================================================
-- 输入：光标位置编辑（屏幕键盘插入 / 退格 / 删右 / 左右移 / 全清）
-- ============================================================
--[[
  cursorPos 是**UTF-8 字节偏移**，0 表示在最前，nil/超出则视为末尾。
  每次编辑都重新渲染输入框，把光标字符 ▏ 画在当前位置。
]]

--[[
  光标工具：把 UTF-8 字符串当作「字符序列」处理。
  charStarts 返回每个字符的 1-based 起始字节位置。
  合法光标偏移集合 = {0} ∪ {每个字符起始位置 - 1} ∪ {#s}
]]
local function charStarts(s)
  local st = {}
  local i = 1
  while i <= #s do
    st[#st + 1] = i
    local byte = s:byte(i)
    local step = 1
    if byte >= 0xF0 then step = 4
    elseif byte >= 0xE0 then step = 3
    elseif byte >= 0xC0 then step = 2 end
    i = i + step
  end
  return st
end

-- 把任意偏移吸附到最近的合法光标位置（向前吸附）
local function clampCursor(s, pos)
  if pos == nil or pos <= 0 then return 0 end
  if pos >= #s then return #s end
  local st = charStarts(s)
  local best = 0
  for _, start in ipairs(st) do
    if start - 1 <= pos then best = start - 1 else break end
  end
  return best
end

-- 光标左移一位：返回前一个合法偏移
local function prevCursor(s, pos)
  pos = clampCursor(s, pos)
  if pos <= 0 then return 0 end
  local st = charStarts(s)
  local best = 0
  for _, start in ipairs(st) do
    if start - 1 < pos then best = start - 1 else break end
  end
  return best
end

-- 光标右移一位：返回后一个合法偏移
local function nextCursor(s, pos)
  pos = clampCursor(s, pos)
  if pos >= #s then return #s end
  local st = charStarts(s)
  for _, start in ipairs(st) do
    if start - 1 > pos then return start - 1 end
  end
  return #s
end

-- 当前字符的字节长度（从 pos 开始的字符）
local function charLenAt(s, pos)
  local i = pos + 1
  local byte = s:byte(i)
  if not byte then return 0 end
  if byte >= 0xF0 then return 4
  elseif byte >= 0xE0 then return 3
  elseif byte >= 0xC0 then return 2 end
  return 1
end

-- 把带光标的文本写进输入框
renderInput = function()
  local inp = find("SQL输入框")
  if not inp then return end
  local raw = S.sqlBuffer or ""
  local pos = clampCursor(raw, cursorPos)
  cursorPos = pos
  local before = raw:sub(1, pos)
  local after = raw:sub(pos + 1)
  inp.text = before .. CURSOR_CHAR .. after

  -- 光标位置提示：第 N 个字符 / 共 M 个
  local nBefore = #charStarts(before)
  local nTotal = #charStarts(raw)
  setText("光标提示", ("光标：第 %d / %d 字符　左/右 移光标　退格删左　删右删右"):format(
    nBefore + 1, nTotal + 1))
end

-- 在光标处插入文本
insertText = function(s)
  s = tostring(s or "")
  local raw = S.sqlBuffer or ""
  local pos = clampCursor(raw, cursorPos)
  S.sqlBuffer = raw:sub(1, pos) .. s .. raw:sub(pos + 1)
  cursorPos = pos + #s
  renderInput()
end

-- 退格：删除光标左侧一个字符
backspace = function()
  local raw = S.sqlBuffer or ""
  local pos = clampCursor(raw, cursorPos)
  if pos <= 0 then return end
  local prev = prevCursor(raw, pos)
  S.sqlBuffer = raw:sub(1, prev) .. raw:sub(pos + 1)
  cursorPos = prev
  renderInput()
end

-- 删右：删除光标右侧一个字符
deleteForward = function()
  local raw = S.sqlBuffer or ""
  local pos = clampCursor(raw, cursorPos)
  if pos >= #raw then return end
  local step = charLenAt(raw, pos)
  S.sqlBuffer = raw:sub(1, pos) .. raw:sub(pos + step + 1)
  cursorPos = pos
  renderInput()
end

-- 光标左移一格
cursorLeft = function()
  local raw = S.sqlBuffer or ""
  cursorPos = prevCursor(raw, cursorPos)
  renderInput()
end

-- 光标右移一格
cursorRight = function()
  local raw = S.sqlBuffer or ""
  cursorPos = nextCursor(raw, cursorPos)
  renderInput()
end

clearInput = function()
  S.sqlBuffer = ""
  cursorPos = 0
  renderInput()
end

-- 插入本题骨架
insertSkeleton = function()
  local q = Session.current(S)
  if not q then return end
  S.sqlBuffer = q.skeleton or "SELECT "
  cursorPos = #S.sqlBuffer
  renderInput()
end

-- ============================================================
-- 存档：自定义变量
-- ============================================================
--[[
  进度上报。

  官方客户端 Lua 只提供「读」全局自定义变量：
    game.GetGlobalCustomVariableValue(entityType, name)
  没有 SetGlobalCustomVariableValue（见《客户端控件API文档》第 6 节）。
  客户端想改全局自定义变量，只能发服务器信号，由服务端节点图写入。

  所以这里发信号 SIGNAL_SAVE，参数为整段存档字符串；
  服务端节点图需要监听同名信号，并把参数写进 PlayerSelf 的 SqlLedger_Save。
  服务端没接这个信号时，本函数安全地什么都不做（pcall 兜底），
  不会影响试玩，也不会让脚本报错中断。
]]
local function saveProgress()
  if not S then return end
  local data = Session.export(S)
  -- 把布尔表转成字符串列表，便于自定义变量存储
  local passed, revealed = {}, {}
  for qid, v in pairs(data.passed) do if v then passed[#passed + 1] = qid end end
  for qid, v in pairs(data.revealed) do if v then revealed[#revealed + 1] = qid end end
  table.sort(passed)
  table.sort(revealed)

  local payload = table.concat({
    tostring(data.index or 1),
    table.concat(passed, ","),
    table.concat(revealed, ","),
  }, "|")

  if _G.__SQLLEDGER_HOOKS and _G.__SQLLEDGER_HOOKS.SaveProgress then
    pcall(_G.__SQLLEDGER_HOOKS.SaveProgress, payload)
  end
  if game and game.ServerSignal then
    pcall(function()
      local sig = game.ServerSignal(SIGNAL_SAVE)
      sig:AddString(payload)
      sig:SendSignal()
    end)
  end
  return payload
end

local function loadProgress()
  if not (game.GetGlobalCustomVariableValue) then return nil end
  local ok, raw = pcall(game.GetGlobalCustomVariableValue,
    Enum.CustomVariableEntityType.PlayerSelf, VAR_SAVE)
  if not ok or type(raw) ~= "string" or raw == "" then return nil end

  local parts = {}
  for seg in (raw .. "|"):gmatch("([^|]*)|") do parts[#parts + 1] = seg end

  local save = { index = tonumber(parts[1]) or 1, passed = {}, revealed = {} }
  for qid in (parts[2] or ""):gmatch("[^,]+") do save.passed[qid] = true end
  for qid in (parts[3] or ""):gmatch("[^,]+") do save.revealed[qid] = true end
  if _G.__SQLLEDGER_HOOKS and _G.__SQLLEDGER_HOOKS.TryReload then
    pcall(_G.__SQLLEDGER_HOOKS.TryReload, save)
  end
  return save
end

-- ============================================================
-- 按钮绑定
-- ============================================================
local function bindButton(controlName, fn)
  local c = find(controlName)
  if not c then
    printerr("[委托簿] 找不到按钮：" .. controlName)
    return false
  end

  local wrapped = function()
    local ok, err = pcall(fn)
    if not ok then
      printerr("[委托簿] 按钮 " .. controlName .. " 出错：" .. tostring(err))
    end
  end

  -- 同时登记到手动命中表（模拟器 paint 为空时的兜底）
  if registerClick then registerClick(controlName, wrapped) end

  -- 官方接口：ClientUIPresetButtonControl:AddCursorEventListener(eventType, callback)
  -- 枚举名可能是 CursorClick / Click / 数值，逐个尝试
  local candidates = {}
  if Enum.CursorEventType then
    for _, key in ipairs({ "CursorClick", "Click", "CursorUp", "Up" }) do
      if Enum.CursorEventType[key] ~= nil then
        candidates[#candidates + 1] = Enum.CursorEventType[key]
      end
    end
  end
  candidates[#candidates + 1] = 3
  candidates[#candidates + 1] = 1
  candidates[#candidates + 1] = 2

  local tried = {}
  for _, evt in ipairs(candidates) do
    local tag = tostring(evt)
    if not tried[tag] then
      tried[tag] = true
      local ok = pcall(c.AddCursorEventListener, c, evt, wrapped)
      if ok then
        return true
      end
    end
  end

  -- 退路：元表原型
  local mt = getmetatable(c)
  local proto = type(mt) == "table" and mt.__index
  if type(proto) == "table" and type(proto.AddCursorEventListener) == "function" then
    for _, evt in ipairs(candidates) do
      local ok = pcall(proto.AddCursorEventListener, c, evt, wrapped)
      if ok then
        return true
      end
    end
  end

  printerr("[委托簿] 无法绑定按钮事件：" .. controlName)
  return false
end

-- 屏幕键盘映射：控件名 -> 插入文本
local KEY_MAP = {}

-- 26 字母（大小写由 upperCase 决定，Aa 键切换）
for c in ("ABCDEFGHIJKLMNOPQRSTUVWXYZ"):gmatch(".") do
  KEY_MAP["键_" .. c] = c   -- 特殊值：插入时按 upperCase 转大小写
end
-- 数字与符号（不随大小写变化）
local SYMBOLS = { "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
                  "'", "(", ")", ",", "=", ">", "<", "*", ";", ".", "-", "_", "/", "%" }
for _, s in ipairs(SYMBOLS) do
  KEY_MAP["键_" .. s] = s
end
KEY_MAP["键_空格"] = " "
-- 关键字（带前后空格，方便直接拼）
local WORDS = {
  "SELECT", "FROM", "WHERE", "AND", "OR", "NOT", "IN", "IS NULL",
  "LIKE", "BETWEEN", "DISTINCT",
  "ORDER BY", "GROUP BY", "HAVING", "JOIN", "LEFT JOIN", "ON", "AS",
  "LIMIT", "COUNT(*)", "ASC", "DESC",
}
for _, w in ipairs(WORDS) do
  KEY_MAP["键_" .. w] = " " .. w .. " "
end
-- 编辑键与开关单独处理（值为 false 表示不是纯文本插入）
KEY_MAP["键_退格"] = false
KEY_MAP["键_删右"] = false
KEY_MAP["键_全清"] = false
KEY_MAP["键_Aa"] = false
KEY_MAP["键_左"] = false
KEY_MAP["键_右"] = false

-- 切换大小写：同时改按键标签
toggleCase = function()
  upperCase = not upperCase
  for c in ("ABCDEFGHIJKLMNOPQRSTUVWXYZ"):gmatch(".") do
    local b = find("键_" .. c)
    if b then
      local lb = find("键_" .. c .. "_文字")
      if lb then lb.text = upperCase and c or c:lower() end
    end
  end
  setText("结果摘要", upperCase and "大写模式 ABC" or "小写模式 abc")
end

local function bindAll()
  local n = 0

  if bindButton("自测运行", onRun) then n = n + 1 end
  if bindButton("提交判题", function()
    local sql = readSql()
    if sql == "" then
      setText("结果标题", "提交判题")
      clearGrid("rt", TABLE_COLS, RESULT_ROWS)
      hint("先在输入框里写一条 SQL。", false)
      return
    end
    local out = Session.submit(S, sql)
    applyResult(out)
    saveProgress()
  end) then n = n + 1 end
  if bindButton("看参考答案", onReveal) then n = n + 1 end
  if bindButton("下一关按钮", onNext) then n = n + 1 end
  if bindButton("目录按钮", onCatalog) then n = n + 1 end
  if bindButton("目录关闭", function() setCatalogVisible(false) end) then n = n + 1 end
  if bindButton("插入骨架", insertSkeleton) then n = n + 1 end
  -- Tab 切换
  if bindButton("Tab知识", function() switchLeftTab("kp") end) then n = n + 1 end
  if bindButton("Tab任务", function() switchLeftTab("task") end) then n = n + 1 end
  if bindButton("Tab数据表", function() switchRightTab("table") end) then n = n + 1 end
  if bindButton("Tab结果", function() switchRightTab("result") end) then n = n + 1 end

  -- 词块：点一下插入「'值'」（含引号），解决千星无法输入汉字
  local CHIPS = {
    "蒙德", "璃月", "稻妻",
    "male", "female",
    "25岁以下", "25岁及以上",
    "少年", "青年", "资深", "未知",
    "%月%",
    "2026-08-01", "2026-09-01",
  }
  for _, v in ipairs(CHIPS) do
    local val = v
    if bindButton("词块_" .. v, function() insertText("'" .. val .. "'") end) then
      n = n + 1
    end
  end

  -- 屏幕键盘
  local miss = {}
  for cname, text in pairs(KEY_MAP) do
    local fn
    if text == false then
      if cname == "键_退格" then
        fn = backspace
      elseif cname == "键_删右" then
        fn = deleteForward
      elseif cname == "键_左" then
        fn = cursorLeft
      elseif cname == "键_右" then
        fn = cursorRight
      elseif cname == "键_Aa" then
        fn = toggleCase
      else
        fn = clearInput
      end
    else
      -- 字母键：按当前大小写模式转换（其余字符 tostring 后不变）
      local raw = text
      fn = function()
        if #raw == 1 and raw:match("%a") then
          insertText(upperCase and raw:upper() or raw:lower())
        else
          insertText(raw)
        end
      end
    end
    if bindButton(cname, fn) then
      n = n + 1
    else
      miss[#miss + 1] = cname
    end
  end

  -- 42 个关卡按钮
  for i = 1, 42 do
    local idx = i
    if bindButton(("关卡_%02d"):format(i), function() gotoLevel(idx) end) then
      n = n + 1
    end
  end

  if #miss > 0 then
    printerr(("[委托簿] 未绑定的键 %d 个：%s"):format(#miss, table.concat(miss, ",")))
  end
  print(("[委托簿] 已绑定 %d 个按钮"):format(n))

  -- 兜底：容器级手动命中（模拟器 paint 为空时按钮点不到）
  setupManualClick()
end

--[[
  兜底方案：模拟器 paint 为空时射线检测不可用，按钮点不到。
  这里改用「容器级光标事件 + 手动命中测试」：
  在舞台根容器上注册 CursorDown，自己算点到了哪个按钮。
]]
local clickHandlers = {}   -- name -> callback

registerClick = function(name, fn)
  clickHandlers[name] = fn
end

-- 递归收集所有按钮的屏幕矩形
local function collectRects(root)
  local rects = {}
  local function walk(n, ox, oy)
    local nm = nil
    pcall(function() nm = n.name end)
    local ax, ay = 0, 0
    local okP, px, py = pcall(function() return n.anchoredPositionX, n.anchoredPositionY end)
    if okP and px then ax, ay = px, py end
    local okS, sx, sy = pcall(function() return n.sizeDeltaX, n.sizeDeltaY end)
    local w = (okS and sx) or 0
    local h = (okS and sy) or 0

    local cx, cy = ox + ax, oy + ay

    if nm and clickHandlers[nm] then
      rects[#rects + 1] = {
        name = nm, cx = cx, cy = cy, w = w, h = h,
      }
    end
    local okC, kids = pcall(function() return n:GetChildren() end)
    if okC and type(kids) == "table" then
      for _, ch in ipairs(kids) do walk(ch, cx, cy) end
    end
  end
  walk(root, 0, 0)
  return rects
end

local function hitTest(px, py)
  local root = findRoot()
  if not root then return nil end
  local rects = collectRects(root)
  for _, r in ipairs(rects) do
    if math.abs(px - r.cx) <= r.w / 2 and math.abs(py - r.cy) <= r.h / 2 then
      return r.name
    end
  end
  return nil
end

setupManualClick = function()
  local root = findRoot()
  if not root then
    printerr("[委托簿] 无法设置手动点击：找不到根")
    return
  end

  -- 容器没有 AddCursorEventListener，改用按键事件：
  -- 官方 ClientUIBaseControl 支持 AddKeyEventListener
  if type(root.AddKeyEventListener) ~= "function" then
    printerr("[委托簿] 根控件不支持 AddKeyEventListener，跳过手动命中")
    return
  end

  -- 用一个「焦点索引」在按钮间移动，回车触发
  local focusList = {}
  for name in pairs(clickHandlers) do focusList[#focusList + 1] = name end
  table.sort(focusList)
  local focusIdx = 1

  local function moveFocus(step)
    focusIdx = focusIdx + step
    if focusIdx < 1 then focusIdx = #focusList end
    if focusIdx > #focusList then focusIdx = 1 end
    local name = focusList[focusIdx]
    setText("结果摘要", "焦点：" .. name)
    print("[委托簿] 焦点移到：" .. name)
  end

  local KE = Enum.KeyEventType
  local pairs_ = {
    { KE and KE.KeyboardCraftspersonKey36Down, -1 },  -- ↑
    { KE and KE.KeyboardCraftspersonKey37Down, 1 },   -- ↓
    { KE and KE.KeyboardCraftspersonKey38Down, -1 },  -- ←
    { KE and KE.KeyboardCraftspersonKey39Down, 1 },   -- →
  }

  local bound = 0
  for _, p in ipairs(pairs_) do
    if p[1] then
      local ok = pcall(root.AddKeyEventListener, root, p[1], function()
        moveFocus(p[2])
        return true
      end)
      if ok then bound = bound + 1 end
    end
  end

  -- 回车 / 空格 触发当前焦点
  for _, key in ipairs({ KE and KE.KeyboardCraftspersonKey42Down,  -- Backspace
                          KE and KE.KeyboardCraftspersonKey40Down }) do
    if key then
      local ok = pcall(root.AddKeyEventListener, root, key, function()
        local name = focusList[focusIdx]
        if name and clickHandlers[name] then
          pcall(clickHandlers[name])
          return true
        end
        return false
      end)
      if ok then bound = bound + 1 end
    end
  end

  if bound > 0 then
    print(("[委托簿] 已启用键盘导航（绑定 %d 个按键），焦点起点：%s")
      :format(bound, focusList[1] or "无"))
  else
    printerr("[委托簿] 键盘导航绑定失败")
  end
end
function DebugClick(controlName)
  local c = find(controlName)
  if not c then
    printerr("[委托簿] DebugClick 找不到：" .. tostring(controlName))
    return false
  end
  -- 优先用官方模拟点击
  if type(c.SimulateCursorClick) == "function" then
    local ok = pcall(c.SimulateCursorClick, c)
    if ok then
      print("[委托簿] DebugClick 已模拟点击：" .. controlName)
      return true
    end
  end
  printerr("[委托簿] DebugClick 失败：" .. controlName)
  return false
end

--[[ 调试：把输入框内容回显到结果区，验证键盘输入链路 ]]
function DebugShowInput()
  local t = readSql()
  setText("结果标题", "调试 · 输入框内容")
  setText("结果摘要", ("%d 字符"):format(#t))
  setText("结果提示", t == "" and "（空）" or t)
  print("[委托簿] 输入框内容：" .. t)
  return t
end

-- ============================================================
-- 生命周期
-- ============================================================
function OnInit()
  print("[委托簿] OnInit")

  -- 尽早实例化，确保 OnStart 能拿到控件
  ensureInstantiated()

  if not Session then
    printerr("[委托簿] session 模块加载失败，请检查脚本映射路径")
    return
  end
  if not Questions then
    printerr("[委托簿] questions 模块加载失败")
    return
  end
  if not DataTables then
    printerr("[委托簿] data_tables 模块加载失败")
    return
  end

  local save = loadProgress()
  S = Session.load(save)
  -- 输入缓冲区与光标（进入游戏时为空）
  S.sqlBuffer = ""
  cursorPos = 0
  -- 调试：启动时直接跳到指定题号（0 = 不跳转，正式版保持 0）
  local START_INDEX = 0
  if START_INDEX > 0 and Session.goTo(S, START_INDEX) then
    print(("[委托簿] 调试：已跳到第 %d 题"):format(START_INDEX))
  end
  print(("[委托簿] 会话已建立，共 %d 题，当前第 %d 题"):format(Questions.count, S.index))
  if _G.__SQLLEDGER_HOOKS and _G.__SQLLEDGER_HOOKS.RegisterWatch then
    pcall(_G.__SQLLEDGER_HOOKS.RegisterWatch)
  end
end

function OnStart()
  print("[委托簿] OnStart")

  -- 诊断开关：默认关闭，排障时把 DIAG 改成 true 再看日志
  local DIAG = false
  if DIAG then
    local okR, roots = pcall(game.GetClientUIRoots)
    if okR and type(roots) == "table" then
      print(("[委托簿] 诊断：GetClientUIRoots 返回 %d 个根"):format(#roots))
      for i, r in ipairs(roots) do
        local nm = "?"
        pcall(function() nm = tostring(r.name) end)
        local okK, kids = pcall(function() return r:GetChildren() end)
        local kn = (okK and type(kids) == "table") and #kids or -1
        print(("[委托簿] 诊断：根 %d name=%s 子控件=%d"):format(i, nm, kn))
      end
    end
  end

  if not S then return end

  renderQuestion()
  bindAll()
  uiReady = true

  -- 关键：目录浮层必须显式关闭。
  -- 存档里的 visible=false 在模拟器里不足以阻止其子按钮接收点击，
  -- 必须在脚本里同时 SetActive(false)（停用 = 不接收事件）。
  local cat = find("目录浮层")
  if cat then
    pcall(function() cat:SetActive(false) end)
    pcall(function() cat.visible = false end)
    print("[委托簿] 目录浮层已停用")
  else
    printerr("[委托簿] 找不到目录浮层")
  end

  -- 初始化 Tab：左栏默认「知识点」，右栏默认「数据表」
  if applyTabs then
    applyTabs()
    print("[委托簿] Tab 已初始化（知识 / 数据表）")
  end

  -- 字号修正：真机 GIA 把字号写死成 20 号，这里改回设计值
  applyFontSizes()

  -- 启动自检：跑一遍 Q001 的参考答案，确认引擎可用（轻量，不遍历全部题目）
  local ok, r = pcall(function()
    return Engine.run("SELECT * FROM adventurer", DataTables.byName)
  end)
  if ok and r and r.ok then
    print(("[委托簿] 引擎自检通过：%d 列 x %d 行"):format(#r.cols, #r.rows))
  else
    printerr("[委托簿] 引擎自检失败：" .. tostring(r and r.msg or r))
  end

  pokeRender()
  if _G.__SQLLEDGER_HOOKS and _G.__SQLLEDGER_HOOKS.WarmTick then
    pcall(_G.__SQLLEDGER_HOOKS.WarmTick)
  end
end

function OnEnable()
  print("[委托簿] OnEnable")
end

function OnDisable()
  print("[委托簿] OnDisable")
  saveProgress()
end

function OnDestroy()
  print("[委托簿] OnDestroy")
  saveProgress()
end
