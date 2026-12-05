-- SQL 方言补全回归门禁：CAST / LEFT-RIGHT / REPLACE / TRIM / HAVING 别名 / ORDER BY 聚合
-- 用法: lua tools/verify_sql_dialect.lua [repo_root]
-- 每一条都直接跑模块源，断言结果或错误码；全部通过才 exit 0。

local root = arg and arg[1] or '.'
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

for _, m in ipairs({ 'data_tables', 'sql_lexer', 'sql_parser', 'sql_exec', 'sql_judge', 'sql_engine', 'questions' }) do
  local ok, err = pcall(function() assert(loadfile(root .. 'src/modules/' .. m .. '.lua'))() end)
  if not ok then
    io.stdout:write('LOAD FAIL ' .. m .. ': ' .. tostring(err) .. '\n')
    os.exit(1)
  end
end

local E = MODS.sql_engine
local D = MODS.data_tables
local W = io.write

local pass, fail = 0, 0
local function norm(v)
  if v == D.NULL then return 'NULL' end
  local s = tostring(v)
  -- 数值与「纯数字字符串」归一成同一写法（'21' 与 21 等价，MySQL 语义）
  if type(v) == 'number' or s:match('^%-?%d+%.?%d*$') then
    return string.format('%.10g', tonumber(s))
  end
  return s
