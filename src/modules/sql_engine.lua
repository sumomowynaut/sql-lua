MODS["sql_engine"] = (function()
local _M = {}
local lexer = myRequire("sql_lexer")
local parser = myRequire("sql_parser")
local exec = myRequire("sql_exec")
local judge = myRequire("sql_judge")
local D = myRequire("data_tables")

local M = {}

M.NULL = D.NULL
exec.init({ NULL = D.NULL })

-- ============================================================
-- 执行
-- ============================================================

local function fail(code, msg, pos, hint)
  return { ok = false, code = code, msg = msg, pos = pos, hint = hint }
end

--[[
  run(sql, db)
    sql : string  玩家写的 SQL
    db  : table   表名(小写) -> { cols, rows, types, name, cn }
                  省略时用 data_tables 全库
]]
function M.run(sql, db)
  if type(sql) ~= "string" then
    return fail("E001", "输入不是文本")
  end

  -- 去首尾空白
  sql = sql:gsub("^%s+", ""):gsub("%s+$", "")
  if sql == "" then
    return fail("E002", "还没写查询呢", nil, "先写 SELECT ... FROM ...")
  end

  local toks, err = lexer.tokenize(sql)
  if not toks then return err end

  if #toks == 0 then
    return fail("E002", "还没写查询呢", nil, "先写 SELECT ... FROM ...")
  end

  local safe = lexer.safety(toks)
  if safe ~= true then return safe end

  local ast, perr = parser.parse(toks)
  if not ast then return perr end

  local dbToUse = db or D.byName

  local okRun, res = pcall(exec.execute, ast, dbToUse, D.NULL, { debug = M.DEBUG })
  if not okRun then
    return fail("E999", "这条查询把台账翻乱了，换个写法试试", nil,
      "关卡已被保护，不会卡住；可以把这条 SQL 反馈给作者")
  end
  return res
end

-- 调试开关：为 true 时 E999 会带上真实异常信息
M.DEBUG = false

-- ============================================================
-- 判定（实现在独立的 sql_judge 模块，这里转发，保持旧调用点兼容）
-- ============================================================

local cellEq = judge.cellEq
local rowSig = judge.rowSig
local show = judge.show

M.show = show
M.cellEq = cellEq
M.rowSig = rowSig

M.judge = judge.judge

-- ============================================================
-- 文案
-- ============================================================

function M.friendly(e)
  if type(e) ~= "table" then return "台账提示｜出了点小问题，换个写法试试" end
  local s = "台账提示｜" .. tostring(e.msg or "出了点小问题")
  if e.pos then
    s = s .. ("（第 %d 个字符附近）"):format(e.pos)
  end
  if e.hint then
    s = s .. "\n" .. e.hint
  end
  return s
end

-- 按列类型补零：num 类型且是整数值的小数，补到 2 位
local function fmtCell(v, colType)
  if v == D.NULL or v == nil then return "NULL" end
  if type(v) ~= "number" then return tostring(v) end
  if v == math.floor(v) and math.abs(v) < 1e15 then
    -- 整数：num 列补 .00，int 列不补
    if colType == "num" then
      return string.format("%d.00", v)
    end
    return string.format("%d", v)
  end
  if colType == "num" then
    -- 统一两位小数
    return string.format("%.2f", v)
  end
  -- 非 num 列的小数，保留必要位数
  local s = string.format("%.10f", v):gsub("0+$", ""):gsub("%.$", "")
  return s
end

M.fmtCell = fmtCell

--[[
  fmt_result(res, colTypes, maxRows)
    res      : { ok, cols, rows }
    colTypes : 可选，列类型数组（"int"/"num"/"text"），用于补零
    maxRows  : 可选，默认 8
]]
function M.fmt_result(res, colTypes, maxRows)
  if type(res) ~= "table" or res.ok ~= true then
    return "（没有可显示的结果）"
  end
  maxRows = maxRows or 8

  local function cell(v, ci)
    local t = colTypes and colTypes[ci] or nil
    return fmtCell(v, t)
  end

  local out = {}
  local heads = {}
  for i, c in ipairs(res.cols) do heads[i] = tostring(c) end
  out[#out + 1] = table.concat(heads, " | ")

  local n = math.min(#res.rows, maxRows)
  for i = 1, n do
    local cells = {}
    local row = res.rows[i]
    for j = 1, #res.cols do
      cells[j] = cell(row and row[j], j)
    end
    out[#out + 1] = table.concat(cells, " | ")
  end
  if #res.rows > n then
    out[#out + 1] = ("… 共 %d 行，只显示前 %d 行"):format(#res.rows, n)
  end
  out[#out + 1] = ("（%d 列 x %d 行）"):format(#res.cols, #res.rows)
  return table.concat(out, "\n")
end

-- 结果集签名：用于服务端复判（可选）
M.signature = judge.signature

return M

end)()

