-- 把一批 SQL 交给引擎执行，结果以 JSON 输出，供 verify_against_sqlite.py 比对。
--
-- 用法: lua tools/_dump_results.lua <queries.txt> <out.json> [repo_root]
--
-- queries.txt 每行一条 SQL，空行与 # 开头的行跳过。
-- 输出是一个 JSON 数组，元素形如：
--   {"sql":"...", "cols":[...], "rows":[[...],...]}
--   {"sql":"...", "err":"E004 ..."}          -- 引擎报错

local queriesPath = arg and arg[1]
local outPath = arg and arg[2]
local root = (arg and arg[3]) or '.'
if root:sub(-1) ~= '/' then root = root .. '/' end

local MODS = {}
_G.MODS = MODS
local function myRequire(name)
  return MODS[(name:match('([%w_]+)$'))]
end
_G.myRequire = myRequire
_G.require = myRequire
_G.Color = function() return {} end
_G.print = function() end
_G.printerr = function() end

for _, m in ipairs({ 'data_tables', 'sql_lexer', 'sql_parser', 'sql_exec', 'sql_judge', 'sql_engine' }) do
  local ok, err = pcall(function() assert(loadfile(root .. 'src/modules/' .. m .. '.lua'))() end)
  if not ok then
    io.stderr:write('LOAD FAIL ' .. m .. ': ' .. tostring(err) .. '\n')
    os.exit(1)
  end
end

local E = MODS.sql_engine
local D = MODS.data_tables

-- 反斜杠与双引号用 char() 构造，避免转义层数过多出错
local BS = string.char(92)
local DQ = string.char(34)
local function esc(s)
  s = tostring(s)
  s = s:gsub(BS, BS .. BS)
  s = s:gsub(DQ, BS .. DQ)
  s = s:gsub('\n', BS .. 'n')
  s = s:gsub('\t', BS .. 't')
  return DQ .. s .. DQ
end

local function cell(v)
  if v == D.NULL or v == nil then return 'null' end
  if type(v) == 'number' then
    if v == math.floor(v) and math.abs(v) < 1e15 then return string.format('%d', v) end
    return string.format('%.15g', v)
  end
  return esc(v)
end

local f = assert(io.open(queriesPath, 'r'), 'cannot open ' .. tostring(queriesPath))
local out = {}
for line in f:lines() do
  if line ~= '' and line:sub(1, 1) ~= '#' then
    local ok, r = pcall(E.run, line)
    local parts = { '"sql":' .. esc(line) }
    if not ok then
      parts[#parts + 1] = '"err":' .. esc('CRASH: ' .. tostring(r))
    elseif type(r) ~= 'table' then
      parts[#parts + 1] = '"err":"NONTABLE"'
    elseif not r.ok then
      parts[#parts + 1] = '"err":' .. esc(tostring(r.code) .. ' ' .. tostring(r.msg))
    else
      local cs = {}
      for _, c in ipairs(r.cols) do cs[#cs + 1] = esc(c) end
      parts[#parts + 1] = '"cols":[' .. table.concat(cs, ',') .. ']'
      local rs = {}
      for _, row in ipairs(r.rows) do
        local t = {}
        for _, v in ipairs(row) do t[#t + 1] = cell(v) end
        rs[#rs + 1] = '[' .. table.concat(t, ',') .. ']'
      end
      parts[#parts + 1] = '"rows":[' .. table.concat(rs, ',') .. ']'
    end
    out[#out + 1] = '{' .. table.concat(parts, ',') .. '}'
  end
end
f:close()

local o = assert(io.open(outPath, 'w'), 'cannot write ' .. tostring(outPath))
o:write('[' .. table.concat(out, ',\n') .. ']')
o:close()
