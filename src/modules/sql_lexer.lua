MODS["sql_lexer"] = (function()
local _M = {}
local M = {}

local MAX_LEN = 600

-- UTF-8 单字符长度
local function charLen(s, i)
  local b = s:byte(i)
  if not b then return 0 end
  if b < 0x80 then return 1
  elseif b < 0xE0 then return 2
  elseif b < 0xF0 then return 3
  else return 4 end
end

-- 从字节位置 i 取一个 UTF-8 字符
local function charAt(s, i)
  local n = charLen(s, i)
  if n == 0 then return nil, 0 end
  return s:sub(i, i + n - 1), n
end

-- 字节位置 -> 字符位置（1 基）
local function byteToCharPos(s, bytePos)
  local count, i = 0, 1
  while i < bytePos do
    local _, n = charAt(s, i)
    if n == 0 then break end
    i = i + n
    count = count + 1
  end
  return count + 1
end

M.byteToCharPos = byteToCharPos

local KEYWORDS = {
  SELECT = true, DISTINCT = true, FROM = true, WHERE = true, GROUP = true,
  BY = true, HAVING = true, ORDER = true, LIMIT = true, OFFSET = true,
  JOIN = true, INNER = true, LEFT = true, RIGHT = true, OUTER = true, CROSS = true,
  ON = true, AND = true, OR = true, NOT = true, IN = true, BETWEEN = true,
  LIKE = true, REGEXP = true, IS = true, NULL = true, AS = true,
  CASE = true, WHEN = true, THEN = true, ELSE = true, END = true,
  UNION = true, ALL = true, OVER = true, PARTITION = true,
  ROWS = true, RANGE = true, UNBOUNDED = true, PRECEDING = true,
  FOLLOWING = true, CURRENT = true, ROW = true, ASC = true, DESC = true,
  EXISTS = true, INTERVAL = true, CAST = true, TRUE = true, FALSE = true,
}

M.KEYWORDS = KEYWORDS

-- 危险关键字：出现即 E000
local FORBIDDEN = {
  INSERT = true, UPDATE = true, DELETE = true, DROP = true, ALTER = true,
  CREATE = true, TRUNCATE = true, REPLACE = true, MERGE = true,
  ATTACH = true, PRAGMA = true, EXEC = true, EXECUTE = true,
  GRANT = true, REVOKE = true, LOAD_FILE = true, OUTFILE = true,
  SLEEP = true, BENCHMARK = true, SHUTDOWN = true, COMMIT = true,
  ROLLBACK = true, BEGIN = true, SET = true, INTO = true, DUMPFILE = true,
}

M.FORBIDDEN = FORBIDDEN
M.MAX_LEN = MAX_LEN

-- 多字符运算符，长的在前
local OPS = { "<>", "!=", ">=", "<=", "||", "::" }

-- 只返回错误表本身（与 parser/exec 一致）。tokenize 内部用
-- `return nil, fail(...)` 形成 (nil, err)，调用方 `local t, err = ...` 正确接住。
local function fail(code, msg, pos, hint)
  return { ok = false, code = code, msg = msg, pos = pos, hint = hint }
end

--[[
  返回 tokens, err
  token = { t = "word"|"num"|"str"|"op"|"sym"|"null", v = value, pos = charPos, raw = 原文 }
]]
function M.tokenize(sql)
  if type(sql) ~= "string" then
    return nil, fail("E001", "输入不是文本")
  end
  -- 长度按字符计
  local charCount = 0
  do
    local i = 1
    while i <= #sql do
      local _, n = charAt(sql, i)
      if n == 0 then break end
      i = i + n
      charCount = charCount + 1
    end
  end
  if charCount > MAX_LEN then
    return nil, fail("E006", "这条查询太长了", nil,
      ("一次只写一条查询（当前 %d 个字符，上限 %d）"):format(charCount, MAX_LEN))
  end

  local toks = {}
  local i = 1
  local n = #sql

  while i <= n do
    local c = sql:sub(i, i)

    -- 空白
    if c:match("%s") then
      i = i + 1

    -- 注释：本引擎不支持注释，必须明确报错。
    -- 之前没有这一支，`SELECT 1 -- 1` 会被当成 1 - (-1) 静默算成 2，
    -- 教学场景里这是最危险的一类失败（不报错但算错）。
    elseif c == "-" and sql:sub(i + 1, i + 1) == "-" then
      return nil, fail("E001", "本引擎不支持注释（-- 或 /* */）",
        byteToCharPos(sql, i),
        "把注释删掉再运行；注释里的文字会被当成 SQL 的一部分")
    elseif c == "/" and sql:sub(i + 1, i + 1) == "*" then
      return nil, fail("E001", "本引擎不支持注释（-- 或 /* */）",
        byteToCharPos(sql, i),
        "把注释删掉再运行；注释里的文字会被当成 SQL 的一部分")

    -- 单引号字符串
    elseif c == "'" then
      local startByte = i
      local j = i + 1
      local buf = {}
      local closed = false
      while j <= n do
        local cj = sql:sub(j, j)
        if cj == "'" then
          if sql:sub(j + 1, j + 1) == "'" then
            buf[#buf + 1] = "'"
            j = j + 2
          else
            closed = true
            j = j + 1
            break
          end
        else
          local ch, cl = charAt(sql, j)
          if cl == 0 then break end
          buf[#buf + 1] = ch
          j = j + cl
        end
      end
      if not closed then
        return nil, fail("E001", "引号没有闭合，字符串少了结尾的单引号",
          byteToCharPos(sql, startByte),
          "输入框里的引号建议用预设按钮插入")
      end
      toks[#toks + 1] = {
        t = "str", v = table.concat(buf), pos = byteToCharPos(sql, startByte),
        raw = sql:sub(startByte, j - 1),
      }
      i = j

    -- 反引号标识符（MySQL 风格）
    elseif c == "`" then
      local startByte = i
      local j = i + 1
      local buf = {}
      local closed = false
      while j <= n do
        local cj = sql:sub(j, j)
        if cj == "`" then closed = true; j = j + 1; break end
        local ch, cl = charAt(sql, j)
        if cl == 0 then break end
        buf[#buf + 1] = ch
        j = j + cl
      end
      if not closed then
        return nil, fail("E001", "反引号没有闭合", byteToCharPos(sql, startByte),
          "标识符也可以用普通写法，不用反引号")
      end
      toks[#toks + 1] = {
        t = "word", v = table.concat(buf), pos = byteToCharPos(sql, startByte),
        quoted = true, raw = sql:sub(startByte, j - 1),
      }
      i = j

    -- 数字
    elseif c:match("%d") or (c == "." and sql:sub(i + 1, i + 1):match("%d")) then
      local startByte = i
      local j = i
      local seenDot = false
      while j <= n do
        local cj = sql:sub(j, j)
        if cj:match("%d") then
          j = j + 1
        elseif cj == "." and not seenDot then
          seenDot = true
          j = j + 1
        else
          break
        end
      end
      local raw = sql:sub(startByte, j - 1)
      local num = tonumber(raw)
      if not num then
        return nil, fail("E001", "数字写得不太对：" .. raw, byteToCharPos(sql, startByte))
      end
      toks[#toks + 1] = { t = "num", v = num, pos = byteToCharPos(sql, startByte), raw = raw }
      i = j

    -- 标识符 / 关键字：ASCII 字母数字下划线，或非 ASCII（中文等）
    else
      local ch, cl = charAt(sql, i)
      local b = sql:byte(i)
      local isAsciiWord = (b and (b < 0x80) and (ch:match("[%a_]")))
      local isNonAscii = (b and b >= 0x80)

      if isAsciiWord or isNonAscii then
        local startByte = i
        local j = i
        while j <= n do
          local bj = sql:byte(j)
          if bj and bj < 0x80 then
            local cj = sql:sub(j, j)
            if cj:match("[%w_]") then
              j = j + 1
            else
              break
            end
          else
            local _, cj = charAt(sql, j)
            if cj == 0 then break end
            j = j + cj
          end
        end
        local word = sql:sub(startByte, j - 1)
        local up = word:upper()
        local pos = byteToCharPos(sql, startByte)
        if KEYWORDS[up] then
          toks[#toks + 1] = { t = "kw", v = up, pos = pos, raw = word }
        else
          toks[#toks + 1] = { t = "word", v = word, pos = pos, raw = word }
        end
        i = j

      -- 运算符
      elseif c == "=" or c == ">" or c == "<" or c == "!" or c == "|" or c == ":" then
        local matched = nil
        for _, op in ipairs(OPS) do
          if sql:sub(i, i + #op - 1) == op then
            matched = op
            break
          end
        end
        if matched then
          toks[#toks + 1] = { t = "op", v = matched, pos = byteToCharPos(sql, i), raw = matched }
          i = i + #matched
        elseif c == "=" or c == ">" or c == "<" then
          toks[#toks + 1] = { t = "op", v = c, pos = byteToCharPos(sql, i), raw = c }
          i = i + 1
        else
          return nil, fail("E001", "不认识的符号 " .. c, byteToCharPos(sql, i),
            "判断不等请用 <> 或 !=")
        end

      -- 符号
      elseif c == "(" or c == ")" or c == "," or c == "*" or c == ";" then
        toks[#toks + 1] = { t = "sym", v = c, pos = byteToCharPos(sql, i), raw = c }
        i = i + 1

      elseif c == "." then
        toks[#toks + 1] = { t = "sym", v = ".", pos = byteToCharPos(sql, i), raw = "." }
        i = i + 1

      elseif c == "+" or c == "-" or c == "/" or c == "%" then
        toks[#toks + 1] = { t = "op", v = c, pos = byteToCharPos(sql, i), raw = c }
        i = i + 1

      else
        return nil, fail("E001", "不认识的字符：" .. ch, byteToCharPos(sql, i),
          "只支持 SELECT 查询语句，别写注释或其它符号")
      end
    end
  end

  return toks
end

--[[ 安全预检：危险关键字 / 多语句 / 括号深度 ]]
-- 成功返回 true；失败返回 err 表（单个值，方便调用方 if safe ~= true then return err end）
function M.safety(toks)
  local semis = 0
  local parenDepth, maxParen = 0, 0
  for k, t in ipairs(toks) do
    if t.t == "sym" and t.v == ";" then
      semis = semis + 1
      -- 分号只能在末尾
      if k ~= #toks then
        return { ok = false, code = "E000", msg = "一次只能查一条，分号后面还有内容",
                 pos = t.pos, hint = "把分号后面的内容删掉" }
      end
    end
    if t.t == "sym" and t.v == "(" then
      parenDepth = parenDepth + 1
      if parenDepth > maxParen then maxParen = parenDepth end
    elseif t.t == "sym" and t.v == ")" then
      if parenDepth > 0 then parenDepth = parenDepth - 1 end
    end
    -- 反引号标识符（quoted=true）是被显式转义的列名/表名，不是 SQL 关键字，
    -- 跳过黑名单：`update` 作为列名是合法的，不该被当成 UPDATE 语句拦掉。
    if (t.t == "kw" or t.t == "word") and not t.quoted then
      local up = t.v:upper()
      if FORBIDDEN[up] then
        -- REPLACE(str, from, to) 是标量函数，不是 REPLACE INTO 语句：
        -- 后面紧跟左括号时放行，避免把合法的字符串替换函数误判为写操作。
        local nx = toks[k + 1]
        local isFuncCall = (up == "REPLACE" and nx and nx.t == "sym" and nx.v == "(")
        if not isFuncCall then
          return { ok = false, code = "E000",
                   msg = "委托簿只接受查询（SELECT），台账不能被改动",
                   pos = t.pos, hint = up .. " 这类写法在这里不会执行" }
        end
      end
    end
  end
  if semis > 1 then
    return { ok = false, code = "E000", msg = "一次只能查一条" }
  end
  if maxParen > 8 then
    return { ok = false, code = "E006", msg = "括号套得太深了", pos = nil,
             hint = ("当前最深 %d 层，上限 8 层；把括号减少几层，或者拆成两步查"):format(maxParen) }
  end
  return true
end

return M

end)()

