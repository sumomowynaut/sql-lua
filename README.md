# SQL-lua — 纯 Lua 的 SQL 查询引擎

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Lua](https://img.shields.io/badge/Lua-5.3%20%7C%205.4%20%7C%20LuaJIT-blue.svg)](https://www.lua.org/)
[![CI](https://github.com/sumomowynaut/sql-lua/actions/workflows/test.yml/badge.svg)](https://github.com/sumomowynaut/sql-lua/actions/workflows/test.yml)
[![No Dependencies](https://img.shields.io/badge/dependencies-0-brightgreen.svg)]()

用纯 Lua 从零实现的 SQL 引擎：**词法分析 → 语法分析 → 执行 → 判题**。零外部依赖，不绑定 [SQLite](https://sqlite.org) / [MySQL](https://dev.mysql.com)。

适用于需要让非程序员写查询的场景：游戏内数据检索、配置表查询、SQL 教学关卡、在线判题。

```lua
local E = require('sql_engine')

local r = E.run([[
  SELECT a.region, COUNT(*) AS n, ROUND(AVG(a.age), 1) AS avg_age
  FROM adventurer a
  JOIN commission c ON a.adv_id = c.adv_id
  WHERE c.status = 'done'
  GROUP BY a.region
  HAVING n >= 2
  ORDER BY n DESC, avg_age DESC
]])

print(E.fmt_result(r))
-- region | n | avg_age
-- 蒙德    | 5 | 20.6
-- 璃月    | 3 | 23
-- 枫丹    | 2 | 26
```

## 它是什么

输入一条 SQL 字符串，输出一个结果集。引擎核心约 3,800 行纯 Lua，无 C 扩展，可在 [Lua 5.3](https://www.lua.org/manual/5.3/) / [Lua 5.4](https://www.lua.org/manual/5.4/) / [LuaJIT](https://luajit.org) / [fengari](https://github.com/fengari-lua/fengari)（WASM）上运行，数据放在内存的 Lua table 里。

它不是数据库：没有存储引擎、事务、索引、查询计划和代价优化。如果你的需求是持久化、并发或大数据量分析，[SQLite](https://sqlite.org) 是更合适的选择。

> 本引擎最初为《原神》千星奇域的「SQL 委托簿」教学关卡而写，现已抽离为不依赖任何游戏 API 的独立库。
>
> 想看代码？直接跳到 [src/modules](src/modules)，或先跑 [examples/basic.lua](examples/basic.lua)。

## 支持的功能

### 语法

| 类别 | 支持 |
|---|---|
| 查询 | `SELECT` / `DISTINCT` / `FROM` / `WHERE` / `GROUP BY` / `HAVING` / `ORDER BY` / `LIMIT` / `OFFSET` |
| 连接 | `JOIN` / `INNER JOIN` / `LEFT [OUTER] JOIN` / `RIGHT [OUTER] JOIN` / `CROSS JOIN` / 逗号连接 |
| 集合 | `UNION` / `UNION ALL` |
| 子查询 | 标量子查询、`IN (子查询)`、`EXISTS`、派生表 `FROM (SELECT ...) t`、相关子查询 |
| 条件 | `AND` / `OR` / `NOT` / `IN` / `BETWEEN` / `LIKE` / `REGEXP` / `IS [NOT] NULL` / `CASE WHEN` |
| 窗口 | `ROW_NUMBER` / `RANK` / `DENSE_RANK` / `SUM` / `AVG` / `COUNT` / `MAX` / `MIN` `OVER (PARTITION BY ... ORDER BY ... ROWS/RANGE ...)` |
| 分页 | `LIMIT n` / `LIMIT n OFFSET m` / `LIMIT m, n` |

### 函数

- 聚合：`COUNT` `SUM` `AVG` `MAX` `MIN` `GROUP_CONCAT`（均支持 `DISTINCT`）
- 数值：`ABS` `CEIL` `CEILING` `FLOOR` `ROUND` `MOD` `POWER` `SQRT`
- 字符串：`LENGTH` `CHAR_LENGTH` `UPPER` `LOWER` `TRIM` `LTRIM` `RTRIM` `CONCAT` `SUBSTRING` `SUBSTR` `LEFT` `RIGHT` `REPLACE` `SUBSTRING_INDEX`
- 日期：`DAY` `MONTH` `YEAR` `DAYOFMONTH` `DATE` `DATE_ADD` `DATE_SUB` `DATEDIFF` `DATE_FORMAT` `WEEKDAY` `DAYOFWEEK`
- 条件：`IF` `IFNULL` `COALESCE` `NULLIF`
- 类型：`CAST(expr AS CHAR / SIGNED / UNSIGNED / DECIMAL(n,d) / FLOAT / DOUBLE / REAL / DATE / JSON)`

### 判题器（独立模块）

[`sql_judge`](src/modules/sql_judge.lua) 只负责比较两份结果集，不依赖执行引擎，可以单独使用。

```lua
local J = require('sql_judge')

local ok, diff = J.judge(playerResult, expectedResult, ordered)
-- ok = false
-- diff = "第 2 行第 3 列不对：应该是 26，你的是 25"
```

比较规则：

- 列名大小写不敏感
- 数值与纯数字字符串按数值比（`3.5` == `"3.50"`）
- `NULL` 只与 `NULL` 相等
- `ordered = false` 时忽略行序——写 `JOIN` 还是子查询、`ORDER BY 1` 还是列名，结果相同即判对

## 与 SQLite 的取舍

两者解决的问题不同，不是替代关系。

| | SQL-lua | [lsqlite3](https://github.com/LuaDist/lsqlite3) |
|---|---|---|
| 依赖 | 纯 Lua，零依赖 | C 扩展，需编译 |
| 可移植 | 任意 Lua 运行时（含 fengari/WASM） | 需原生编译 |
| 错误信息 | 中文、带字符位置、可操作提示 | 英文、语法错误 |
| 自动补全建议 | 表名/列名写错会算编辑距离提示 | 无 |
| 安全层 | 内置只读拦截、长度/步数/括号上限 | 需自行包装 |
| 性能 | 5,000 行 GROUP BY 约 26 ms | 快 1–2 个数量级 |
| 功能完整度 | MySQL 方言子集 | 完整 SQL |

选择 SQL-lua 的典型理由：宿主环境不能编译 C 扩展（如游戏沙箱、浏览器 WASM），或者需要给最终用户看中文的、能指出错在哪一列的报错。

选择 SQLite 的典型理由：需要持久化、事务、索引，或者数据量超过几万行。

## 错误信息

报错面向使用者，每条都带位置、原因和下一步该怎么做：

```
台账提示｜「adventurer」里没有「code_nam」这一栏
是不是想写 code_name？可用列：adv_id、code_name、gender、age、region...
（第 18 个字符附近）
```

表名和列名写错时，引擎会算编辑距离给出最接近的候选，并列出可用的表名或列名。

八类错误码：

| 码 | 含义 | 典型触发 |
|---|---|---|
| `E000` | 安全拦截 | 出现 `INSERT` / `UPDATE` / `DROP` 等写操作 |
| `E001` | 词法错误 | 引号未闭合、不认识的字符、写了注释 |
| `E002` | 语法错误 | `SELECT` 后缺列名、`JOIN` 缺 `ON`、不支持的运算符 |
| `E003` | 表不存在 | `FROM nope`（会给出最接近的表名） |
| `E004` | 列不存在 | 列名拼错（会给出编辑距离建议与可用列） |
| `E005` | 类型不匹配 | 数值与文字直接比较或运算 |
| `E006` | 资源超限 | SQL 超过 600 字符、括号超过 8 层、执行步数超限 |
| `E999` | 运行时兜底 | 引擎内部异常（设 `M.DEBUG = true` 可看到真实报错） |

注释（`--` 与 `/* */`）会直接报 `E001`，不会被静默当成减法或其它语法。

## 限制

| 未支持 | 替代写法 |
|---|---|
| `INSERT` / `UPDATE` / `DELETE` / `DDL` | 只读引擎，写操作会被安全层拒绝 |
| `FULL OUTER JOIN` | 两次 `LEFT JOIN` + `UNION` |
| `WITH` CTE | 派生表 `FROM (SELECT ...) t` |
| `= ANY` / `> ALL` | `IN` / `EXISTS` |
| `RANGE` 帧的多列 / 非数值排序键 | 退回 `ROWS`（按行偏移）语义；只有单列数值键才按值 |
| 索引 / 查询计划 / 代价优化 | 无，纯嵌套循环 |
| 事务 / 并发 / 持久化 | 无，数据在内存 |
| 注释 `--` / `/* */` | 不支持，会报错 |

**性能**：嵌套循环 + 全表扫描，5,000 行规模 25–55 ms。十万行以上明显变慢，不适合分析型负载。

**全局变量**：为适配无 `require` 的沙箱，加载时会写入 `MODS` 和 `myRequire`（见安装一节）。嵌入其他宿主程序时，建议在自己的命名空间里包一层。

## 安装

```bash
git clone https://github.com/sumomowynaut/sql-lua
```

模块位于 `src/modules/`，通过 `MODS` 表和替代版 `require` 相互引用，因此在没有 `require` 的沙箱环境（如游戏内嵌脚本）中也能加载。

在普通 Lua 里加载的完整引导代码见 [`examples/basic.lua`](examples/basic.lua)，核心部分如下：

```lua
local MODS = {}
_G.MODS = MODS
local function myRequire(name) return MODS[(name:match('([%w_]+)$'))] end
_G.myRequire = myRequire
_G.require = myRequire
_G.Color = function() return {} end
_G.printerr = function() end

for _, m in ipairs({ 'data_tables', 'sql_lexer', 'sql_parser', 'sql_exec', 'sql_judge', 'sql_engine' }) do
  assert(loadfile('src/modules/' .. m .. '.lua'))()
end

local E = MODS.sql_engine
print(E.fmt_result(E.run('SELECT code_name, age FROM adventurer ORDER BY age LIMIT 3')))
```

## 测试

```bash
lua tools/verify_q042.lua .              # 42 道教学题全量回归
lua tools/verify_sql_dialect.lua .       # 85 条方言断言
lua examples/basic.lua                   # 可运行示例
python tools/verify_against_sqlite.py    # 与 SQLite 对拍（71 条 SQL）
```

**与 SQLite 对拍**：`verify_against_sqlite.py` 把示例数据导入一个内存 SQLite，然后对同一批 SQL 分别在两个引擎上执行，逐格比较结果。

```bash
python tools/verify_against_sqlite.py --verbose      # 打印每条查询的结果
python tools/verify_against_sqlite.py --queries my.txt  # 用自己的 SQL 文件
```

两边本就不同的查询（整数除法、`CONCAT` 遇 NULL、SQLite 缺失的函数等）会在脚本里按已知差异清单跳过，并打印跳过原因，不会假装通过。

CI 在 [Lua 5.3](https://www.lua.org/manual/5.3/) / [Lua 5.4](https://www.lua.org/manual/5.4/) / [LuaJIT](https://luajit.org) 三个版本上运行同一组断言，另有独立的对拍任务（配置见 [.github/workflows/test.yml](.github/workflows/test.yml)）。

README 里提到的能力都有对应断言覆盖，改动引擎后跑一遍即可确认没有回归。

## 目录

| 文件 | 行数 | 职责 |
|---|---|---|
| [sql_lexer.lua](src/modules/sql_lexer.lua) | 333 | 词法分析（UTF-8 感知、关键字表、安全拦截） |
| [sql_parser.lua](src/modules/sql_parser.lua) | 950 | 递归下降语法分析 → AST |
| [sql_exec.lua](src/modules/sql_exec.lua) | 2144 | 关系代数执行（JOIN / 分组 / 窗口 / 集合运算） |
| [sql_judge.lua](src/modules/sql_judge.lua) | 176 | 结果集判题器（可独立使用） |
| [sql_engine.lua](src/modules/sql_engine.lua) | 161 | 对外入口（`run` / `judge` / `fmt_result`） |
| [data_tables.lua](src/modules/data_tables.lua) | 315 | 示例数据集（14 张表） |
| [questions.lua](src/modules/questions.lua) | 1242 | 42 道教学题（含参考答案与预期结果） |
| [session.lua](src/modules/session.lua) | 1831 | 游戏关卡会话逻辑（可选，库使用不需要） |

验证工具：

| 文件 | 用途 |
|---|---|
| [verify_q042.lua](tools/verify_q042.lua) | 42 道教学题全量回归 |
| [verify_sql_dialect.lua](tools/verify_sql_dialect.lua) | 85 条方言与错误处理断言 |
| [verify_against_sqlite.py](tools/verify_against_sqlite.py) | 与 SQLite 对拍，逐格比较结果 |

## 许可

本项目采用 [MIT 许可证](LICENSE)。

---

本项目为独立实现，未使用任何第三方 SQL 引擎代码。

开发过程中使用了 [Claude Code](https://claude.com/claude-code) 辅助：代码重构、SQL 方言补全、与 SQLite 的结果对拍、回归断言编写和文档整理。所有设计与取舍由作者决定，提交记录中标注了参与协作的提交。
