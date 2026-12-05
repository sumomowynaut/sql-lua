-- Q001-Q042 全量：用模块源直接跑每题 refSql，与 expected 逐格比对。
-- 用法: lua tools/verify_q042.lua [repo_root]
local root = arg and arg[1] or '.'
if root:sub(-1) ~= '/' then root = root .. '/' end

-- 平台桩 + 模块环境
local MODS = {}
local LOADING = {}
local function myRequire(name)
  local short = name:match('([%w_]+)$') or name
  if MODS[short] then return MODS[short] end
  if LOADING[short] then error('circular require: ' .. short) end
  return nil
end
_G.MODS = MODS
_G.myRequire = myRequire
_G.require = myRequire
_G.Color = function(r,g,b,a) return {r=r,g=g,b=b,a=a} end
_G.print = function() end
_G.printerr = function() end
_G.NULL_TAG = setmetatable({}, {__tostring=function() return 'NULL' end})

local function loadmod(name)
  local f = assert(loadfile(root .. 'src/modules/' .. name .. '.lua'),
    'cannot load ' .. name)
  f()
end

-- 依赖顺序
for _, m in ipairs({'data_tables','sql_lexer','sql_parser','sql_exec','sql_judge','sql_engine','questions'}) do
  local ok, err = pcall(loadmod, m)
  if not ok then
    io.stdout:write('LOAD FAIL ' .. m .. ': ' .. tostring(err) .. '\n')
    os.exit(1)
  end
end

local Engine = MODS['sql_engine']
local Questions = MODS['questions']
local D = MODS['data_tables']

local function norm(v)
  if v == D.NULL or tostring(v) == 'NULL' then return 'NULL' end
  -- 数值与「纯数字字符串」视为同一逻辑值：SUBSTRING_INDEX 返回字符串，
  -- expected 有的写字符串 "20"、有的写数值 20，SQL 语义一致，比较应归一。
  local s = tostring(v)
  if type(v) == 'number' or s:match('^%-?%d+%.?%d*$') then
    return string.format('%.6f', tonumber(s))
  end
  return s
end

local function rowsEqual(a, b, ordered)
  if not ordered then
    -- 无序：把每行序列化后排序比较
    local function sig(rows)
      local out = {}
      for _, r in ipairs(rows) do
        local cells = {}
        for _, v in ipairs(r) do cells[#cells+1] = norm(v) end
        out[#out+1] = table.concat(cells, '||')
      end
      table.sort(out)
      return table.concat(out, '\n')
    end
    return sig(a) == sig(b)
  end
  if #a ~= #b then return false end
  for i = 1, #a do
    for j = 1, #a[i] do
      if norm(a[i][j]) ~= norm(b[i][j]) then return false end
    end
  end
  return true
end

local pass, fail = 0, 0
local failed = {}
for i, qid in ipairs(Questions.order) do
  -- 运行时口径：Session.current 用 Q.at(index)，按 order 序号取，不用 get(qid)
  local q = Questions.at(i)
  local res = Engine.run(q.refSql, D.byName)
  local ok = false
  if res and res.ok then
    local colsOk = true
    if q.expected.cols then
      if #res.cols ~= #q.expected.cols then colsOk = false
      else
        for i = 1, #res.cols do
          if norm(res.cols[i]) ~= norm(q.expected.cols[i]) then colsOk = false end
        end
      end
    end
    local rowsOk = rowsEqual(res.rows or {}, q.expected.rows or {}, q.ordered)
    ok = colsOk and rowsOk
  end
  if ok then pass = pass + 1 else
    fail = fail + 1
    failed[#failed+1] = qid .. (res and res.code and ('(' .. res.code .. ')') or '')
  end
end

io.stdout:write(string.format('Q001-Q042: %d pass, %d fail\n', pass, fail))
if fail > 0 then
  io.stdout:write('failed: ' .. table.concat(failed, ', ') .. '\n')
  os.exit(1)
end
io.stdout:write('ALL PASS: Q001-Q042 refSql == expected\n')
