MODS["sql_exec"] = (function()
local _M = {}
local M = {}

-- 由 sql_engine 注入
local NULL
local MAX_STEPS = 200000

function M.init(env)
  NULL = env.NULL
end

-- 注意：这里只返回错误表本身（不再返回 nil, err 两个值），
-- 否则 `return nil, fail(...)` 会展开成 `nil, nil, err`，
-- 让调用方的 err 变成 nil、cols 位置拿到错误表。
local function fail(code, msg, pos, hint)
  return { ok = false, code = code, msg = msg, pos = pos, hint = hint }
end

-- ============================================================
-- 值工具
-- ============================================================

local function isNull(v) return v == NULL end

local function isNum(v) return type(v) == "number" end

-- 转成可比较/可显示的字符串（NULL -> nil）
local function toStr(v)
  if v == NULL then return nil end
  if type(v) == "number" then
    -- 整数不带小数点，小数保留原样
    if v == math.floor(v) and math.abs(v) < 1e15 then
      return string.format("%d", v)
    end
    return tostring(v)
  end
  if type(v) == "boolean" then return v and "1" or "0" end
  return tostring(v)
end

M.toStr = toStr

-- 值签名：用于去重与集合比较（带类型，避免 3 与 "3" 混同）
local function sig(v)
  if v == NULL then return "\0NULL" end
  if type(v) == "number" then return "\0N" .. tostring(v) end
  if type(v) == "boolean" then return "\0B" .. tostring(v) end
  return "\0S" .. tostring(v)
end

M.sig = sig

-- 数值化：字符串数字转数字（MySQL 隐式转换）
local function toNum(v)
  if type(v) == "number" then return v end
  if type(v) == "string" then
    local n = tonumber(v)
    if n then return n end
  end
  return nil
end

-- 比较：返回 -1/0/1，NULL 参与时返回 nil
local function cmp(a, b)
  if a == NULL or b == NULL then return nil end
  local na, nb = toNum(a), toNum(b)
  -- 两边都能当数字时按数值比（MySQL 行为）
  if na and nb and (isNum(a) or isNum(b)) then
    if na < nb then return -1 elseif na > nb then return 1 else return 0 end
  end
  local sa, sb = tostring(a), tostring(b)
  if sa < sb then return -1 elseif sa > sb then return 1 else return 0 end
end

-- 排序比较：ASC 时 NULL 在前，DESC 时 NULL 在后
local function lessForSort(a, b, dir)
  if a == NULL and b == NULL then return false end
  if a == NULL then return dir ~= "DESC" end
  if b == NULL then return dir == "DESC" end
  local c = cmp(a, b)
  if c == nil then return false end
  if dir == "DESC" then return c > 0 else return c < 0 end
end

-- 真值判定：只有 true 算真；NULL 与 false 都不算
local function truthy(v)
  if v == NULL or v == nil then return false end
  if type(v) == "boolean" then return v end
  if type(v) == "number" then return v ~= 0 end
  if type(v) == "string" then return v ~= "" end
  return false
end

-- ============================================================
-- LIKE 与 REGEXP
-- ============================================================

-- SQL LIKE -> Lua pattern
local function likeToLua(pat)
  local out = { "^" }
  local i = 1
  while i <= #pat do
    local c = pat:sub(i, i)
    if c == "%" then
      out[#out + 1] = ".*"
    elseif c == "_" then
      out[#out + 1] = "."
    elseif c:match("[%^%$%(%)%%%.%[%]%*%+%-%?]") then
      out[#out + 1] = "%" .. c
    else
      out[#out + 1] = c
    end
    i = i + 1
  end
  out[#out + 1] = "$"
  return table.concat(out)
end

--[[
  按顶层 | 拆分交替分支（跳过 [..] 字符类与 \ 转义）。
  返回 分支数组；遇到括号分组返回 nil（本引擎不支持分组，见下）。
  Lua pattern 没有 | 交替，只能在调用层拆成多个 pattern 分别匹配。
]]
local function regexpSplitBranches(pat)
  local parts, buf = {}, {}
  local i, n = 1, #pat
  while i <= n do
    local c = pat:sub(i, i)
    if c == "\\" then
      buf[#buf + 1] = c
      if i + 1 <= n then buf[#buf + 1] = pat:sub(i + 1, i + 1) end
      i = i + 2
    elseif c == "[" then
      local j = i + 1
      if pat:sub(j, j) == "^" then j = j + 1 end
      if pat:sub(j, j) == "]" then j = j + 1 end
      while j <= n and pat:sub(j, j) ~= "]" do
        if pat:sub(j, j) == "\\" then j = j + 1 end
        j = j + 1
      end
      if j > n then return nil, "字符类没有闭合的 ]" end
      buf[#buf + 1] = pat:sub(i, j)
      i = j + 1
    elseif c == "(" or c == ")" then
      -- 当前 regexpToLua 把括号当字面量转义，而 MySQL 里是分组。
      -- 与其静默给出不同结果，不如明确拒绝。
      return nil, "不支持正则分组（括号）；需要「或」请直接在顶层用 |"
    elseif c == "|" then
      parts[#parts + 1] = table.concat(buf)
      buf = {}
      i = i + 1
    else
      buf[#buf + 1] = c
      i = i + 1
    end
  end
  parts[#parts + 1] = table.concat(buf)
  return parts
end

--[[
  MySQL REGEXP 的极小子集 -> Lua pattern。
  卷一只有 Q019 用到：
    '^[1-9][0-9]{2}-?[0-9]{3}-?[0-9]{4}$'
  支持：字符类 [..]（含 a-b 区间）、{n} 量词、? + * 量词、^ $ 锚点、. 通配。
  顶层 | 交替由 regexpSplitBranches 在调用层处理（Lua pattern 无交替）。

  实现要点：Lua 的 pattern 没有 {n} 量词，必须把「原子{3}」展开成「原子原子原子」。
  这一步在生成 pattern 字符串时就完成，不能留给 Lua 解析。
]]
local function regexpToLua(pat)
  local out = {}
  local i = 1
  local n = #pat

  local function readQuant(k)
    if k > n then return nil, k end
    local q = pat:sub(k, k)
    if q == "?" or q == "+" or q == "*" then return q, k + 1 end
    if q == "{" then
      local e = k + 1
      while e <= n and pat:sub(e, e) ~= "}" do e = e + 1 end
      if e <= n then
        local body = pat:sub(k + 1, e - 1)
        -- 只支持 {n} 与 {n,m}
        local lo, hi = body:match("^(%d+),(%d*)$")
        if not lo then lo = body:match("^(%d+)$"); hi = lo end
        if lo then
          return { lo = tonumber(lo), hi = (hi and hi ~= "") and tonumber(hi) or nil },
                 e + 1
        end
      end
    end
    return nil, k
  end

  -- 把一个原子按量词展开后追加到 out
  local function emit(atom, quant)
    if not quant then
      out[#out + 1] = atom
      return
    end
    if quant == "?" or quant == "+" or quant == "*" then
      out[#out + 1] = atom .. quant
      return
    end
    -- {n} / {n,m}
    local lo = quant.lo
    local hi = quant.hi
    for _ = 1, lo do out[#out + 1] = atom end
    if hi and hi > lo then
      for _ = lo + 1, hi do out[#out + 1] = atom .. "?" end
    elseif not hi and lo > 0 then
      -- {n,} 视为至少 n 个，用额外 * 表示
      out[#out + 1] = atom .. "*"
    end
  end

  while i <= n do
    local c = pat:sub(i, i)
    if c == "^" and i == 1 then
      out[#out + 1] = "^"
      i = i + 1
    elseif c == "$" and i == n then
      out[#out + 1] = "$"
      i = i + 1
    elseif c == "[" then
      local j = i + 1
      if pat:sub(j, j) == "^" then j = j + 1 end
      if pat:sub(j, j) == "]" then j = j + 1 end
      while j <= n and pat:sub(j, j) ~= "]" do j = j + 1 end
      if j > n then return nil end
      local inner = pat:sub(i + 1, j - 1)
      local buf = { "[" }
      local k = 1
      while k <= #inner do
        local ch = inner:sub(k, k)
        if ch == "\\" then
          buf[#buf + 1] = "%"
          k = k + 1
          if k <= #inner then buf[#buf + 1] = inner:sub(k, k) end
        elseif ch == "-" then
          buf[#buf + 1] = "-"
        elseif ch:match("[%%%]%[%^]") then
          buf[#buf + 1] = "%" .. ch
        else
          buf[#buf + 1] = ch
        end
        k = k + 1
      end
      buf[#buf + 1] = "]"
      local atom = table.concat(buf)
      local q, nk = readQuant(j + 1)
      emit(atom, q)
      i = nk
    elseif c == "." then
      local q, nk = readQuant(i + 1)
      emit(".", q)
      i = nk
    elseif c == "\\" then
      i = i + 1
      if i <= n then
        local atom = "%" .. pat:sub(i, i)
        local q, nk = readQuant(i + 1)
        emit(atom, q)
        i = nk
      end
    else
      local atom = c
      if atom:match("[%^%$%(%)%%%.%[%]%*%+%-%?]") then atom = "%" .. atom end
      local q, nk = readQuant(i + 1)
      emit(atom, q)
      i = nk
    end
  end
  return table.concat(out)
end
-- ============================================================
-- 日期工具（只支持 'YYYY-MM-DD' 形态）
-- ============================================================

local function parseDate(s)
  if type(s) ~= "string" then return nil end
  local y, m, d = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)")
  if not y then return nil end
  return { y = tonumber(y), m = tonumber(m), d = tonumber(d) }
end

local function daysInMonth(y, m)
  local dm = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
  if m == 2 then
    if (y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0 then return 29 end
  end
  return dm[m]
end

local function fmtDate(t)
  return string.format("%04d-%02d-%02d", t.y, t.m, t.d)
end

local function addDays(t, n)
  local y, m, d = t.y, t.m, t.d + n
  while d > daysInMonth(y, m) do
    d = d - daysInMonth(y, m)
    m = m + 1
    if m > 12 then m = 1; y = y + 1 end
  end
  while d < 1 do
    m = m - 1
    if m < 1 then m = 12; y = y - 1 end
    d = d + daysInMonth(y, m)
  end
  return { y = y, m = m, d = d }
end

-- ============================================================
-- 执行上下文
-- ============================================================

local Exec = {}
Exec.__index = Exec

local function newExec(db)
  return setmetatable({
    db = db,          -- 表名(小写) -> { cols, rows, types, colCn, name, cn }
    steps = 0,
    outer = nil,      -- 相关子查询的外层行环境
    aliasMap = nil,   -- 别名(小写) -> 真实表名
  }, Exec)
end

function Exec:tick(n)
  self.steps = self.steps + (n or 1)
  if self.steps > MAX_STEPS then
    return fail("E006", "这条查询太绕了", nil, "把查询拆简单一点")
  end
  return true
end

-- 编辑距离：给「是不是想写 xxx」的建议
local function editDistance(a, b)
  a, b = a:lower(), b:lower()
  local prev = {}
  for j = 0, #b do prev[j] = j end
  for i = 1, #a do
    local cur = { [0] = i }
    for j = 1, #b do
      local cost = (a:sub(i, i) == b:sub(j, j)) and 0 or 1
      cur[j] = math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
    end
    prev = cur
  end
  return prev[#b]
end

local function suggestName(name, list)
  local best, bd = nil, 999
  for _, v in ipairs(list) do
    local d = editDistance(name, v)
    if d < bd then best, bd = v, d end
  end
  if best and bd <= 3 and best:lower() ~= name:lower() then return best end
  return nil
end

-- 从行环境取列值。env = { row, cols, alias }
local function lookupColumn(env, tableAlias, colName)
  local cn = colName:lower()
  -- 有表限定
  if tableAlias then
    local ta = tableAlias:lower()
    local src = env.sources and env.sources[ta]
    if not src then
      -- 相关子查询：当前层没有这个别名，去外层找
      local oe = env.outer
      while oe do
        local osrc = oe.sources and oe.sources[ta]
        if osrc then
          for i, c in ipairs(osrc.cols) do
            if c:lower() == cn then
              return osrc.row[i], nil, c
            end
          end
          local sg0 = suggestName(colName, osrc.cols)
          return nil, fail("E004",
            "「" .. osrc.name .. "」里没有「" .. colName .. "」这一栏", nil,
            (sg0 and ("是不是想写 " .. sg0 .. "？") or "")
            .. "可用列：" .. table.concat(osrc.cols, "、"))
        end
        oe = oe.outer
      end
      return nil, fail("E004", "没有叫「" .. tableAlias .. "」的表别名",
        nil, "检查 FROM / JOIN 里给表起的别名")
    end
    for i, c in ipairs(src.cols) do
      if c:lower() == cn then
        return src.row[i], nil, c
      end
    end
    local sg = suggestName(colName, src.cols)
    return nil, fail("E004", "「" .. src.name .. "」里没有「" .. colName .. "」这一栏",
      nil,
      (sg and ("是不是想写 " .. sg .. "？") or "")
      .. "可用列：" .. table.concat(src.cols, "、"))
  end

  -- 无表限定：在所有源里找
  local found, foundVal, foundName, dup = nil, nil, nil, false
  local allCols = {}
  for _, src in pairs(env.sources or {}) do
    if src and src.cols then
      for _, c in ipairs(src.cols) do allCols[#allCols + 1] = c end
      for i, c in ipairs(src.cols) do
        if c:lower() == cn then
          if found then dup = true end
          found = true
          foundVal = src.row and src.row[i] or NULL
          foundName = c
        end
      end
    end
  end
  if found and not dup then return foundVal, nil, foundName end
  if dup then
    return nil, fail("E004", "列「" .. colName .. "」在多张表里都有，请写清楚是哪张表的",
      nil, "例如写成 a." .. colName .. " 或 l." .. colName)
  end

  -- 相关子查询：查外层环境
  if env.outer then
    local v, err, nm = lookupColumn(env.outer, nil, colName)
    if not err then return v, nil, nm end
  end

  -- 无表限定时，把涉及的台账名也带上，否则用户不知道是在哪张表里找的
  local sg = suggestName(colName, allCols)
  local names = {}
  for _, src in pairs(env.sources or {}) do
    if src and src.name and not names[src.name] then
      names[#names + 1] = src.name
    end
  end
  table.sort(names)
  local scope = #names > 0 and ("（在 " .. table.concat(names, "、") .. " 里都没找到）") or ""
  return nil, fail("E004", "没有「" .. colName .. "」这一栏" .. scope, nil,
    (sg and ("是不是想写 " .. sg .. "？") or "")
    .. (#allCols > 0 and ("可用列：" .. table.concat(allCols, "、")) or "检查列名拼写"))
end

-- 求值表达式
local evalExpr

-- 检查表达式里是否含窗口函数（窗口函数不允许出现在 WHERE / GROUP BY / HAVING）
local function containsWindow(node)
  if type(node) ~= "table" then return false end
  if node.k == "func" and node.isWindow then return true end
  for _, key in ipairs({ "a", "b", "e", "lo", "hi", "pat", "cond", "val", "els", "base" }) do
    if containsWindow(node[key]) then return true end
  end
  if node.args then
    for _, x in ipairs(node.args) do if containsWindow(x) then return true end end
  end
  if node.whens then
    for _, w in ipairs(node.whens) do
      if containsWindow(w.cond) or containsWindow(w.val) then return true end
    end
  end
  if node.list then
    for _, x in ipairs(node.list) do if containsWindow(x) then return true end end
  end
  return false
end

-- 聚合收集器：递归找出表达式里的聚合函数节点
local function collectAggs(node, out)
  if type(node) ~= "table" then return out end
  if node.k == "func" and node.isAgg then
    out[#out + 1] = node
    return out
  end
  if node.k == "func" and node.isWindow then
    -- 窗口函数不是聚合
    return out
  end
  for _, key in ipairs({ "a", "b", "e", "lo", "hi", "pat", "lhs", "rhs", "cond", "val", "els", "base" }) do
    collectAggs(node[key], out)
  end
  if node.args then
    for _, x in ipairs(node.args) do collectAggs(x, out) end
  end
  if node.whens then
    for _, w in ipairs(node.whens) do
      collectAggs(w.cond, out)
      collectAggs(w.val, out)
    end
  end
  if node.list then
    for _, x in ipairs(node.list) do collectAggs(x, out) end
  end
  return out
end

local function hasAgg(node)
  return #collectAggs(node, {}) > 0
end

M.hasAgg = hasAgg

-- HAVING 里引用 SELECT 别名（MySQL 允许 HAVING c > 1，c 是 COUNT(*) 的别名）：
-- 把裸列名节点替换成别名对应的表达式，再按普通表达式求值。
local function substituteAliases(node, map)
  if type(node) ~= "table" then return node end
  if node.k == "col" and not node.table then
    local hit = map[node.name:lower()]
    if hit then return hit end
    return node
  end
  local copy = {}
  for key, v in pairs(node) do copy[key] = v end
  for _, key in ipairs({ "a", "b", "e", "lo", "hi", "pat", "cond", "val", "els", "base" }) do
    if node[key] ~= nil then copy[key] = substituteAliases(node[key], map) end
  end
  if node.args then
    local args = {}
    for i, x in ipairs(node.args) do args[i] = substituteAliases(x, map) end
    copy.args = args
  end
  if node.whens then
    local whens = {}
    for i, w in ipairs(node.whens) do
      whens[i] = { cond = substituteAliases(w.cond, map), val = substituteAliases(w.val, map) }
    end
    copy.whens = whens
  end
  if node.list then
    local list = {}
    for i, x in ipairs(node.list) do list[i] = substituteAliases(x, map) end
    copy.list = list
  end
  return copy
end

-- 计算聚合值：aggNode 在 rows 上求值
local function computeAgg(aggNode, rows, env, ctx)
  local name = aggNode.name
  local arg = aggNode.args[1]
  local distinct = arg and arg.distinctArg

  if name == "COUNT" then
    if arg and arg.k == "star" then
      return #rows
    end
    local seen = {}
    local n = 0
    for _, r in ipairs(rows) do
      local e2 = { sources = r.sources, outer = env.outer }
      local v = evalExpr(arg, e2, ctx)
      if v ~= NULL and v ~= nil then
        if distinct then
          local s = sig(v)
          if not seen[s] then seen[s] = true; n = n + 1 end
        else
          n = n + 1
        end
      end
    end
    return n
  end

  if name == "SUM" or name == "AVG" then
    local seen = {}
    local sum, cnt = 0, 0
    for _, r in ipairs(rows) do
      local e2 = { sources = r.sources, outer = env.outer }
      local v = evalExpr(arg, e2, ctx)
      if v ~= NULL and v ~= nil then
        local nv = toNum(v)
        if nv then
          if distinct then
            local s = sig(v)
            if not seen[s] then seen[s] = true; sum = sum + nv; cnt = cnt + 1 end
          else
            sum = sum + nv
            cnt = cnt + 1
          end
        end
      end
    end
    if cnt == 0 then return NULL end
    if name == "SUM" then return sum end
    return sum / cnt
  end

  if name == "MAX" or name == "MIN" then
    local best = nil
    for _, r in ipairs(rows) do
      local e2 = { sources = r.sources, outer = env.outer }
      local v = evalExpr(arg, e2, ctx)
      if v ~= NULL and v ~= nil then
        if best == nil then
          best = v
        else
          local c = cmp(v, best)
          if c then
            if name == "MAX" and c > 0 then best = v end
            if name == "MIN" and c < 0 then best = v end
          end
        end
      end
    end
    return best == nil and NULL or best
  end

  if name == "GROUP_CONCAT" then
    local parts = {}
    for _, r in ipairs(rows) do
      local e2 = { sources = r.sources, outer = env.outer }
      local v = evalExpr(arg, e2, ctx)
      if v ~= NULL and v ~= nil then parts[#parts + 1] = toStr(v) end
    end
    if #parts == 0 then return NULL end
    return table.concat(parts, ",")
  end

  return NULL
end

-- 标量函数
-- 参数求值出错时抛出 { __sql_err = err }，由 evalExpr 的 func 分支 pcall 捕获后继续上抛。
-- 之前这里直接 `local v = evalExpr(...)`，err 被丢掉，函数静默拿到 NULL。
local function callScalar(name, args, env, ctx)
  local function arg(i)
    local v, err = evalExpr(args[i], env, ctx)
    if err then error({ __sql_err = err }, 0) end
    if v == nil then return NULL end
    return v
  end

  if name == "ABS" then
    local v = toNum(arg(1))
    if not v then return NULL end
    return math.abs(v)
  elseif name == "CEIL" or name == "CEILING" then
    local v = toNum(arg(1))
    if not v then return NULL end
    return math.ceil(v)
  elseif name == "FLOOR" then
    local v = toNum(arg(1))
    if not v then return NULL end
    return math.floor(v)
  elseif name == "ROUND" then
    local v = toNum(arg(1))
    if not v then return NULL end
    local d = 0
    if args[2] then
      local dv = toNum(arg(2))
      if dv then d = math.floor(dv) end
    end
    local mult = 10 ^ d
    -- MySQL ROUND 对 .5 远离零取整
    local x = v * mult
    local r
    if x >= 0 then r = math.floor(x + 0.5) else r = math.ceil(x - 0.5) end
    return r / mult
  elseif name == "MOD" then
    local a, b = toNum(arg(1)), toNum(arg(2))
    if not a or not b or b == 0 then return NULL end
    return a % b
  elseif name == "POWER" then
    local a, b = toNum(arg(1)), toNum(arg(2))
    if not a or not b then return NULL end
    return a ^ b
  elseif name == "SQRT" then
    local a = toNum(arg(1))
    if not a or a < 0 then return NULL end
    return math.sqrt(a)
  elseif name == "LENGTH" or name == "CHAR_LENGTH" then
    local v = arg(1)
    if v == NULL then return NULL end
    local s = toStr(v)
    if name == "CHAR_LENGTH" then
      -- 按字符数
      local cnt, i = 0, 1
      while i <= #s do
        local b = s:byte(i)
        local step = 1
        if b >= 0xF0 then step = 4 elseif b >= 0xE0 then step = 3 elseif b >= 0xC0 then step = 2 end
        i = i + step
        cnt = cnt + 1
      end
      return cnt
    end
    return #s
  elseif name == "UPPER" then
    local s = toStr(arg(1)); if not s then return NULL end
    return s:upper()
  elseif name == "LOWER" then
    local s = toStr(arg(1)); if not s then return NULL end
    return s:lower()
  elseif name == "TRIM" then
    local s = toStr(arg(1)); if not s then return NULL end
    -- gsub 返回 (字符串, 替换次数) 两个值；不包括号会把计数当成错误值返回。
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
  elseif name == "LTRIM" then
    local s = toStr(arg(1)); if not s then return NULL end
    return (s:gsub("^%s+", ""))
  elseif name == "RTRIM" then
    local s = toStr(arg(1)); if not s then return NULL end
    return (s:gsub("%s+$", ""))
  elseif name == "CONCAT" then
    local parts = {}
    for i = 1, #args do
      local v = arg(i)
      if v == NULL then return NULL end
      parts[#parts + 1] = toStr(v)
    end
    return table.concat(parts)
  elseif name == "SUBSTRING" or name == "SUBSTR" then
    local s = toStr(arg(1)); if not s then return NULL end
    local start = toNum(arg(2))
    if not start then return NULL end
    local len = nil
    if args[3] then len = toNum(arg(3)) end
    -- 按字符切
    local chars = {}
    local i = 1
    while i <= #s do
      local b = s:byte(i)
      local step = 1
      if b >= 0xF0 then step = 4 elseif b >= 0xE0 then step = 3 elseif b >= 0xC0 then step = 2 end
      chars[#chars + 1] = s:sub(i, i + step - 1)
      i = i + step
    end
    local n = #chars
    local s0 = math.floor(start)
    if s0 < 0 then s0 = n + s0 + 1 end
    if s0 < 1 then s0 = 1 end
    if s0 > n then return "" end
    local e0 = n
    if len then
      if len <= 0 then return "" end
      e0 = s0 + math.floor(len) - 1
      if e0 > n then e0 = n end
    end
    local out = {}
    for k = s0, e0 do out[#out + 1] = chars[k] end
    return table.concat(out)
  elseif name == "LEFT" then
    local s = toStr(arg(1)); if not s then return NULL end
    local n = toNum(arg(2)); if not n then return NULL end
    local chars, i = {}, 1
    while i <= #s do
      local b = s:byte(i)
      local step = 1
      if b >= 0xF0 then step = 4 elseif b >= 0xE0 then step = 3 elseif b >= 0xC0 then step = 2 end
      chars[#chars + 1] = s:sub(i, i + step - 1)
      i = i + step
    end
    local out = {}
    for k = 1, math.min(math.floor(n), #chars) do out[#out + 1] = chars[k] end
    return table.concat(out)
  elseif name == "RIGHT" then
    local s = toStr(arg(1)); if not s then return NULL end
    local n = toNum(arg(2)); if not n then return NULL end
    local chars, i = {}, 1
    while i <= #s do
      local b = s:byte(i)
      local step = 1
      if b >= 0xF0 then step = 4 elseif b >= 0xE0 then step = 3 elseif b >= 0xC0 then step = 2 end
      chars[#chars + 1] = s:sub(i, i + step - 1)
      i = i + step
    end
    local cnt = math.floor(n)
    local out = {}
    for k = math.max(1, #chars - cnt + 1), #chars do out[#out + 1] = chars[k] end
    return table.concat(out)
  elseif name == "REPLACE" then
    local s = toStr(arg(1)); if not s then return NULL end
    local from = toStr(arg(2)); local to = toStr(arg(3))
    if not from or from == "" then return s end
    if not to then return NULL end
    return (s:gsub(from:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"), (to:gsub("%%", "%%%%"))))
  elseif name == "SUBSTRING_INDEX" then
    -- SUBSTRING_INDEX(str, delim, count)
    local s = toStr(arg(1)); if not s then return NULL end
    local delim = toStr(arg(2))
    local count = toNum(arg(3))
    if not delim or delim == "" or not count then return NULL end
    count = math.floor(count)
    -- 切分
    local parts, i = {}, 1
    while true do
      local s1, e1 = s:find(delim, i, true)
      if not s1 then
        parts[#parts + 1] = s:sub(i)
        break
      end
      parts[#parts + 1] = s:sub(i, s1 - 1)
      i = e1 + 1
    end
    if count > 0 then
      if count >= #parts then return s end
      local out = {}
      for k = 1, count do out[#out + 1] = parts[k] end
      return table.concat(out, delim)
    elseif count < 0 then
      local need = -count
      if need >= #parts then return s end
      local out = {}
      for k = #parts - need + 1, #parts do out[#out + 1] = parts[k] end
      return table.concat(out, delim)
    else
      return ""
    end
  elseif name == "DAY" or name == "DAYOFMONTH" then
    local v = arg(1)
    if v == NULL then return NULL end
    local d = parseDate(toStr(v))
    if not d then return NULL end
    return d.d
  elseif name == "MONTH" then
    local v = arg(1)
    if v == NULL then return NULL end
    local d = parseDate(toStr(v))
    if not d then return NULL end
    return d.m
  elseif name == "YEAR" then
    local v = arg(1)
    if v == NULL then return NULL end
    local d = parseDate(toStr(v))
    if not d then return NULL end
    return d.y
  elseif name == "DATE" then
    local v = arg(1)
    if v == NULL then return NULL end
    local d = parseDate(toStr(v))
    if not d then return NULL end
    return fmtDate(d)
  elseif name == "DATE_ADD" or name == "DATE_SUB" then
    local v = arg(1)
    if v == NULL then return NULL end
    local d = parseDate(toStr(v))
    if not d then return NULL end
    -- 第 2 个参数是 INTERVAL 节点
    local iv = args[2]
    if not iv or iv.k ~= "interval" then
      return nil, fail("E002", name .. " 的第二个参数要写成 INTERVAL n DAY", nil,
        "例如 DATE_ADD(log_date, INTERVAL 1 DAY)")
    end
    local n = evalExpr(iv.n, env, ctx)
    local num = toNum(n) or 0
    local unit = (iv.unit or "DAY"):upper()
    local delta = 0
    if unit == "DAY" then delta = num
    elseif unit == "MONTH" then
      local m = d.m + num
      local y = d.y
      while m > 12 do m = m - 12; y = y + 1 end
      while m < 1 do m = m + 12; y = y - 1 end
      local dim = daysInMonth(y, m)
      local dd = math.min(d.d, dim)
      return fmtDate({ y = y, m = m, d = dd })
    elseif unit == "YEAR" then
      return fmtDate({ y = d.y + num, m = d.m, d = d.d })
    else
      return nil, fail("E002", "INTERVAL 只支持 DAY / MONTH / YEAR", nil)
    end
    if name == "DATE_SUB" then delta = -delta end
    return fmtDate(addDays(d, delta))
  elseif name == "DATEDIFF" then
    local a, b = parseDate(toStr(arg(1))), parseDate(toStr(arg(2)))
    if not a or not b then return NULL end
    -- 简单按序数差（够用）
    local function ordinal(t)
      local days = 0
      for y = 1970, t.y - 1 do
        days = days + (((y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0) and 366 or 365)
      end
      for m = 1, t.m - 1 do days = days + daysInMonth(t.y, m) end
      return days + t.d
    end
    return ordinal(a) - ordinal(b)
  elseif name == "DATE_FORMAT" then
    local v = arg(1)
    if v == NULL then return NULL end
    local d = parseDate(toStr(v))
    if not d then return NULL end
    local f = toStr(arg(2)) or ""
    local out = f
    out = out:gsub("%%Y", string.format("%04d", d.y))
    out = out:gsub("%%m", string.format("%02d", d.m))
    out = out:gsub("%%d", string.format("%02d", d.d))
    return out
  elseif name == "WEEKDAY" or name == "DAYOFWEEK" then
    local v = arg(1)
    if v == NULL then return NULL end
    local d = parseDate(toStr(v))
    if not d then return NULL end
    -- 用 Zeller 近似
    local y, m = d.y, d.m
    if m < 3 then m = m + 12; y = y - 1 end
    local K = y % 100
    local J = math.floor(y / 100)
    local h = (d.d + math.floor(13 * (m + 1) / 5) + K + math.floor(K / 4) + math.floor(J / 4) + 5 * J) % 7
    -- h: 0=Sat,1=Sun,2=Mon...
    local dow = (h + 6) % 7  -- 0=Sun
    if name == "DAYOFWEEK" then
      -- MySQL DAYOFWEEK: 1=Sunday ... 7=Saturday
      return dow + 1
    end
    -- MySQL WEEKDAY: 0=Monday ... 6=Sunday
    return (dow + 6) % 7
  elseif name == "IF" then
    local c = arg(1)
    if truthy(c) then return arg(2) end
    return arg(3)
  elseif name == "IFNULL" then
    local a = arg(1)
    if a == NULL or a == nil then return arg(2) end
    return a
  elseif name == "COALESCE" then
    for i = 1, #args do
      local v = arg(i)
      if v ~= NULL and v ~= nil then return v end
    end
    return NULL
  elseif name == "NULLIF" then
    local a, b = arg(1), arg(2)
    if a == NULL then return NULL end
    local c = cmp(a, b)
    if c == 0 then return NULL end
    return a
  end

  return nil, fail("E002", "不认识函数「" .. name .. "」", nil)
end

-- 轻量 JSON 合法性校验：只认 { } [ ] " " true/false/null 数字 这几种顶层形态。
-- 不追求完整 RFC 8259（不做嵌套深度/重复键检查），够 CAST(... AS JSON) 的校验用。
local function isJsonLike(s)
  if type(s) ~= "string" then return false end
  local t = s:match("^%s*(.-)%s*$")
  if t == "" then return false end
  local c = t:sub(1, 1)
  if c == "{" then return t:sub(-1) == "}" end
  if c == "[" then return t:sub(-1) == "]" end
  if c == '"' then return #t >= 2 and t:sub(-1) == '"' end
  if t == "true" or t == "false" or t == "null" then return true end
  return tonumber(t) ~= nil
end

-- 主求值入口
evalExpr = function(node, env, ctx)
  if node == nil then return NULL end

  local k = node.k

  if k == "lit" then
    return node.v
  end

  if k == "null" then
    return NULL
  end

  if k == "star" then
    return NULL
  end

  if k == "col" then
    local v, err = lookupColumn(env, node.table, node.name)
    if err then return nil, err end
    if v == nil then return NULL end
    return v
  end
  -- 子表达式求值：必须把错误继续往上抛。
  -- 直接写 `local a = evalExpr(...)` 会丢掉第二个返回值 err，错误变成 nil，
  -- 随后被 NULL 短路或 toStr 转成字符串 "nil"，查询静默返回错误结果。
  local function sub(node2, env2)
    return evalExpr(node2, env2 or env, ctx)
  end
  if k == "neg" then
    local v, verr = sub(node.e)
    if verr then return nil, verr end
    if v == NULL then return NULL end
    local n = toNum(v)
    if not n then return NULL end
    return -n
  end

  if k == "cast" then
    local v, verr = sub(node.e)
    if verr then return nil, verr end
    if v == NULL or v == nil then return NULL end
    local ty = node.target
    if ty == "CHAR" then
      -- 字符串转换：NULL 已在上方短路
      local s = toStr(v)
      if s == nil then return NULL end
      return s
    end
    if ty == "SIGNED" or ty == "UNSIGNED" then
      local n
      if type(v) == "number" then
        n = v
      else
        -- MySQL 语义：只取字符串开头的数字部分，'12abc' -> 12
        local s = toStr(v) or ""
        local numPart = s:match("^%s*([%-%+]?%d*%.?%d+)")
        n = numPart and tonumber(numPart) or 0
      end
      n = math.floor(n)
      if ty == "UNSIGNED" and n < 0 then n = 0 end
      return n
    end
    if ty == "DECIMAL" or ty == "FLOAT" or ty == "DOUBLE" or ty == "REAL" then
      local n = toNum(v)
      if not n then return NULL end
      if ty == "FLOAT" or ty == "DOUBLE" or ty == "REAL" then
        return n  -- 双精度浮点：Lua number 本身就是 double，不做定点截断
      end
      local d = (node.targetArgs and node.targetArgs[2]) or 0
      d = math.floor(d)
      local mult = 10 ^ d
      local x = n * mult
      local r
      if x >= 0 then r = math.floor(x + 0.5) else r = math.ceil(x - 0.5) end
      return r / mult
    end
    if ty == "DATE" or ty == "DATETIME" then
      local d = parseDate(toStr(v))
      if not d then return NULL end
      return fmtDate(d)
    end
    if ty == "JSON" then
      -- MySQL 的 CAST(... AS JSON) 主要是校验 + 规范化；这里做「合法 JSON 校验后原样返回」。
      local s = toStr(v)
      if s == nil then return NULL end
      if not isJsonLike(s) then
        return nil, fail("E005", "这个值不是合法的 JSON", node.pos,
          "JSON 要以 { } 或 [ ] 开头结尾，字符串要加双引号")
      end
      return s
    end
    return nil, fail("E002", "CAST 暂不支持转成 " .. tostring(ty), node.pos,
      "支持的类型：CHAR / SIGNED / UNSIGNED / DECIMAL / FLOAT / DOUBLE / DATE / JSON")
  end

  if k == "bin" then
    local a, aerr = sub(node.a)
    if aerr then return nil, aerr end
    local b, berr = sub(node.b)
    if berr then return nil, berr end
    if a == NULL or b == NULL then return NULL end
    local na, nb = toNum(a), toNum(b)
    if not na or not nb then
      return nil, fail("E005", "数值栏和文字不能放在一起算", nil,
        "检查参与运算的两边是不是都是数字")
    end
    local op = node.op
    if op == "+" then return na + nb end
    if op == "-" then return na - nb end
    if op == "*" then return na * nb end
    if op == "/" then
      if nb == 0 then return NULL end
      return na / nb
    end
    if op == "%" then
      if nb == 0 then return NULL end
      return na % nb
    end
    return NULL
  end

  if k == "cmp" then
    -- 先求右值（子查询可能报「多行」错误），再走 NULL 短路，
    -- 否则 NULL 短路会掩盖子查询的结构性错误。
    local a, aerr = sub(node.a)
    if aerr then return nil, aerr end
    local b, berr = sub(node.b)
    if berr then return nil, berr end
    -- NULL 参与比较 -> 未知 -> 不选中
    if a == NULL or b == NULL then return NULL end
    -- 类型检查：一边是数字、另一边是无法转成数字的文字，才报 E005。
    -- '20' 这类数字字符串 MySQL 会隐式转换，允许通过。
    local ta, tb = type(a), type(b)
    if (ta == "number" and tb == "string") or (ta == "string" and tb == "number") then
      local sVal = (ta == "string") and a or b
      if not tonumber(sVal) then
        return nil, fail("E005", "数值栏和文字不能放在一起比", node.pos,
          "比如 age 是数字，写 age > '20' 就不对")
      end
    end
    local c = cmp(a, b)
    if c == nil then return NULL end
    local op = node.op
    if op == "=" then return c == 0 end
    if op == "<>" or op == "!=" then return c ~= 0 end
    if op == ">" then return c > 0 end
    if op == "<" then return c < 0 end
    if op == ">=" then return c >= 0 end
    if op == "<=" then return c <= 0 end
    return NULL
  end

  if k == "and" then
    -- 三值逻辑：false 短路；NULL 要记住
    local a, aerr = sub(node.a)
    if aerr then return nil, aerr end
    if a ~= NULL and not truthy(a) then return false end
    local b, berr = sub(node.b)
    if berr then return nil, berr end
    if b ~= NULL and not truthy(b) then return false end
    if a == NULL or b == NULL then return NULL end
    return true
  end

  if k == "or" then
    local a, aerr = sub(node.a)
    if aerr then return nil, aerr end
    if a ~= NULL and truthy(a) then return true end
    local b, berr = sub(node.b)
    if berr then return nil, berr end
    if b ~= NULL and truthy(b) then return true end
    if a == NULL or b == NULL then return NULL end
    return false
  end

  if k == "not" then
    local v, verr = sub(node.e)
    if verr then return nil, verr end
    if v == NULL then return NULL end
    return not truthy(v)
  end

  if k == "isnull" then
    local v, verr = sub(node.e)
    if verr then return nil, verr end
    local isn = (v == NULL or v == nil)
    if node.neg then return not isn end
    return isn
  end

  if k == "isbool" then
    local v, verr = sub(node.e)
    if verr then return nil, verr end
    if v == NULL then return false end
    local t = truthy(v)
    if node.neg then return t ~= node.val end
    return t == node.val
  end

  if k == "between" then
    local v, verr = sub(node.e)
    if verr then return nil, verr end
    local lo, loerr = sub(node.lo)
    if loerr then return nil, loerr end
    local hi, hierr = sub(node.hi)
    if hierr then return nil, hierr end
    if v == NULL or lo == NULL or hi == NULL then return NULL end
    local c1 = cmp(v, lo)
    local c2 = cmp(v, hi)
    if c1 == nil or c2 == nil then return NULL end
    local r = (c1 >= 0 and c2 <= 0)
    if node.neg then return not r end
    return r
  end

  if k == "in" then
    local v, verr = sub(node.e)
    if verr then return nil, verr end
    if v == NULL then return NULL end
    local hit = false
    local sawNull = false
    if node.sub then
      local rows, err = ctx:runStmt(node.sub, env)
      if err then return nil, err end
      for _, r in ipairs(rows) do
        local rv = r[1]
        if rv == NULL then sawNull = true
        else
          local c = cmp(v, rv)
          if c == 0 then hit = true; break end
        end
      end
    else
      for _, item in ipairs(node.list) do
        local iv, ierr = sub(item)
        if ierr then return nil, ierr end
        if iv == NULL then sawNull = true
        else
          local c = cmp(v, iv)
          if c == 0 then hit = true; break end
        end
      end
    end
    if not hit and sawNull then return NULL end
    if node.neg then return not hit end
    return hit
  end

  if k == "like" then
    local v, verr = sub(node.e)
    if verr then return nil, verr end
    local p, perr = sub(node.pat)
    if perr then return nil, perr end
    if v == NULL or p == NULL then return NULL end
    local s, pat = toStr(v), toStr(p)
    if not s or not pat then return NULL end
    local r
    if node.op == "LIKE" then
      r = s:lower():match(likeToLua(pat:lower())) ~= nil
    else
      -- 顶层 | 交替：拆成多个分支，任一命中即算匹配（MySQL 语义）
      local branches, splitErr = regexpSplitBranches(pat)
      if not branches then
        return nil, fail("E002", "这条正则写法暂不支持：" .. splitErr, node.pat and node.pat.pos,
          "本题只需匹配数字与连字符，参考知识点卡里的写法")
      end
      r = false
      for _, branch in ipairs(branches) do
        local lp = regexpToLua(branch)
        if not lp then
          return nil, fail("E002", "这条正则写法暂不支持", node.pat and node.pat.pos,
            "本题只需匹配数字与连字符，参考知识点卡里的写法")
        end
        local ok, res = pcall(string.match, s, lp)
        if not ok then
          return nil, fail("E002", "这条正则写法暂不支持", node.pat and node.pat.pos)
        end
        if res ~= nil then r = true; break end
      end
    end
    if node.neg then return not r end
    return r
  end

  if k == "exists" then
    -- 相关子查询：把「当前行的 sources」作为外层环境挂到 subEnv.outer，
    -- 这样子查询里的 t.adv_id 能逐层回溯到外层派生表。
    local outerForSub = { sources = env.sources, outer = env.outer, currentRow = env.currentRow }
    local subEnv = { sources = {}, outer = outerForSub, currentRow = nil }
    local rows, err = ctx:runStmt(node.query, subEnv)
    if err then return nil, err end
    local r = #rows > 0
    if node.neg then return not r end
    return r
  end

  if k == "case" then
    local baseVal = nil
    if node.base then
      local bv, berr = sub(node.base)
      if berr then return nil, berr end
      baseVal = bv
    end
    for _, w in ipairs(node.whens) do
      local cv
      if baseVal ~= nil then
        local wv, werr = sub(w.cond)
        if werr then return nil, werr end
        if baseVal == NULL or wv == NULL then
          cv = false
        else
          local c = cmp(baseVal, wv)
          cv = (c == 0)
        end
      else
        local wv, werr = sub(w.cond)
        if werr then return nil, werr end
        cv = wv
      end
      if cv ~= NULL and truthy(cv) then
        return sub(w.val)
      end
    end
    if node.els then return sub(node.els) end
    return NULL
  end

  if k == "func" then
    if node.isWindow then
      -- 窗口值由 ctx.windowCache 提供（按 行 索引）
      local cache = ctx.windowCache and ctx.windowCache[node]
      if cache and env.currentRow then
        local v = cache[env.currentRow]
        if v ~= nil then return v end
      end
      return NULL
    end
    if node.isAgg then
      -- 聚合值由 ctx.aggCache 提供
      if ctx.aggCache and ctx.aggCache[node] ~= nil then
        return ctx.aggCache[node]
      end
      return NULL
    end
    -- callScalar 的参数求值失败会 error({__sql_err=...})，在这里接住并转回普通错误
    local okc, v, err = pcall(callScalar, node.name, node.args, env, ctx)
    if not okc then
      if type(v) == "table" and v.__sql_err then return nil, v.__sql_err end
      error(v, 0)
    end
    if err then return nil, err end
    return v
  end

  if k == "subquery" then
    local rows, err = ctx:runStmt(node.query, env)
    if err then return nil, err end
    if #rows == 0 then return NULL end
    if #rows > 1 then
      return nil, fail("E002", "这个位置只能放一个值的子查询，但它返回了多行", node.pos,
        "加上 LIMIT 1，或者改用 IN / EXISTS")
    end
    local r = rows[1][1]
    if r == nil then return NULL end
    return r
  end
  if k == "interval" then
    return evalExpr(node.n, env, ctx)
  end

  return NULL
end

M.evalExpr = evalExpr

-- ============================================================
-- 表扫描
-- ============================================================

-- 为一个 table_ref 生成行列表：{ { row = {...}, cols = {...}, name = ... } }
local function materializeRef(ctx, ref, env)
  if ref.kind == "table" then
    local tbl = ctx.db[ref.name:lower()]
    if not tbl then
      local names = {}
      for k in pairs(ctx.db) do names[#names + 1] = k end
      table.sort(names)
      local best, bd = nil, 999
      local function dist(a, b)
        a, b = a:lower(), b:lower()
        local prev = {}
        for j = 0, #b do prev[j] = j end
        for i = 1, #a do
          local cur = { [0] = i }
          for j = 1, #b do
            local cost = (a:sub(i, i) == b:sub(j, j)) and 0 or 1
            cur[j] = math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
          end
          prev = cur
        end
        return prev[#b]
      end
      for _, nm in ipairs(names) do
        local d = dist(ref.name, nm)
        if d < bd then best, bd = nm, d end
      end
      local hint
      if best and bd <= 3 then
        hint = "是不是想写 " .. best .. "？可用的台账：" .. table.concat(names, "、")
      else
        hint = "可用的台账：" .. table.concat(names, "、")
      end
      return nil, fail("E003", "没有叫「" .. ref.name .. "」的台账", nil, hint)
    end
    local out = {}
    for i, r in ipairs(tbl.rows) do
      out[i] = { row = r, cols = tbl.cols, name = tbl.name, types = tbl.types }
    end
    return out
  end

  if ref.kind == "derived" then
    -- runStmt 返回 (rows, err, cols)，三个都要接
    local rows, err, cols = ctx:runStmt(ref.query, env)
    if err then return nil, err end
    local list = {}
    for i, r in ipairs(rows or {}) do
      list[i] = { row = r, cols = cols or {}, name = ref.alias }
    end
    return list
  end

  return nil, fail("E002", "无法识别的表引用")
end

-- 组装 FROM/JOIN 后的行集（笛卡尔积 + ON 过滤）
local function buildSources(ctx, from, env)
  local current = nil   -- { { sources = {aliasKey -> {row, cols, name}} } }
  local aliasNames = {}
  -- 左侧已出现的源列结构：key -> { cols, name }，供 RIGHT JOIN 在左表为空时补 NULL 行
  local schema = {}

  for idx, joinSpec in ipairs(from) do
    local ref = joinSpec.ref
    local rows, err = materializeRef(ctx, ref, env)
    if err then return nil, err end

    -- 别名键：优先别名，其次表名
    local key
    if ref.kind == "table" then
      key = (ref.alias or ref.name):lower()
      aliasNames[key] = ref.name
      -- 也允许用真实表名引用（MySQL 允许）
      if ref.alias then aliasNames[ref.name:lower()] = ref.name end
    else
      key = ref.alias:lower()
      aliasNames[key] = ref.alias
    end

    local prepared = {}
    for i, r in ipairs(rows) do
      prepared[i] = { row = r.row, cols = r.cols, name = r.name }
    end

    -- 记录本源的列结构（即便 0 行也要记，RIGHT JOIN 补空行需要）
    local srcCols, srcName
    if rows[1] then srcCols, srcName = rows[1].cols, rows[1].name end
    if not srcCols and ref.kind == "table" then
      local tbl = ctx.db[ref.name:lower()]
      if tbl then srcCols, srcName = tbl.cols, tbl.name end
    end
    if srcCols then schema[key] = { cols = srcCols, name = srcName or key } end

    if idx == 1 then
      current = {}
      for i, p in ipairs(prepared) do
        current[i] = { sources = { [key] = p } }
      end
    else
      local nextSet = {}
      local isLeft = (joinSpec.join == "LEFT")
      local isRight = (joinSpec.join == "RIGHT")
      -- RIGHT JOIN 需要记住右侧哪些行被匹配过
      local rightMatched = isRight and {} or nil
      for _, leftRow in ipairs(current) do
        local matched = false
        for ri, rightRow in ipairs(prepared) do
          local merged = {}
          for k, v in pairs(leftRow.sources) do merged[k] = v end
          merged[key] = rightRow
          local env2 = { sources = merged, outer = env.outer }
          local ok = true
          if joinSpec.on then
            local v, e = evalExpr(joinSpec.on, env2, ctx)
            if e then return nil, e end
            ok = (v ~= NULL and truthy(v))
          end
          if ok then
            matched = true
            if rightMatched then rightMatched[ri] = true end
            nextSet[#nextSet + 1] = { sources = merged }
          end
        end
        -- LEFT JOIN 无匹配时补空行
        if isLeft and not matched then
          local merged = {}
          for k, v in pairs(leftRow.sources) do merged[k] = v end
          local nullRow = {}
          for i = 1, #prepared[1].cols do nullRow[i] = NULL end
          merged[key] = { row = nullRow, cols = prepared[1].cols, name = prepared[1].name, isNullRow = true }
          nextSet[#nextSet + 1] = { sources = merged }
        end
      end
      -- RIGHT JOIN：右侧没被匹配的行保留，左侧全部补 NULL。
      -- 左表为空时 current 没有样本行，用 schema 里记的列结构补。
      if isRight then
        for ri, rightRow in ipairs(prepared) do
          if not rightMatched[ri] then
            local merged = {}
            for k, sc in pairs(schema) do
              if k ~= key then
                local nullRow = {}
                for i = 1, #sc.cols do nullRow[i] = NULL end
                merged[k] = { row = nullRow, cols = sc.cols, name = sc.name, isNullRow = true }
              end
            end
            merged[key] = rightRow
            nextSet[#nextSet + 1] = { sources = merged }
          end
        end
      end
      current = nextSet
    end
  end

  return current or {}, aliasNames
end

-- ============================================================
-- 窗口函数
-- ============================================================

local function applyWindows(ctx, items, rows, env)
  -- 找出所有窗口函数节点
  local winNodes = {}
  local function scan(node)
    if type(node) ~= "table" then return end
    if node.k == "func" and node.isWindow then winNodes[#winNodes + 1] = node; return end
    for _, key in ipairs({ "a", "b", "e", "lo", "hi", "pat", "cond", "val", "els", "base" }) do
      scan(node[key])
    end
    if node.args then for _, x in ipairs(node.args) do scan(x) end end
    if node.whens then
      for _, w in ipairs(node.whens) do scan(w.cond); scan(w.val) end
    end
  end
  for _, it in ipairs(items) do scan(it.expr) end

  if #winNodes == 0 then return end

  ctx.windowCache = ctx.windowCache or {}

  for _, wn in ipairs(winNodes) do
    local over = wn.over
    -- 分区
    local parts = {}
    local partOrder = {}
    for _, r in ipairs(rows) do
      local e2 = { sources = r.sources, outer = env.outer }
      local keyParts = {}
      for _, pe in ipairs(over.partition) do
        local v = evalExpr(pe, e2, ctx)
        keyParts[#keyParts + 1] = sig(v)
      end
      local key = table.concat(keyParts, "\2")
      if not parts[key] then
        parts[key] = {}
        partOrder[#partOrder + 1] = key
      end
      parts[key][#parts[key] + 1] = r
    end

    for _, key in ipairs(partOrder) do
      local prows = parts[key]
      -- 分区内排序
      if #over.order > 0 then
        local keyed = {}
        for i, r in ipairs(prows) do
          keyed[i] = { r = r, idx = i }
        end
        table.sort(keyed, function(x, y)
          for _, ob in ipairs(over.order) do
            local ex2 = { sources = x.r.sources, outer = env.outer }
            local ey2 = { sources = y.r.sources, outer = env.outer }
            local vx = evalExpr(ob.expr, ex2, ctx)
            local vy = evalExpr(ob.expr, ey2, ctx)
            if vx ~= NULL or vy ~= NULL then
              if lessForSort(vx, vy, ob.dir) then return true end
              if lessForSort(vy, vx, ob.dir) then return false end
            end
          end
          return x.idx < y.idx
        end)
        prows = {}
        for i, kk in ipairs(keyed) do prows[i] = kk.r end
      end

      -- 计算
      local name = wn.name
      if name == "ROW_NUMBER" or name == "RANK" or name == "DENSE_RANK" then
        local rn, dense, prevKey, rankVal = 0, 0, nil, 0
        for _, r in ipairs(prows) do
          rn = rn + 1
          local keyParts = {}
          for _, ob in ipairs(over.order) do
            local e2 = { sources = r.sources, outer = env.outer }
            keyParts[#keyParts + 1] = sig(evalExpr(ob.expr, e2, ctx))
          end
          local ok2 = table.concat(keyParts, "\2")
          if prevKey == nil or ok2 ~= prevKey then
            dense = dense + 1
            rankVal = rn
            prevKey = ok2
          end
          if name == "ROW_NUMBER" then
            ctx.windowCache[wn] = ctx.windowCache[wn] or {}
            ctx.windowCache[wn][r] = rn
          elseif name == "RANK" then
            ctx.windowCache[wn] = ctx.windowCache[wn] or {}
            ctx.windowCache[wn][r] = rankVal
          else
            ctx.windowCache[wn] = ctx.windowCache[wn] or {}
            ctx.windowCache[wn][r] = dense
          end
        end
      else
        -- 聚合型窗口：SUM/AVG/COUNT/MAX/MIN
        ctx.windowCache[wn] = ctx.windowCache[wn] or {}
        local frame = over.frame
        local isRange = frame and frame.mode == "RANGE"

        -- RANGE 按「排序值」而不是「行号」定帧，需要先取当前行在排序键上的值。
        -- 只支持单列 ORDER BY + 数值键（多列 / 非数值时退回 ROWS 语义）。
        local rangeKey = nil
        if isRange and #over.order == 1 then
          local ob = over.order[1]
          rangeKey = function(r)
            local v = evalExpr(ob.expr, { sources = r.sources, outer = env.outer }, ctx)
            return toNum(v)
          end
        end

        for i, r in ipairs(prows) do
          local from, to
          if frame then
            if rangeKey then
              -- RANGE BETWEEN a PRECEDING AND b FOLLOWING：按值域选行
              local cur = rangeKey(r)
              if cur == nil then
                -- 排序键为 NULL：RANGE 帧只含自身
                from, to = i, i
              else
                local function boundVal(b)
                  if not b then return nil, nil end
                  if b.kind == "unbounded_preceding" then return -math.huge, nil end
                  if b.kind == "unbounded_following" then return math.huge, nil end
                  if b.kind == "current_row" then return 0, nil end
                  local nv = toNum(evalExpr(b.n, { sources = r.sources, outer = env.outer }, ctx)) or 0
                  if b.kind == "preceding" then return -nv, nil end
                  return nv, nil
                end
                local loOff = boundVal(frame.from)
                local hiOff = boundVal(frame.to)
                -- 统一成「值域下界 lo、上界 hi」（与排序方向无关）
                local lo, hi
                if over.order[1].dir == "DESC" then
                  lo, hi = cur + hiOff, cur + loOff
                else
                  lo, hi = cur + loOff, cur + hiOff
                end
                if lo > hi then lo, hi = hi, lo end
                -- prows 已按排序键排好，满足值域的行是连续一段
                from, to = nil, nil
                for k = 1, #prows do
                  local kv = rangeKey(prows[k])
                  if kv == nil then
                    if k == i then from, to = k, k end
                  elseif kv >= lo and kv <= hi then
                    if not from then from = k end
                    to = k
                  end
                end
                if not from then from, to = i, i end
              end
            else
              local function resolveBound(b, isFrom)
                if not b then return isFrom and 1 or i end
                if b.kind == "unbounded_preceding" then return 1 end
                if b.kind == "unbounded_following" then return #prows end
                if b.kind == "current_row" then return i end
                local nv = toNum(evalExpr(b.n, { sources = r.sources, outer = env.outer }, ctx)) or 0
                if b.kind == "preceding" then return i - nv end
                return i + nv
              end
              from = math.max(1, resolveBound(frame.from, true))
              to = math.min(#prows, resolveBound(frame.to, false))
            end
          else
            from, to = 1, #prows
          end
          local sub = {}
          for k = from, to do sub[#sub + 1] = prows[k] end
          -- 用 computeAgg 在子集上求值
          local fakeAgg = { k = "func", name = wn.name, args = wn.args, isAgg = true }
          local v = computeAgg(fakeAgg, sub, env, ctx)
          ctx.windowCache[wn][r] = v
        end
      end
    end
  end
end

-- ============================================================
-- SELECT 核心执行
-- ============================================================

local function execCore(ctx, core, env, outerRows)
  -- 求值环境约定：
  --   env.sources 是本层 FROM/JOIN 出来的表
  --   env.outer   是外层环境链（相关子查询逐层回溯）
  -- 这里不再用 env.outer 覆盖，避免把子查询自己的 env 当成外层。
  -- 1) 构造源行
  local rows, aliasNames
  if outerRows then
    rows, aliasNames = outerRows, ctx.lastAliasNames
  elseif not core.from then
    -- 无 FROM：单行虚拟行（SELECT 1 + 1）
    rows = { { sources = {} } }
    aliasNames = {}
  else
    local err
    rows, aliasNames = buildSources(ctx, core.from, env)
    if not rows then return nil, aliasNames end
    ctx.lastAliasNames = aliasNames
  end

  local ok = ctx:tick(#rows)
  if ok ~= true then return nil, ok end

  -- 2) WHERE
  if core.where and containsWindow(core.where) then
    return nil, fail("E002", "窗口函数不能写在 WHERE 里", core.where.pos,
      "先把窗口结果放进子查询，再在外层 WHERE 过滤")
  end
  if core.having and containsWindow(core.having) then
    return nil, fail("E002", "窗口函数不能写在 HAVING 里", core.having.pos)
  end
  local filtered = {}
  for _, r in ipairs(rows) do
    local e2 = { sources = r.sources, outer = env.outer }
    local keep = true
    if core.where then
      local v, err = evalExpr(core.where, e2, ctx)
      if err then return nil, err end
      keep = (v ~= NULL and truthy(v))
    end
    if keep then filtered[#filtered + 1] = r end
  end

  -- 3) 窗口函数（在 WHERE 之后、分组之前算，用于 Q037 派生表与 Q038）
  applyWindows(ctx, core.items, filtered, env)
  -- 顶层 ORDER BY 里也可能有窗口表达式，一并算
  if core.orderBy then
    local fakeItems = {}
    for _, ob in ipairs(core.orderBy) do fakeItems[#fakeItems + 1] = { expr = ob.expr } end
    applyWindows(ctx, fakeItems, filtered, env)
  end

  -- 4) 聚合 / 分组
  local hasAggInItems = false
  for _, it in ipairs(core.items) do
    if not it.star and hasAgg(it.expr) then hasAggInItems = true end
  end

  -- 输出列
  local outCols, outRows = {}, {}
  local resultSrcRows = nil
  local resultGroupRows = nil
  local items = core.items

  -- 展开 *
  local expanded = {}
  for _, it in ipairs(items) do
    if it.star then
      -- 展开所有源的列（a.* 只展开 a 这一个源）
      local order = {}
      if core.from then
        for _, jr in ipairs(core.from) do
          local key
          if jr.ref.kind == "table" then key = (jr.ref.alias or jr.ref.name):lower()
          else key = jr.ref.alias:lower() end
          order[#order + 1] = key
        end
      end
      if it.starTable then
        local want = it.starTable:lower()
        local kept = {}
        for _, k in ipairs(order) do if k == want then kept[#kept + 1] = k end end
        if #kept == 0 then
          return nil, fail("E004", "没有叫「" .. it.starTable .. "」的表别名", nil,
            "检查 FROM / JOIN 里给表起的别名")
        end
        order = kept
      end
      local firstRow = filtered[1] or rows[1]
      if firstRow and #order > 0 then
        for _, key in ipairs(order) do
          local src = firstRow.sources[key]
          if src then
            for i, c in ipairs(src.cols) do
              expanded[#expanded + 1] = {
                expr = { k = "col", table = key, name = c },
                alias = nil,
                starCol = c,
              }
            end
          end
        end
      elseif firstRow then
        -- 无 FROM 时的 *：把所有源列都摊开
        for key, src in pairs(firstRow.sources) do
          for i, c in ipairs(src.cols) do
            expanded[#expanded + 1] = {
              expr = { k = "col", table = key, name = c },
              alias = nil, starCol = c,
            }
          end
        end
      else
        return nil, fail("E002", "SELECT * 需要指定台账", nil,
          "写成 SELECT * FROM 表名")
      end
    else
      expanded[#expanded + 1] = it
    end
  end

  -- 列名
  for _, it in ipairs(expanded) do
    local nm
    if it.alias then
      nm = it.alias
    elseif it.starCol then
      nm = it.starCol
    elseif it.expr.k == "col" then
      nm = it.expr.name
    elseif it.expr.k == "func" then
      nm = it.expr.rawName .. "(" .. (it.expr.args[1] and (it.expr.args[1].name or it.expr.args[1].rawName or "*") or "") .. ")"
    elseif it.expr.k == "case" then
      nm = "CASE"
    else
      nm = "expr"
    end
    outCols[#outCols + 1] = nm
  end

  -- SELECT 别名表：HAVING 允许引用别名（MySQL 语义，别名可指向聚合表达式）
  local aliasMap = {}
  for _, it in ipairs(expanded) do
    if it.alias then aliasMap[it.alias:lower()] = it.expr end
  end
  local having = core.having
  if having then having = substituteAliases(having, aliasMap) end
  local hasAggInHaving = having and hasAgg(having)
  local isGrouped = (core.groupBy and #core.groupBy > 0) or hasAggInItems or hasAggInHaving

  if not isGrouped then
    -- 非聚合：逐行求值
    for _, r in ipairs(filtered) do
      local e2 = { sources = r.sources, outer = env.outer, currentRow = r }
      -- HAVING 在没有 GROUP BY / 聚合时按行过滤（MySQL 允许这种写法）
      if having then
        local hv, herr = evalExpr(having, e2, ctx)
        if herr then return nil, herr end
        if not (hv ~= NULL and truthy(hv)) then goto continue_row end
      end
      local outRow = {}
      for k, it in ipairs(expanded) do
        local v, err = evalExpr(it.expr, e2, ctx)
        if err then return nil, err end
        if v == nil then v = NULL end
        outRow[k] = v
      end
      outRows[#outRows + 1] = outRow
      -- 记住源行，供 ORDER BY 引用未投影列时使用
      if not resultSrcRows then resultSrcRows = {} end
      resultSrcRows[#outRows] = r
      local ok2 = ctx:tick()
      if ok2 ~= true then return nil, ok2 end
      ::continue_row::
    end
  else
    -- 聚合：按 groupBy 分组
    local groups = {}
    local groupOrder = {}
    if core.groupBy and #core.groupBy > 0 then
      for _, r in ipairs(filtered) do
        local e2 = { sources = r.sources, outer = env.outer }
        local keyParts = {}
        for _, ge in ipairs(core.groupBy) do
          -- GROUP BY 可引用别名
          local v, err
          if ge.k == "col" and not ge.table then
            -- 先找 SELECT 别名
            local hit = nil
            for _, it in ipairs(expanded) do
              if it.alias and it.alias:lower() == ge.name:lower() then
                hit = it.expr
                break
              end
            end
            if hit then
              v, err = evalExpr(hit, e2, ctx)
            else
              v, err = evalExpr(ge, e2, ctx)
            end
          else
            v, err = evalExpr(ge, e2, ctx)
          end
          if err then return nil, err end
          if v == nil then v = NULL end
          keyParts[#keyParts + 1] = sig(v)
        end
        local key = table.concat(keyParts, "\2")
        if not groups[key] then
          groups[key] = { rows = {}, sample = r }
          groupOrder[#groupOrder + 1] = key
        end
        groups[key].rows[#groups[key].rows + 1] = r
      end
    else
      -- 无 GROUP BY 的聚合：整表一组
      groups["\0ALL"] = { rows = filtered, sample = filtered[1] }
      groupOrder[1] = "\0ALL"
    end

    for _, key in ipairs(groupOrder) do
      local g = groups[key]
      -- 若分组后无行且是全局聚合，仍要返回一行
      local e2 = { sources = g.sample and g.sample.sources or {}, outer = env.outer }

      -- 预计算聚合值
      ctx.aggCache = {}
      for _, it in ipairs(expanded) do
        local aggs = collectAggs(it.expr, {})
        for _, a in ipairs(aggs) do
          ctx.aggCache[a] = computeAgg(a, g.rows, env, ctx)
        end
      end
      if having then
        local aggs = collectAggs(having, {})
        for _, a in ipairs(aggs) do
          ctx.aggCache[a] = computeAgg(a, g.rows, env, ctx)
        end
      end

      -- HAVING（别名已在上面替换成表达式）
      if having then
        local v, err = evalExpr(having, e2, ctx)
        if err then return nil, err end
        if not (v ~= NULL and truthy(v)) then
          ctx.aggCache = nil
          goto continue_group
        end
      end

      do
        local outRow = {}
        for k, it in ipairs(expanded) do
          local v, err = evalExpr(it.expr, e2, ctx)
          if err then return nil, err end
          if v == nil then v = NULL end
          outRow[k] = v
        end
        outRows[#outRows + 1] = outRow
        -- 聚合行的源行用分组样本行，供 ORDER BY 引用未投影列
        if not resultSrcRows then resultSrcRows = {} end
        resultSrcRows[#outRows] = g.sample
        -- 分组行集：ORDER BY 里出现聚合表达式（ORDER BY COUNT(*)）时，
        -- 要在该组的所有行上重新求值，不能只拿样本行。
        if not resultGroupRows then resultGroupRows = {} end
        resultGroupRows[#outRows] = g.rows
      end
      ::continue_group::
      ctx.aggCache = nil
    end
  end

  return { cols = outCols, rows = outRows, expanded = expanded, filtered = filtered,
           srcRows = resultSrcRows, groupRows = resultGroupRows }
end

-- ============================================================
-- 语句执行
-- ============================================================

function Exec:runStmt(stmt, env)
  env = env or { sources = {}, outer = self.outer }
  -- 子查询要把当前 env 记为 outer，才能引用外层列（相关子查询）。
  -- 但子查询内部的 WHERE 求值时，env.sources 是子查询自己的表，
  -- 外层列通过 env.outer.sources 逐层回溯。
  local savedOuter = self.outer
  self.outer = env

  local result = nil
  local unionCols = {}

  for i, u in ipairs(stmt.unions) do
    local res, err = execCore(self, u.core, env)
    if not res then return nil, err end
    unionCols[i] = #res.cols
    if i == 1 then
      result = res
    else
      if u.op == "UNION ALL" then
        for _, r in ipairs(res.rows) do result.rows[#result.rows + 1] = r end
      else
        -- UNION 去重
        local seen = {}
        local merged = {}
        for _, r in ipairs(result.rows) do
          local parts = {}
          for _, v in ipairs(r) do parts[#parts + 1] = sig(v) end
          local k = table.concat(parts, "\2")
          if not seen[k] then seen[k] = true; merged[#merged + 1] = r end
        end
        for _, r in ipairs(res.rows) do
          local parts = {}
          for _, v in ipairs(r) do parts[#parts + 1] = sig(v) end
          local k = table.concat(parts, "\2")
          if not seen[k] then seen[k] = true; merged[#merged + 1] = r end
        end
        result.rows = merged
      end
    end
  end

  -- UNION 列数校验
  if #stmt.unions > 1 then
    local baseN = unionCols[1]
    for i = 2, #stmt.unions do
      if unionCols[i] ~= baseN then
        return nil, fail("E002",
          ("UNION 前后列数不一致：第一条查询返回 %d 列，第 %d 条返回 %d 列")
            :format(baseN, i, unionCols[i]),
          nil, "UNION 两边的 SELECT 要写同样多的列")
      end
    end
  end

  -- DISTINCT（顶层，若 select_core 带 distinct）
  for _, u in ipairs(stmt.unions) do
    if u.core.distinct then
      local seen = {}
      local uniq = {}
      for _, r in ipairs(result.rows) do
        local parts = {}
        for _, v in ipairs(r) do parts[#parts + 1] = sig(v) end
        local k = table.concat(parts, "\2")
        if not seen[k] then seen[k] = true; uniq[#uniq + 1] = r end
      end
      result.rows = uniq
    end
  end

  -- ORDER BY
  if stmt.orderBy and #stmt.orderBy > 0 then
    -- 解析排序列：可能是 SELECT 别名、位置序号、或未投影的表达式
    local sortSpecs = {}
    for _, ob in ipairs(stmt.orderBy) do
      local idx = nil
      local ex = ob.expr
      local sortExpr = nil   -- 非 nil 表示要拿源行现算

      if ex.k == "col" and not ex.table then
        -- 先按 SELECT 别名/列名匹配
        for i, c in ipairs(result.cols) do
          if c:lower() == ex.name:lower() then idx = i; break end
        end
        if not idx then
          local num = tonumber(ex.name)
          if num and num >= 1 and num <= #result.cols then idx = math.floor(num) end
        end
        if not idx then
          -- 列名形如 a.code_name 时，按去限定后的名字再试一次
          for i, c in ipairs(result.cols) do
            if c:lower() == ex.name:lower() then idx = i; break end
          end
        end
        if not idx then
          -- MySQL 允许 ORDER BY 未投影的列：用源行现算
          sortExpr = ex
        end
      elseif ex.k == "col" and ex.table then
        -- a.code_name 这种：按去限定列名匹配输出列
        for i, c in ipairs(result.cols) do
          if c:lower() == ex.name:lower() then idx = i; break end
        end
        if not idx then sortExpr = ex end
      elseif ex.k == "lit" and ex.vtype == "num" then
        local num = math.floor(ex.v)
        if num >= 1 and num <= #result.cols then idx = num end
      else
        -- 任意表达式：先看是否与某个输出列表达式相同，否则用源行现算
        for i, it in ipairs(result.expanded or {}) do
          if it.alias and it.alias:lower() == (ex.name or ""):lower() then idx = i; break end
        end
        if not idx then sortExpr = ex end
      end

      if not idx and not sortExpr then
        return nil, fail("E004", "ORDER BY 里引用的东西不在 SELECT 结果里",
          ex.pos, "把排序用的列也写进 SELECT，或者用它的别名")
      end
      -- ORDER BY 表达式里也可能引用 SELECT 别名：COUNT(*) 之类的聚合表达式
      -- 在分组结果上求值必须拿到整组行，不能只拿样本行。
      if sortExpr then
        local am = {}
        for _, it in ipairs(result.expanded or {}) do
          if it.alias then am[it.alias:lower()] = it.expr end
        end
        sortExpr = substituteAliases(sortExpr, am)
      end
      sortSpecs[#sortSpecs + 1] = { idx = idx, expr = sortExpr, dir = ob.dir, pos = ex.pos }
    end

    local rows = result.rows
    local srcRows = result.srcRows
    local groupRows = result.groupRows
    local keyed = {}
    for i, r in ipairs(rows) do keyed[i] = { r = r, i = i } end

    -- 预计算表达式排序键
    for _, sp in ipairs(sortSpecs) do
      if sp.expr then
        if not srcRows and not groupRows then
          return nil, fail("E004", "ORDER BY 的列没出现在 SELECT 里", sp.pos,
            "把这个列也写进 SELECT，或者用 SELECT 里的别名排序")
        end
        sp.keys = {}
        for i, r in ipairs(rows) do
          local v, verr
          if groupRows and groupRows[i] and hasAgg(sp.expr) then
            -- 聚合排序键：在整组行上算一次（分组结果每组一行）
            local g = groupRows[i]
            local e2 = { sources = (srcRows and srcRows[i] and srcRows[i].sources) or {}, outer = env.outer }
            self.aggCache = {}
            local aggs = collectAggs(sp.expr, {})
            for _, a in ipairs(aggs) do
              self.aggCache[a] = computeAgg(a, g, env, self)
            end
            v, verr = evalExpr(sp.expr, e2, self)
            self.aggCache = nil
          else
            local src = srcRows and srcRows[i]
            local e2 = { sources = src and src.sources or {}, outer = env.outer }
            v, verr = evalExpr(sp.expr, e2, self)
          end
          if verr then return nil, verr end
          if v == nil then v = NULL end
          sp.keys[i] = v
        end
      end
    end

    table.sort(keyed, function(x, y)
      for _, sp in ipairs(sortSpecs) do
        local vx, vy
        if sp.idx then
          vx, vy = x.r[sp.idx], y.r[sp.idx]
        else
          vx, vy = sp.keys[x.i], sp.keys[y.i]
        end
        if vx ~= NULL or vy ~= NULL then
          if lessForSort(vx, vy, sp.dir) then return true end
          if lessForSort(vy, vx, sp.dir) then return false end
        end
      end
      return x.i < y.i
    end)
    local sorted = {}
    for i, kk in ipairs(keyed) do sorted[i] = kk.r end
    result.rows = sorted
  end

  -- LIMIT / OFFSET
  if stmt.limit then
    local off = stmt.offset or 0
    local out = {}
    for i = 1, stmt.limit do
      local src = result.rows[off + i]
      if not src then break end
      out[i] = src
    end
    result.rows = out
  end

  self.outer = savedOuter
  return result.rows, nil, result.cols
end

-- 对外：执行整条语句，返回 { ok, cols, rows } 或错误对象
function M.execute(stmt, db, NULLV, opts)
  local ctx = newExec(db)
  ctx.NULL = NULLV
  -- 注意：runStmt 返回 rows, err, cols 三个值；pcall 只保留第一个返回值，
  -- 所以这里必须用闭包把三者打包，否则 cols 会丢失。
  local ok, packed = pcall(function()
    local rows, err, cols = ctx:runStmt(stmt, { sources = {}, outer = nil })
    return { rows = rows, err = err, cols = cols }
  end)
  if not ok then
    if opts and opts.debug then
      -- 调试：重新跑一次不带 pcall，让真实栈冒出来
      local rows, err, cols = ctx:runStmt(stmt, { sources = {}, outer = nil })
      return { ok = false, code = "E999", msg = "no-throw?" }
    end
    return { ok = false, code = "E999", msg = "这条查询把台账翻乱了，换个写法试试",
             hint = "关卡已被保护，不会卡住；可以把这条 SQL 反馈给作者" }
  end
  if packed.err then
    return packed.err
  end
  return { ok = true, cols = packed.cols or {}, rows = packed.rows or {} }
end

return M

end)()

