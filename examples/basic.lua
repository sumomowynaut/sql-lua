-- 最小示例：加载引擎，跑一条查询，打印结果。
-- 运行：lua examples/basic.lua   （在仓库根目录）
--
-- 引擎模块用 MODS 表 + 假 require 内联，适配「没有 require」的沙箱环境；
-- 这里给出在普通 Lua 里加载它们的最小引导代码。

local root = (arg and arg[1] or '.'):gsub('/$', '') .. '/'

local MODS = {}
_G.MODS = MODS
local function myRequire(name)
  return MODS[(name:match('([%w_]+)$'))]
end
_G.myRequire = myRequire
_G.require = myRequire
_G.Color = function() return {} end
_G.printerr = function() end

for _, m in ipairs({ 'data_tables', 'sql_lexer', 'sql_parser', 'sql_exec', 'sql_judge', 'sql_engine' }) do
  assert(loadfile(root .. 'src/modules/' .. m .. '.lua'))()
end

local E = MODS.sql_engine
local J = MODS.sql_judge

-- 1) 跑一条查询
local r = E.run([[
  SELECT a.region, COUNT(*) AS n, ROUND(AVG(a.age), 1) AS avg_age
  FROM adventurer a
  JOIN commission c ON a.adv_id = c.adv_id
  WHERE c.status = 'done'
  GROUP BY a.region
  HAVING n >= 2
  ORDER BY n DESC, avg_age DESC
]])

print('== 查询结果 ==')
print(E.fmt_result(r))

-- 2) 判题：和预期结果集比较
local expected = {
  cols = { 'region', 'n', 'avg_age' },
  rows = { { '蒙德', 5, 20.6 }, { '璃月', 3, 23 }, { '枫丹', 2, 26 } },
}
local ok, diff = J.judge(r, expected, false)
print('\n== 判题 ==')
print(ok and ('通过：' .. diff) or ('不通过：' .. diff))

-- 3) 错误信息是产品级的：写错列名会给出建议
print('\n== 错误提示示例 ==')
print(E.friendly(E.run('SELECT code_nam FROM adventurer')))
