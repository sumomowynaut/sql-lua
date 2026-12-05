MODS["sql_judge"] = (function()
local _M = {}
local D = myRequire("data_tables")

-- ============================================================
-- 结果集判题器（独立模块）
--
-- 与 sql_engine 分离：引擎负责「把 SQL 跑出结果」，判题器负责「两份结果集是否等价」。
-- 任何做 SQL 教学 / 在线判题 / 面试题的产品都可以只拿这一个模块，不需要执行引擎。
--
-- 判等口径：
--   · 列名大小写不敏感
--   · 数值与「纯数字字符串」按数值比（MySQL 语义，容忍 3.5 与 "3.50"）
--   · NULL 只与 NULL 相等
--   · ordered=false 时忽略行序（多集比较），ordered=true 时逐行比对
-- ============================================================

local M = {}

local NULL = D.NULL

-- 单元格相等：数值按数值比，NULL 只与 NULL 相等，文本逐字
local function cellEq(a, b)
  local aIsNull = (a == NULL or a == nil)
  local bIsNull = (b == NULL or b == nil)
  if aIsNull or bIsNull then return aIsNull and bIsNull end
  if type(a) == "number" and type(b) == "number" then return a == b end
  -- 数字与数字字符串：按数值比（MySQL 语义，且容忍 3.5 与 "3.50"）
  local na, nb = tonumber(a), tonumber(b)
  if type(a) ~= "table" and type(b) ~= "table" and na and nb then
    return na == nb
  end
  return tostring(a) == tostring(b)
end

M.cellEq = cellEq

-- 数值规范化：让 23、23.0、23.00 生成同一个签名。
-- 不能直接用 tostring：Lua 的 23.0 会打印成 "23.0"，与整数 23 的 "23" 不同，
-- 导致无序判题把「数值相等」的两行判成不同（曾让 ROUND(AVG(...),1) 的正确结果判错）。
local function numKey(v)
  if v == math.floor(v) and math.abs(v) < 1e15 then
    return string.format("%d", v)
  end
  -- 浮点：统一到 15 位有效数字，抹掉 20.600000000000001 这类表示误差
  return string.format("%.15g", v)
end

M.numKey = numKey

-- 行签名：用于无序比较与去重。
--
-- 必须与 cellEq 的口径一致：cellEq 认为 3 == "3"（MySQL 语义），
-- 签名就不能靠类型前缀把它们区分开，否则「有序判对、无序判错」。
-- 规则：能转成数字的一律按数值规范化（与 cellEq 的 tonumber 分支对齐），
-- 其余按原文；NULL 单独标记。
local function rowSig(row)
  local parts = {}
  for i, v in ipairs(row) do
    if v == NULL or v == nil then
      parts[i] = "\0NULL"
    elseif type(v) == "number" then
      parts[i] = "\0N" .. numKey(v)
    elseif type(v) == "string" then
      local n = tonumber(v)
      if n then
        parts[i] = "\0N" .. numKey(n)
      else
        parts[i] = "\0S" .. v
      end
    else
      parts[i] = "\0S" .. tostring(v)
    end
  end
  return table.concat(parts, "\2")
end

M.rowSig = rowSig

-- 把单元格显示成玩家能读的样子
local function show(v)
  if v == NULL or v == nil then return "NULL" end
  if type(v) == "number" then
    if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
    return tostring(v)
  end
  return tostring(v)
end

M.show = show

--[[
  judge(got, expected, ordered)
    got      : { ok=true, cols, rows }
    expected : { cols, rows }
    ordered  : boolean  是否按行序比较
  返回 ok:boolean, diff:string
]]
function M.judge(got, expected, ordered)
  -- 输入防护（审查报告 A10）
  if type(got) ~= "table" or got.ok ~= true then
    return false, "查询没有成功运行，无法比对结果"
  end
  if type(got.cols) ~= "table" or type(got.rows) ~= "table" then
    return false, "结果格式异常，无法比对"
  end
  if type(expected) ~= "table" or type(expected.cols) ~= "table" or type(expected.rows) ~= "table" then
    return false, "本题缺少判定基准"
  end

  -- 1 列数
  if #got.cols ~= #expected.cols then
    return false, ("列数不对：期望 %d 列，你的查询返回了 %d 列")
      :format(#expected.cols, #got.cols)
  end

  -- 2 列名与顺序（大小写不敏感）
  for i = 1, #expected.cols do
    local gc = tostring(got.cols[i] or "")
    local ec = tostring(expected.cols[i] or "")
    if gc:lower() ~= ec:lower() then
      return false, ("第 %d 列不对：应该是 %s，你返回的是 %s"):format(i, ec, gc)
    end
  end

  -- 3 行数
  if #got.rows ~= #expected.rows then
    return false, ("行数不对：期望 %d 行，你的查询返回了 %d 行")
      :format(#expected.rows, #got.rows)
  end

  -- 4 内容
  if ordered then
    for r = 1, #expected.rows do
      for c = 1, #expected.cols do
        local gv = got.rows[r] and got.rows[r][c]
        local ev = expected.rows[r] and expected.rows[r][c]
        if not cellEq(gv, ev) then
          return false, ("第 %d 行第 %d 列不对：应该是 %s，你的是 %s")
            :format(r, c, show(ev), show(gv))
        end
      end
    end
  else
    local a, b = {}, {}
    for r = 1, #expected.rows do
      a[r] = rowSig(got.rows[r])
      b[r] = rowSig(expected.rows[r])
    end
    table.sort(a)
    table.sort(b)
    for r = 1, #b do
      if a[r] ~= b[r] then
        return false, "结果里有对不上的行（顺序不影响判定）"
      end
    end
  end

  return true, "结果集完全一致"
end

-- 结果集签名：用于服务端复判 / 缓存判题结果（可选）
function M.signature(res)
  if type(res) ~= "table" or res.ok ~= true then return nil end
  local parts = {}
  for i, c in ipairs(res.cols) do parts[i] = tostring(c):lower() end
  local head = table.concat(parts, "|")
  local body = {}
  for i, r in ipairs(res.rows) do body[i] = rowSig(r) end
  table.sort(body)
  return head .. "#" .. table.concat(body, ";")
end

return M

end)()
