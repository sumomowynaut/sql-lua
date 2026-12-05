-- 示例：加载引擎，执行查询，比较结果集，查看错误提示。
--
-- 运行（在仓库根目录）：
--   lua examples/basic.lua
--
-- 引擎模块通过 MODS 表和替代版 require 相互引用，以适配没有 require 的
-- 沙箱环境。下面是在普通 Lua 中加载它们所需的最少代码。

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

-- 1) 执行查询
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

-- 2) 比较结果集：与预期答案对比，忽略行序
local expected = {
  cols = { 'region', 'n', 'avg_age' },
  rows = { { '蒙德', 5, 20.6 }, { '璃月', 3, 23 }, { '枫丹', 2, 26 } },
}
local ok, diff = J.judge(r, expected, false)
print('\n== 结果比较 ==')
print(ok and ('一致：' .. diff) or ('不一致：' .. diff))

-- 3) 错误提示：列名写错时会给出最接近的候选和可用列
print('\n== 错误提示 ==')
print(E.friendly(E.run('SELECT code_nam FROM adventurer')))
