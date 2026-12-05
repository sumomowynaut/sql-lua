MODS["sql_parser"] = (function()
local _M = {}
local M = {}

-- 只返回错误表本身。调用方统一写 `local ast, err = parse(...)`，
-- 若这里返回 (nil, err) 两个值，`return nil, fail(...)` 会展开成
-- `nil, nil, err`，让调用方的 err 变成 nil、值落到错误位置。
local function fail(code, msg, pos, hint)
  return { ok = false, code = code, msg = msg, pos = pos, hint = hint }
end

local MAX_DEPTH = 24

-- 聚合函数名（用于判断是否聚合查询）
M.AGG_FUNCS = {
  COUNT = true, SUM = true, AVG = true, MAX = true, MIN = true,
  GROUP_CONCAT = true,
}

-- 标量函数名（白名单；不在表里的函数名报 E002，避免拼错函数静默返回 nil）
M.SCALAR_FUNCS = {
  ABS = true, CEIL = true, CEILING = true, FLOOR = true, ROUND = true,
  MOD = true, POWER = true, SQRT = true,
  LENGTH = true, CHAR_LENGTH = true, UPPER = true, LOWER = true,
  TRIM = true, LTRIM = true, RTRIM = true, CONCAT = true,
  SUBSTRING = true, SUBSTR = true, LEFT = true, RIGHT = true,
  REPLACE = true, SUBSTRING_INDEX = true,
  DAY = true, MONTH = true, YEAR = true, DAYOFMONTH = true,
  DATE = true, DATE_ADD = true, DATE_SUB = true, DATEDIFF = true,
  DATE_FORMAT = true, WEEKDAY = true, DAYOFWEEK = true,
  IF = true, IFNULL = true, COALESCE = true, NULLIF = true,
}

-- 窗口函数
M.WINDOW_FUNCS = {
  ROW_NUMBER = true, RANK = true, DENSE_RANK = true,
  SUM = true, AVG = true, COUNT = true, MAX = true, MIN = true,
}

function M.parse(toks)
  local p = 1
  local depth = 0        -- 子查询嵌套深度
  local parenDepth = 0   -- 括号嵌套深度（含分组括号）
  local n = #toks

  local function peek(k) return toks[p + (k or 0)] end
  local function take()
    local t = toks[p]
    if t then p = p + 1 end
    return t
  end
  local function isKw(v, k)
    local t = peek(k)
    return t and t.t == "kw" and t.v == v
  end
  local function takeKw(v)
    if not isKw(v) then
      local t = peek()
      return nil, fail("E002", "这里应该写 " .. v, t and t.pos,
        "语法模板：SELECT 列名 FROM 表名")
    end
    return take()
  end
  local function isSym(v, k)
    local t = peek(k)
    return t and t.t == "sym" and t.v == v
  end
  local function isOp(v, k)
    local t = peek(k)
    return t and t.t == "op" and t.v == v
  end
  local function isOpAny(k)
    local t = peek(k)
    return t and t.t == "op"
  end

  local parseExpr, parseSelectStmt, parseAdd

  -- ---------- 基础项 ----------
  local function parsePrimary()
    local t = peek()
    if not t then
      return nil, fail("E002", "表达式不完整，这里缺了内容")
    end

    -- 括号：可能是子查询或分组表达式
    if t.t == "sym" and t.v == "(" then
      parenDepth = parenDepth + 1
      if parenDepth > MAX_DEPTH then
        return nil, fail("E006", "括号套得太深了", t.pos,
          "把括号减少几层，或者拆成两步查")
      end
      take()
      if isKw("SELECT") then
        local sub, err = parseSelectStmt()
        if err then return nil, err end
        local close = peek()
        if not (close and close.t == "sym" and close.v == ")") then
          return nil, fail("E002", "括号没有配对", close and close.pos,
            "子查询后面要补一个右括号")
        end
        take()
        parenDepth = parenDepth - 1
        return { k = "subquery", query = sub, pos = t.pos }
      end
      local e, err = parseExpr()
      if err then return nil, err end
      local close = peek()
      if not (close and close.t == "sym" and close.v == ")") then
        return nil, fail("E002", "括号没有配对", close and close.pos,
          "这里要补一个右括号")
      end
      take()
      parenDepth = parenDepth - 1
      return e
    end

    -- 数字 / 字符串
    if t.t == "num" then
      take()
      return { k = "lit", v = t.v, vtype = "num", pos = t.pos }
    end
    if t.t == "str" then
      take()
      return { k = "lit", v = t.v, vtype = "str", pos = t.pos }
    end

    -- INTERVAL n UNIT（用于 DATE_ADD / DATE_SUB）
    if t.t == "kw" and t.v == "INTERVAL" then
      take()
      local n, err = parseAdd()
      if err then return nil, err end
      local u = peek()
      -- 单位在词法层是 word（DAY 等不是保留字，也可能是列名），
      -- 这里接受 word 或 kw
      local unit = nil
      if u and (u.t == "word" or u.t == "kw") then
        local up = u.v:upper()
        if up == "DAY" or up == "MONTH" or up == "YEAR" or up == "HOUR"
           or up == "MINUTE" or up == "SECOND" or up == "WEEK" then
          unit = up
          take()
        end
      end
      if not unit then
        return nil, fail("E002", "INTERVAL 后面要写单位（DAY / MONTH / YEAR）", u and u.pos,
          "例如 INTERVAL 1 DAY")
      end
      return { k = "interval", n = n, unit = unit, pos = t.pos }
    end

    -- NULL / TRUE / FALSE
    if t.t == "kw" and (t.v == "NULL" or t.v == "TRUE" or t.v == "FALSE") then
      take()
      if t.v == "NULL" then
        return { k = "null", pos = t.pos }
      end
      return { k = "lit", v = (t.v == "TRUE"), vtype = "bool", pos = t.pos }
    end

    -- CASE WHEN ... END
    if t.t == "kw" and t.v == "CASE" then
      take()
      local base = nil
      if not isKw("WHEN") then
        local b, err = parseExpr()
        if err then return nil, err end
        base = b
      end
      local whens = {}
      while isKw("WHEN") do
        local wpos = take().pos
        local cond, err = parseExpr()
        if err then return nil, err end
        local _, e2 = takeKw("THEN")
        if e2 then return nil, e2 end
        local val, err2 = parseExpr()
        if err2 then return nil, err2 end
        whens[#whens + 1] = { cond = cond, val = val, pos = wpos }
      end
      local els = nil
      if isKw("ELSE") then
        take()
        local e3, err = parseExpr()
        if err then return nil, err end
        els = e3
      end
      local _, e4 = takeKw("END")
      if e4 then return nil, e4 end
      return { k = "case", base = base, whens = whens, els = els, pos = t.pos }
    end

    -- EXISTS ( subquery )
    if t.t == "kw" and t.v == "EXISTS" then
      take()
      local open = peek()
      if not (open and open.t == "sym" and open.v == "(") then
        return nil, fail("E002", "EXISTS 后面要跟一个括号里的子查询", open and open.pos)
      end
      take()
      if not isKw("SELECT") then
        return nil, fail("E002", "EXISTS 括号里必须是 SELECT 子查询", peek() and peek().pos)
      end
      local sub, err = parseSelectStmt()
      if err then return nil, err end
      local close = peek()
      if not (close and close.t == "sym" and close.v == ")") then
        return nil, fail("E002", "括号没有配对", close and close.pos)
      end
      take()
      return { k = "exists", query = sub, pos = t.pos }
    end

    -- CAST(expr AS type)
    if t.t == "kw" and t.v == "CAST" then
      take()
      local open = peek()
      if not (open and open.t == "sym" and open.v == "(") then
        return nil, fail("E002", "CAST 后面要跟括号", open and open.pos,
          "写法：CAST(表达式 AS 类型)")
      end
      take()
      local inner, ierr = parseExpr()
      if ierr then return nil, ierr end
      local _, eas = takeKw("AS")
      if eas then return nil, eas end
      local ty = peek()
      if not (ty and (ty.t == "word" or ty.t == "kw")) then
        return nil, fail("E002", "CAST 的 AS 后面要写类型", ty and ty.pos,
          "常用类型：CHAR / SIGNED / UNSIGNED / DECIMAL / DATE")
      end
      take()
      local tname = ty.v:upper()
      local targs = nil
      -- 带长度的类型：CHAR(20) / DECIMAL(10,2)
      if isSym("(") then
        take()
        targs = {}
        while true do
          local nm = peek()
          if not (nm and nm.t == "num") then
            return nil, fail("E002", "类型括号里要写数字", nm and nm.pos)
          end
          take()
          targs[#targs + 1] = nm.v
          if isSym(",") then take() else break end
        end
        local closeT = peek()
        if not (closeT and closeT.t == "sym" and closeT.v == ")") then
          return nil, fail("E002", "类型括号没有配对", closeT and closeT.pos)
        end
        take()
      end
      local close = peek()
      if not (close and close.t == "sym" and close.v == ")") then
        return nil, fail("E002", "CAST 括号没有配对", close and close.pos)
      end
      take()
      return { k = "cast", e = inner, target = tname, targetArgs = targs, pos = t.pos }
    end

    -- 标识符：列引用或函数调用
    -- LEFT / RIGHT 在词法层是 JOIN 关键字；只有后面紧跟 "(" 时才当字符串函数。
    local isKwordFunc = (t.t == "kw" and (t.v == "LEFT" or t.v == "RIGHT")
      and peek(1) and peek(1).t == "sym" and peek(1).v == "(")
    if t.t == "word" or isKwordFunc then
      take()
      local name = t.v

      -- 函数调用
      if isSym("(") then
        take()
        local up = name:upper()
        local isAgg = M.AGG_FUNCS[up] == true
        local isScalar = M.SCALAR_FUNCS[up] == true
        local isWindow = M.WINDOW_FUNCS[up] == true
        if not (isAgg or isScalar or isWindow) then
          return nil, fail("E002", "不认识函数「" .. name .. "」", t.pos,
            "本题用到的函数在知识点卡里都有；拼写要和模板一致")
        end

        local args = {}
        if isSym("*") then
          take()
          args[#args + 1] = { k = "star", pos = t.pos }
        elseif not isSym(")") then
          if isKw("DISTINCT") then
            take()
            local e, err = parseExpr()
            if err then return nil, err end
            e.distinctArg = true
            args[#args + 1] = e
          else
            while true do
              local e, err = parseExpr()
              if err then return nil, err end
              args[#args + 1] = e
              if isSym(",") then take() else break end
            end
          end
        end        local close = peek()
        if not (close and close.t == "sym" and close.v == ")") then
          return nil, fail("E002", "函数括号没有配对", close and close.pos,
            name .. "( 后面要补一个右括号")
        end
        take()

        local node = {
          k = "func", name = up, rawName = name, args = args,
          -- 聚合函数在没有 OVER 时才是聚合；MAX/MIN/SUM/AVG/COUNT 同时也是
          -- 窗口函数名，这里先按聚合标记，遇到 OVER 再改判为窗口。
          isAgg = isAgg, pos = t.pos,
        }

        -- OVER ( window_spec )
        if isKw("OVER") then
          take()
          local o = peek()
          if not (o and o.t == "sym" and o.v == "(") then
            return nil, fail("E002", "OVER 后面要跟括号", o and o.pos)
          end
          take()
          local spec = { partition = {}, order = {}, frame = nil }
          if isKw("PARTITION") then
            take()
            local _, e = takeKw("BY")
            if e then return nil, e end
            while true do
              local ex, err = parseExpr()
              if err then return nil, err end
              spec.partition[#spec.partition + 1] = ex
              if isSym(",") then take() else break end
            end
          end
          if isKw("ORDER") then
            take()
            local _, e = takeKw("BY")
            if e then return nil, e end
            while true do
              local ex, err = parseExpr()
              if err then return nil, err end
              local dir = "ASC"
              if isKw("DESC") then take(); dir = "DESC"
              elseif isKw("ASC") then take() end
              spec.order[#spec.order + 1] = { expr = ex, dir = dir }
              if isSym(",") then take() else break end
            end
          end
          local frameMode = nil
          if isKw("ROWS") or isKw("RANGE") then
            frameMode = take().v  -- "ROWS" | "RANGE"
            if isKw("BETWEEN") then
              take()
              local function bound()
                if isKw("UNBOUNDED") then
                  take()
                  if isKw("PRECEDING") then take(); return { kind = "unbounded_preceding" } end
                  if isKw("FOLLOWING") then take(); return { kind = "unbounded_following" } end
                  return nil, fail("E002", "UNBOUNDED 后面要写 PRECEDING 或 FOLLOWING")
                end
                if isKw("CURRENT") then
                  take()
                  local _, e = takeKw("ROW")
                  if e then return nil, e end
                  return { kind = "current_row" }
                end
                local e, err = parseExpr()
                if err then return nil, err end
                if isKw("PRECEDING") then take(); return { kind = "preceding", n = e } end
                if isKw("FOLLOWING") then take(); return { kind = "following", n = e } end
                return nil, fail("E002", "这里要写 PRECEDING 或 FOLLOWING")
              end
              local b1, e1 = bound()
              if e1 then return nil, e1 end
              local _, e2 = takeKw("AND")
              if e2 then return nil, e2 end
              local b2, e3 = bound()
              if e3 then return nil, e3 end
              spec.frame = { mode = frameMode, from = b1, to = b2 }
            else
              local b, err = bound()
              if err then return nil, err end
              spec.frame = { mode = frameMode, from = b, to = { kind = "current_row" } }
            end
          end
          local close = peek()
          if not (close and close.t == "sym" and close.v == ")") then
            return nil, fail("E002", "OVER 括号没有配对", close and close.pos)
          end
          take()
          node.isWindow = true
          node.isAgg = false
          node.over = spec
        end

        return node
      end

      -- 列引用：a.col
      if isSym(".") then
        take()
        local c = peek()
        -- a.* ：表限定星号，等价于只展开该表的列
        if c and c.t == "sym" and c.v == "*" then
          take()
          return { k = "tstar", table = name, pos = t.pos }
        end
        if not (c and (c.t == "word" or c.t == "kw")) then
          return nil, fail("E002", "点号后面要写列名", c and c.pos)
        end
        take()
        return { k = "col", table = name, name = c.v, pos = t.pos }
      end

      return { k = "col", table = nil, name = name, pos = t.pos }
    end

    return nil, fail("E002", "这里看不懂：" .. tostring(t.raw or t.v), t.pos,
      "语法模板：SELECT 列名 FROM 表名")
  end

  -- ---------- 一元 / 乘除 / 加减 ----------
  local function parseUnary()
    if isOp("-") then
      take()
      local e, err = parseUnary()
      if err then return nil, err end
      return { k = "neg", e = e }
    end
    if isOp("+") then
      take()
      return parseUnary()
    end
    return parsePrimary()
  end

  -- 乘号在词法层是 sym "*"（和 SELECT * / COUNT(*) 同一个 token），
  -- 除号取模是 op。这里两种都要认，否则 a * b 会被当成「查询末尾多余内容」。
  local function isMulOp()
    local t = peek()
    if not t then return false end
    if t.t == "sym" and t.v == "*" then return true end
    if t.t == "op" and (t.v == "/" or t.v == "%") then return true end
    return false
  end

  local function parseMul()
    local left, err = parseUnary()
    if err then return nil, err end
    while isMulOp() do
      local op = take().v
      local right, e = parseUnary()
      if e then return nil, e end
      left = { k = "bin", op = op, a = left, b = right }
    end
    return left
  end

  function parseAdd()
    local left, err = parseMul()
    if err then return nil, err end
    while isOp("+") or isOp("-") do
      local op = take().v
      local right, e = parseMul()
      if e then return nil, e end
      left = { k = "bin", op = op, a = left, b = right }
    end
    return left
  end

  -- ---------- 谓词 ----------
  local function parsePredicate()
    -- NOT EXISTS / NOT IN / NOT BETWEEN / NOT LIKE / NOT REGEXP
    if isKw("NOT") then
      local la = peek(1)
      if la and la.t == "kw" and (la.v == "EXISTS" or la.v == "IN" or la.v == "BETWEEN"
          or la.v == "LIKE" or la.v == "REGEXP") then
        take()
        local node, err = parsePredicate()
        if err then return nil, err end
        node.neg = not node.neg
        return node
      end
    end

    if isKw("EXISTS") then
      local e, err = parsePrimary()
      if err then return nil, err end
      return e
    end

    local left, err = parseAdd()
    if err then return nil, err end

    -- IS [NOT] NULL
    if isKw("IS") then
      take()
      local neg = false
      if isKw("NOT") then take(); neg = true end
      local t = peek()
      if not (t and t.t == "kw" and (t.v == "NULL" or t.v == "TRUE" or t.v == "FALSE")) then
        return nil, fail("E002", "IS 后面要写 NULL（或 NOT NULL）", t and t.pos)
      end
      take()
      if t.v == "NULL" then
        return { k = "isnull", e = left, neg = neg }
      end
      return { k = "isbool", e = left, val = (t.v == "TRUE"), neg = neg }
    end

    -- NOT IN / IN
    local neg = false
    local save = p
    if isKw("NOT") then
      take()
      neg = true
    end
    if isKw("IN") then
      take()
      local open = peek()
      if not (open and open.t == "sym" and open.v == "(") then
        return nil, fail("E002", "IN 后面要跟括号里的列表", open and open.pos)
      end
      take()
      if isKw("SELECT") then
        local sub, e = parseSelectStmt()
        if e then return nil, e end
        local close = peek()
        if not (close and close.t == "sym" and close.v == ")") then
          return nil, fail("E002", "括号没有配对", close and close.pos)
        end
        take()
        return { k = "in", e = left, sub = sub, neg = neg }
      end
      local list = {}
      while true do
        local item, e = parseExpr()
        if e then return nil, e end
        list[#list + 1] = item
        if isSym(",") then take() else break end
      end
      local close = peek()
      if not (close and close.t == "sym" and close.v == ")") then
        return nil, fail("E002", "IN 的括号没有配对", close and close.pos)
      end
      take()
      return { k = "in", e = left, list = list, neg = neg }
    end
    if neg then p = save end

    -- BETWEEN
    neg = false
    save = p
    if isKw("NOT") then take(); neg = true end
    if isKw("BETWEEN") then
      take()
      local lo, e = parseAdd()
      if e then return nil, e end
      local _, e2 = takeKw("AND")
      if e2 then return nil, e2 end
      local hi, e3 = parseAdd()
      if e3 then return nil, e3 end
      return { k = "between", e = left, lo = lo, hi = hi, neg = neg }
    end
    if neg then p = save end

    -- LIKE / REGEXP
    neg = false
    save = p
    if isKw("NOT") then take(); neg = true end
    if isKw("LIKE") or isKw("REGEXP") then
      local op = take().v
      local pat, e = parseAdd()
      if e then return nil, e end
      return { k = "like", op = op, e = left, pat = pat, neg = neg }
    end
    if neg then p = save end

    -- 比较运算符：只接受六个比较符。
    -- 之前用 isOpAny() 全盘接收，`1 || 2` 会被当成比较运算、在 exec 里掉出分支返回 NULL，
    -- 静默给出错误结果。现在不认识的运算符在这里就报错。
    local CMP_OPS = { ["="] = true, ["<>"] = true, ["!="] = true,
                      [">"] = true, ["<"] = true, [">="] = true, ["<="] = true }
    local opTok = peek()
    if opTok and opTok.t == "op" then
      if not CMP_OPS[opTok.v] then
        return nil, fail("E002", "不支持的运算符：" .. tostring(opTok.v), opTok.pos,
          "比较请用 = <> != > < >= <=；字符串拼接请用 CONCAT(a, b)")
      end
      take()
      local right, e = parseAdd()
      if e then return nil, e end
      return { k = "cmp", op = opTok.v, a = left, b = right }
    end

    return left
  end

  local function parseNot()
    if isKw("NOT") then
      local la = peek(1)
      if not (la and la.t == "kw" and (la.v == "EXISTS" or la.v == "IN"
          or la.v == "BETWEEN" or la.v == "LIKE" or la.v == "REGEXP")) then
        take()
        local e, err = parseNot()
        if err then return nil, err end
        return { k = "not", e = e }
      end
    end
    return parsePredicate()
  end

  local function parseAnd()
    local left, err = parseNot()
    if err then return nil, err end
    while isKw("AND") do
      take()
      local right, e = parseNot()
      if e then return nil, e end
      left = { k = "and", a = left, b = right }
    end
    return left
  end

  parseExpr = function()
    local left, err = parseAnd()
    if err then return nil, err end
    while isKw("OR") do
      take()
      local right, e = parseAnd()
      if e then return nil, e end
      left = { k = "or", a = left, b = right }
    end
    return left
  end

  -- ---------- FROM / JOIN ----------
  local function parseTableRef()
    local t = peek()
    if not t then
      return nil, fail("E002", "FROM 后面要写台账名")
    end

    -- 派生表 ( SELECT ... ) alias
    if t.t == "sym" and t.v == "(" then
      take()
      if not isKw("SELECT") then
        return nil, fail("E002", "括号里必须是 SELECT 子查询", peek() and peek().pos)
      end
      local sub, err = parseSelectStmt()
      if err then return nil, err end
      local close = peek()
      if not (close and close.t == "sym" and close.v == ")") then
        return nil, fail("E002", "括号没有配对", close and close.pos)
      end
      take()
      -- 别名（派生表必须有）
      local alias = nil
      if isKw("AS") then
        take()
        local a = peek()
        if a and a.t == "word" then take(); alias = a.v end
      elseif peek() and peek().t == "word" then
        alias = take().v
      end
      if not alias then
        return nil, fail("E002", "派生表（括号里的子查询）后面必须起个别名", t.pos,
          "写成 ) t 这样，给括号里的结果起个名字")
      end      return { kind = "derived", query = sub, alias = alias }
    end

    if t.t ~= "word" then
      return nil, fail("E002", "FROM 后面要写台账名", t.pos)
    end
    take()
    local name = t.v
    local alias = nil
    if isKw("AS") then
      take()
      local a = peek()
      if a and a.t == "word" then take(); alias = a.v end
    elseif peek() and peek().t == "word" and not (peek().t == "kw") then
      alias = take().v
    end
    return { kind = "table", name = name, alias = alias }
  end

  local function parseFrom()
    local refs = {}
    local base, err = parseTableRef()
    if err then return nil, err end
    refs[1] = { join = nil, ref = base }

    while true do
      local joinType = nil
      if isKw("JOIN") then
        take()
        joinType = "INNER"
      elseif isKw("INNER") then
        take()
        local _, e = takeKw("JOIN")
        if e then return nil, e end
        joinType = "INNER"
      elseif isKw("LEFT") then
        take()
        if isKw("OUTER") then take() end
        local _, e = takeKw("JOIN")
        if e then return nil, e end
        joinType = "LEFT"
      elseif isKw("RIGHT") then
        take()
        if isKw("OUTER") then take() end
        local _, e = takeKw("JOIN")
        if e then return nil, e end
        joinType = "RIGHT"
      elseif isKw("CROSS") then
        take()
        local _, e = takeKw("JOIN")
        if e then return nil, e end
        joinType = "CROSS"
      elseif isSym(",") then
        -- 逗号连接等价 INNER JOIN
        take()
        joinType = "INNER"
      else
        break
      end

      local ref, e1 = parseTableRef()
      if e1 then return nil, e1 end
      local on = nil
      if isKw("ON") then
        take()
        local ex, e2 = parseExpr()
        if e2 then return nil, e2 end
        on = ex
      elseif joinType ~= "INNER" and joinType ~= "CROSS" then
        return nil, fail("E002", "JOIN 后面要写 ON 连接条件", peek() and peek().pos,
          "语法模板：JOIN 表名 ON 表1.列 = 表2.列")
      end
      refs[#refs + 1] = { join = joinType, ref = ref, on = on }
    end
    return refs
  end

  -- ---------- SELECT 核心 ----------
  local function parseSelectCore()
    local t0 = peek()
    if not (t0 and t0.t == "kw" and t0.v == "SELECT") then
      return nil, fail("E002", "查询要从 SELECT 开始", t0 and t0.pos,
        "语法模板：SELECT 列名 FROM 表名")
    end
    take()

    local core = { kind = "select", distinct = false }

    if isKw("DISTINCT") then
      take()
      core.distinct = true
    end

    -- select list
    core.items = {}
    if isSym("*") then
      take()
      core.items[1] = { star = true }
    else
      while true do
        local t = peek()
        if not t then
          return nil, fail("E002", "SELECT 后面要写列名或 *")
        end
        if t.t == "kw" and t.v == "FROM" then
          return nil, fail("E002", "SELECT 后面没写列名就写了 FROM", t.pos,
            "SELECT 和 FROM 之间要写列名，或者写 *")
        end
        local e, err = parseExpr()
        if err then return nil, err end
        -- a.* 在 select 列表里等价于星号（限定到该表），不带别名
        if e.k == "tstar" then
          core.items[#core.items + 1] = { star = true, starTable = e.table }
        else
          local item = { expr = e }
          if isKw("AS") then
            take()
            local a = peek()
            if not (a and (a.t == "word" or a.t == "str")) then
              return nil, fail("E002", "AS 后面要写别名", a and a.pos)
            end
            take()
            item.alias = a.v
          elseif peek() and peek().t == "word" then
            item.alias = take().v
          end
          core.items[#core.items + 1] = item
        end
        if isSym(",") then take() else break end
      end
    end

    -- FROM（SELECT 1 这类无表查询也允许，FROM 变为可选）
    if isKw("FROM") then
      take()
      local refs, err = parseFrom()
      if err then return nil, err end
      core.from = refs
    else
      core.from = nil   -- 无表查询
    end

    -- WHERE
    if isKw("WHERE") then
      take()
      local ex, e = parseExpr()
      if e then return nil, e end
      core.where = ex
    end

    -- GROUP BY
    if isKw("GROUP") then
      take()
      local _, e = takeKw("BY")
      if e then return nil, e end
      core.groupBy = {}
      while true do
        local ex, err2 = parseExpr()
        if err2 then return nil, err2 end
        core.groupBy[#core.groupBy + 1] = ex
        if isSym(",") then take() else break end
      end
    end

    -- HAVING
    if isKw("HAVING") then
      take()
      local ex, e = parseExpr()
      if e then return nil, e end
      core.having = ex
    end

    return core
  end

  -- ---------- 完整语句 ----------
  parseSelectStmt = function()
    depth = depth + 1
    if depth > MAX_DEPTH then
      return nil, fail("E006", "子查询套得太深了", peek() and peek().pos,
        "把嵌套拆开，一步一步查")
    end

    local first, err = parseSelectCore()
    if err then return nil, err end
    local unions = { { core = first, op = nil } }

    while isKw("UNION") do
      take()
      local op = "UNION"
      if isKw("ALL") then take(); op = "UNION ALL" end
      local nextCore, e = parseSelectCore()
      if e then return nil, e end
      unions[#unions + 1] = { core = nextCore, op = op }
    end

    local stmt = { kind = "stmt", unions = unions }

    -- 顶层 ORDER BY
    if isKw("ORDER") then
      take()
      local _, e = takeKw("BY")
      if e then return nil, e end
      stmt.orderBy = {}
      while true do
        local ex, err2 = parseExpr()
        if err2 then return nil, err2 end
        local dir = "ASC"
        if isKw("DESC") then take(); dir = "DESC"
        elseif isKw("ASC") then take() end
        stmt.orderBy[#stmt.orderBy + 1] = { expr = ex, dir = dir }
        if isSym(",") then take() else break end
      end
    end

    -- LIMIT
    if isKw("LIMIT") then
      take()
      local t = peek()
      -- 支持负数/小数检测：可能是 op '-' 后面跟数字
      local negSign = false
      if t and t.t == "op" and t.v == "-" then
        negSign = true
        take()
        t = peek()
      end
      if not (t and t.t == "num") then
        return nil, fail("E002", "LIMIT 后面要写行数（正整数）", t and t.pos)
      end
      take()
      local limVal = t.v
      if negSign then limVal = -limVal end
      if limVal < 0 then
        return nil, fail("E002", "LIMIT 不能是负数", t.pos, "写一个正整数，比如 LIMIT 2")
      end
      if limVal ~= math.floor(limVal) then
        return nil, fail("E002", "LIMIT 必须是整数", t.pos, "写整数，比如 LIMIT 2")
      end
      stmt.limit = math.floor(limVal)
      if isSym(",") then
        -- MySQL 的 LIMIT offset, count：第一个数是偏移，第二个才是行数
        take()
        local c = peek()
        if not (c and c.t == "num" and c.v >= 0 and c.v == math.floor(c.v)) then
          return nil, fail("E002", "LIMIT 偏移, 行数 里的行数要写非负整数", c and c.pos,
            "例如 LIMIT 5, 10 表示跳过前 5 行再取 10 行")
        end
        take()
        stmt.offset = stmt.limit
        stmt.limit = math.floor(c.v)
      elseif isKw("OFFSET") then
        take()
        local o = peek()
        if not (o and o.t == "num" and o.v >= 0) then
          return nil, fail("E002", "OFFSET 后面要写非负整数", o and o.pos)
        end
        take()
        stmt.offset = math.floor(o.v)
      end
    end

    depth = depth - 1
    return stmt
  end

  local stmt, err = parseSelectStmt()
  if err then return nil, err end

  if isSym(";") then take() end
  local rest = peek()
  if rest then
    return nil, fail("E002", "查询末尾还有看不懂的内容：" .. tostring(rest.raw or rest.v),
      rest.pos, "一条查询写完就结束，不用接别的东西")
  end

  return stmt
end

return M

end)()