end
local function cells(rows)
  local out = {}
  for _, r in ipairs(rows) do
    local c = {}
    for _, v in ipairs(r) do c[#c + 1] = norm(v) end
    out[#out + 1] = table.concat(c, ',')
  end
  return table.concat(out, ' | ')
end
local function ok(label, sql, expect)
  local r = E.run(sql)
  if type(r) ~= 'table' then
    W(string.format('FAIL %-34s non-table result (%s)\n', label, type(r))); fail = fail + 1; return
  end
  if not r.ok then
    W(string.format('FAIL %-34s unexpected error %s %s\n', label, tostring(r.code), tostring(r.msg)))
    fail = fail + 1; return
  end
  local got = cells(r.rows)
  if got ~= expect then
    W(string.format('FAIL %-34s\n  want [%s]\n  got  [%s]\n', label, expect, got))
    fail = fail + 1; return
  end
  pass = pass + 1
end
local function err(label, sql, code)
  local r = E.run(sql)
  if type(r) ~= 'table' or r.ok or r.code ~= code then
    W(string.format('FAIL %-34s expected %s, got %s\n', label, code,
      type(r) == 'table' and (r.ok and 'ok' or tostring(r.code)) or type(r)))
    fail = fail + 1; return
  end
  pass = pass + 1
end

-- CAST
ok('cast int->char', "SELECT CAST(age AS CHAR) FROM adventurer LIMIT 2", '21 | 23')
ok('cast numeric string->signed', "SELECT CAST('12abc' AS SIGNED)", '12')
ok('cast float->signed truncates', 'SELECT CAST(3.9 AS SIGNED)', '3')
ok('cast decimal(10,2)', 'SELECT CAST(3.456 AS DECIMAL(10,2))', '3.46')
ok('cast date', "SELECT CAST('2026-03-05' AS DATE)", '2026-03-05')
ok('cast null->null', "SELECT CAST(NULL AS CHAR)", 'NULL')

-- LEFT / RIGHT（与 LEFT JOIN 关键字共存）
ok('left()', 'SELECT LEFT(code_name,3) FROM adventurer LIMIT 2', 'A-2 | A-3')
ok('right()', 'SELECT RIGHT(code_name,4) FROM adventurer LIMIT 2', '2138 | 3214')
ok('left join still works', 'SELECT a.code_name FROM adventurer a LEFT JOIN commission c ON a.adv_id=c.adv_id LIMIT 2',
   'A-2138 | A-2138')

-- REPLACE() 与 REPLACE INTO 区分
ok('replace() function', "SELECT REPLACE(code_name,'A','Z') FROM adventurer LIMIT 2", 'Z-2138 | Z-3214')
err('replace into blocked', 'REPLACE INTO adventurer VALUES(1)', 'E000')

-- TRIM 多返回值
ok('trim multi-return', "SELECT TRIM('  x  ')", 'x')

-- HAVING 引用 SELECT 别名
ok('having alias aggregate', 'SELECT region, COUNT(*) c FROM adventurer GROUP BY region HAVING c > 1',
   '蒙德,2 | 璃月,2 | 稻妻,2')
ok('having alias column', "SELECT region r, COUNT(*) FROM adventurer GROUP BY region HAVING r = '蒙德'",
   '蒙德,2')
ok('having raw aggregate', 'SELECT region, COUNT(*) c FROM adventurer GROUP BY region HAVING COUNT(*) > 1',
   '蒙德,2 | 璃月,2 | 稻妻,2')
ok('having without group by', 'SELECT age FROM adventurer HAVING age > 24', '25 | 26')
ok('having alias no group by', 'SELECT age AS a FROM adventurer HAVING a > 24', '25 | 26')

-- ORDER BY 聚合表达式 / 别名
ok('order by aggregate expr', 'SELECT region FROM adventurer GROUP BY region ORDER BY COUNT(*) DESC, region',
   '璃月 | 稻妻 | 蒙德 | 枫丹 | 须弥')
ok('order by aggregate alias', 'SELECT region, COUNT(*) c FROM adventurer GROUP BY region ORDER BY c DESC',
   '蒙德,2 | 璃月,2 | 稻妻,2 | 须弥,1 | 枫丹,1')
ok('order by sum desc', 'SELECT region FROM adventurer GROUP BY region ORDER BY SUM(age) DESC',
   '稻妻 | 璃月 | 蒙德 | 枫丹 | 须弥')

-- README 里承诺的日期函数：DAYOFWEEK 曾在 parser 白名单里但 exec 未实现（2026-12-05 补）
ok('weekday monday0', "SELECT WEEKDAY('2026-03-05')", '3')      -- 2026-03-05 是周四
ok('dayofweek sunday1', "SELECT DAYOFWEEK('2026-03-05')", '5')  -- 周日=1
ok('dayofweek sunday', "SELECT DAYOFWEEK('2026-03-08')", '1')
ok('weekday sunday', "SELECT WEEKDAY('2026-03-08')", '6')

-- 未被改坏的旧语义
ok('order by plain', 'SELECT code_name FROM adventurer ORDER BY age LIMIT 3', 'C-0907 | C-4416 | A-2138')
ok('order by position', 'SELECT code_name FROM adventurer ORDER BY 1 DESC LIMIT 2', 'F-3308 | E-5520')

-- RIGHT JOIN
ok('right join basic', 'SELECT COUNT(*) FROM adventurer a RIGHT JOIN commission c ON a.adv_id=c.adv_id',
   '13')
ok('right join unmatched row', 'SELECT a.code_name, d.adv_id FROM adventurer a RIGHT JOIN adv_dept d ON a.adv_id=d.adv_id WHERE a.code_name IS NULL',
   'NULL,9')
ok('right join all rows kept', 'SELECT COUNT(*) FROM adventurer a RIGHT JOIN adv_dept d ON a.adv_id=d.adv_id', '8')
ok('right outer join', 'SELECT a.code_name FROM adventurer a RIGHT OUTER JOIN adv_dept d ON 1=0 LIMIT 2', 'NULL | NULL')

-- 判题器：有序与无序必须同口径（曾因 rowSig 用 tostring，把 23.0 和 23 判成不同）
do
  local J = MODS.sql_judge
  local function same(a, b)
    local o = select(1, J.judge({ ok = true, cols = { 'x' }, rows = { { a } } }, { cols = { 'x' }, rows = { { b } } }, true))
    local u = select(1, J.judge({ ok = true, cols = { 'x' }, rows = { { a } } }, { cols = { 'x' }, rows = { { b } } }, false))
    return o == u
  end
  local function expectEq(label, a, b, want)
    local o = select(1, J.judge({ ok = true, cols = { 'x' }, rows = { { a } } }, { cols = { 'x' }, rows = { { b } } }, true))
    local u = select(1, J.judge({ ok = true, cols = { 'x' }, rows = { { a } } }, { cols = { 'x' }, rows = { { b } } }, false))
    if o ~= want or u ~= want then
      W(string.format('FAIL %-30s ordered=%s unordered=%s want=%s\n', label, tostring(o), tostring(u), tostring(want)))
      fail = fail + 1
    elseif not same(a, b) then
      W(string.format('FAIL %-30s 有序/无序口径不一致\n', label))
      fail = fail + 1
    else
      pass = pass + 1
    end
  end
  expectEq('judge 23 == 23.0', 23, 23.0, true)
  expectEq('judge float noise', 20.600000000000001, 20.6, true)
  expectEq('judge "3" == 3', '3', 3, true)
  expectEq('judge "3.50" == 3.5', '3.50', 3.5, true)
  expectEq('judge "abc" != "abd"', 'abc', 'abd', false)
  expectEq('judge NULL == NULL', MODS.data_tables.NULL, MODS.data_tables.NULL, true)
end

-- 乘法：词法层 * 是 sym（和 SELECT * / COUNT(*) 同 token），曾导致 a*b 完全不可用
ok('mul literal', 'SELECT 3*2', '6')
ok('mul column', 'SELECT age * 2 FROM adventurer ORDER BY age LIMIT 3', 'NULL | 40 | 42')
ok('mul with star intact', 'SELECT COUNT(*) FROM adventurer', '8')
ok('mul precedence', 'SELECT 2*3+4', '10')
ok('mul paren', 'SELECT (2+3)*4', '20')
ok('mul aggregate', 'SELECT COUNT(*) * 2 FROM adventurer', '16')
ok('div', 'SELECT 10 / 4', '2.5')
ok('mod', 'SELECT 10 % 3', '1')

-- CROSS JOIN / a.*
ok('cross join', 'SELECT COUNT(*) FROM adventurer a CROSS JOIN commission c', '104')
ok('table star', 'SELECT a.* FROM adventurer a LIMIT 1', '1,A-2138,male,21,蒙德,3.5,12,5,20')

-- CAST 扩展类型
ok('cast float', 'SELECT CAST(3 AS FLOAT)', '3')
ok('cast double', 'SELECT CAST(3 AS DOUBLE)', '3')
ok('cast real', "SELECT CAST('2.5' AS REAL)", '2.5')
ok('cast json object', "SELECT CAST('{\"a\":1}' AS JSON)", '{"a":1}')
ok('cast json number', "SELECT CAST('123' AS JSON)", '123')
err('cast invalid json', "SELECT CAST('not json' AS JSON)", 'E005')

-- LIMIT offset, count
ok('limit comma', 'SELECT code_name FROM adventurer LIMIT 2, 3', 'B-1102 | C-0907 | C-4416')
ok('limit comma past end', 'SELECT code_name FROM adventurer LIMIT 5, 100', 'D-7781 | E-5520 | F-3308')
ok('limit comma with order', 'SELECT code_name FROM adventurer ORDER BY age LIMIT 1, 2', 'C-4416 | A-2138')

-- RANGE 按值窗口帧（age: NULL,20,21,22,23,24,25,26）
ok('range 1 preceding/following count',
   'SELECT COUNT(*) OVER (ORDER BY age RANGE BETWEEN 1 PRECEDING AND 1 FOLLOWING) FROM adventurer ORDER BY age LIMIT 1',
   '1')
-- 第 2 行（age=20）：RANGE 取 age∈[19,21] → 2 行；ROWS 取第 1~3 行 → 3 行。
-- 这一条专门证明 RANGE 是「按值」不是「按行」。
ok('range value semantics', 'SELECT COUNT(*) OVER (ORDER BY age RANGE BETWEEN 1 PRECEDING AND 1 FOLLOWING) FROM adventurer ORDER BY age LIMIT 1, 1',
   '2')
ok('rows row semantics', 'SELECT COUNT(*) OVER (ORDER BY age ROWS BETWEEN 1 PRECEDING AND 1 FOLLOWING) FROM adventurer ORDER BY age LIMIT 1, 1',
   '3')
ok('range unbounded preceding', 'SELECT SUM(age) OVER (ORDER BY age RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) FROM adventurer ORDER BY age LIMIT 2',
   'NULL | 20')

-- ============================================================
-- 静默错误防护：这些写法以前会「不报错但算错」，必须明确拒绝
-- ============================================================

-- -- 注释：以前被当成减法，SELECT 1 -- 1 静默算成 2
err('comment -- rejected', 'SELECT 1 -- 1', 'E001')
err('comment -- with chinese', 'SELECT age -- 年龄 FROM adventurer', 'E001')
err('comment /* */ rejected', 'SELECT 1 /* x */', 'E001')

-- || ：以前落进 cmp 的未知分支返回 NULL
err('|| rejected', 'SELECT 1 || 2', 'E002')
err("|| string rejected", "SELECT 'a' || 'b'", 'E002')
ok('OR still works', 'SELECT 1 OR 0', 'true')

-- 正则分组：以前被当字面量转义，静默给错结果
err('regexp group rejected', "SELECT 'a' REGEXP '(a|b)'", 'E002')

-- 反引号标识符不该命中黑名单
ok('backtick identifier ok', 'SELECT `code_name` FROM adventurer LIMIT 1', 'A-2138')
err('UPDATE still blocked', 'UPDATE adventurer SET age = 1', 'E000')

-- ============================================================
-- 子表达式错误传播：写错列名时，任何位置都必须报 E004
-- 之前 evalExpr 的错误在多数调用点被丢掉，错误变成 nil，
-- 随后被 NULL 短路或 toStr 转成 "nil"，查询静默返回错误结果
-- （WHERE bogus > 1 曾返回全表 8 行）。
-- ============================================================
local UNKNOWN_COL_CASES = {
  { 'where cmp',     'SELECT * FROM adventurer WHERE bogus = 1' },
  { 'where and',     'SELECT * FROM adventurer WHERE bogus = 1 AND age > 1' },
  { 'where or',      'SELECT * FROM adventurer WHERE age > 1 OR bogus = 1' },
  { 'where not',     'SELECT * FROM adventurer WHERE NOT bogus = 1' },
  { 'where between', 'SELECT * FROM adventurer WHERE bogus BETWEEN 1 AND 2' },
  { 'where in',      'SELECT * FROM adventurer WHERE age IN (bogus, 1)' },
  { 'where like',    "SELECT * FROM adventurer WHERE bogus LIKE 'A%'" },
  { 'where is null', 'SELECT * FROM adventurer WHERE bogus IS NULL' },
  { 'case base',     "SELECT CASE bogus WHEN 1 THEN 'a' END FROM adventurer" },
  { 'case when',     "SELECT CASE WHEN bogus = 1 THEN 'a' ELSE 'b' END FROM adventurer" },
  { 'arith',         'SELECT bogus + 1 FROM adventurer' },
  { 'neg',           'SELECT -bogus FROM adventurer' },
  { 'func arg',      'SELECT UPPER(bogus) FROM adventurer' },
  { 'cast',          'SELECT CAST(bogus AS CHAR) FROM adventurer' },
  { 'order by',      'SELECT code_name FROM adventurer ORDER BY bogus' },
  { 'group by',      'SELECT bogus FROM adventurer GROUP BY bogus' },
  { 'having',        'SELECT region, COUNT(*) c FROM adventurer GROUP BY region HAVING bogus > 1' },
}
for _, c in ipairs(UNKNOWN_COL_CASES) do
  err('unknown col ' .. c[1], c[2], 'E004')
end

W(string.format('SQL dialect: %d pass, %d fail\n', pass, fail))
if fail > 0 then os.exit(1) end
W('ALL PASS: SQL dialect extensions\n')
