# -*- coding: utf-8 -*-
"""用 SQLite 作为标准答案，验证 SQL-lua 的执行结果。

思路：把 data_tables.lua 里的表导入一个内存 SQLite，然后对同一批 SQL
分别用 SQL-lua 和 SQLite 执行，逐格比较结果。SQL-lua 声称是 MySQL 语义，
SQLite 有方言差异，因此内置了一份已知差异清单（见 KNOWN_DIALECT_DIFFS）。

用法:
  python tools/verify_against_sqlite.py                     # 跑内置用例
  python tools/verify_against_sqlite.py --queries q.txt     # 跑自定义 SQL 文件
  python tools/verify_against_sqlite.py --verbose           # 打印每条结果

需要: Python 3.7+, 标准库 sqlite3, 本机 lua 可执行文件。
"""
import argparse
import io
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile

# Windows 终端默认可能是 GBK，中文会乱码
if hasattr(sys.stdout, 'reconfigure'):
    try:
        sys.stdout.reconfigure(encoding='utf-8')
        sys.stderr.reconfigure(encoding='utf-8')
    except Exception:
        pass

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA_LUA = os.path.join(ROOT, 'src', 'modules', 'data_tables.lua')
DUMP_LUA = os.path.join(ROOT, 'tools', '_dump_results.lua')

# SQLite 与 MySQL 的已知差异：这些查询两边结果本就不同，不算失败。
# 每条是 (正则, 说明)。匹配到就跳过比对，只在 --verbose 下打印。
KNOWN_DIALECT_DIFFS = [
    (r'\bCONCAT\s*\([^)]*NULL', 'MySQL: CONCAT 遇 NULL 返回 NULL；SQLite: 忽略 NULL'),
    # 只匹配「整数 / 整数」形式的除法，避免误伤 DATE_ADD('2026-01-01', ...) 里的斜杠
    (r'\b\d+\s*/\s*\d+\b', '整数除法：MySQL 7/2=3.5，SQLite 7/2=3（仅在两边都是整数时）'),
    (r'\bLEFT\s*\(|\bRIGHT\s*\(', 'SQLite 没有 LEFT/RIGHT 字符串函数'),
    (r'\bDAYOFWEEK\s*\(|\bWEEKDAY\s*\(', 'SQLite 没有这两个日期函数'),
    (r'\bDATE_FORMAT\s*\(|\bDATE_ADD\s*\(|\bDATE_SUB\s*\(|\bDATEDIFF\s*\(',
     'SQLite 没有 MySQL 的日期函数'),
    (r'\bSUBSTRING_INDEX\s*\(', 'SQLite 没有 SUBSTRING_INDEX'),
    (r'\bIF\s*\(|\bIFNULL\s*\(', 'IF() 是 MySQL 专有；IFNULL 两边语义相同但写法不同'),
    (r'\bREGEXP\b', '正则实现不同'),
    (r'\bCAST\s*\([^)]*\bAS\s+(SIGNED|UNSIGNED|CHAR)\b', 'SQLite 的 CAST 类型名不同'),
]

# 明确覆盖已知方言差异的用例：验证这些查询确实被跳过，而不是悄悄失败
DIALECT_CASES = [
    "SELECT 7 / 2",                                        # MySQL 3.5 / SQLite 3
    "SELECT CONCAT('a', NULL)",                            # MySQL NULL / SQLite 'a'
    "SELECT LEFT(code_name, 3) FROM adventurer LIMIT 1",   # SQLite 无此函数
    "SELECT RIGHT(code_name, 4) FROM adventurer LIMIT 1",  # SQLite 无此函数
    "SELECT DAYOFWEEK('2026-03-05')",                      # SQLite 无此函数
    "SELECT SUBSTRING_INDEX('a-b-c', '-', 1)",             # SQLite 无此函数
    "SELECT IF(1 > 0, 'y', 'n')",                          # MySQL 专有
]

DEFAULT_QUERIES = [
    # 投影与过滤
    "SELECT * FROM adventurer",
    "SELECT code_name, age FROM adventurer",
    "SELECT code_name FROM adventurer WHERE age > 24",
    "SELECT code_name FROM adventurer WHERE age >= 21 AND age <= 25",
    "SELECT code_name FROM adventurer WHERE age BETWEEN 20 AND 24",
    "SELECT code_name FROM adventurer WHERE code_name LIKE 'A%'",
    "SELECT code_name FROM adventurer WHERE age IS NULL",
    "SELECT code_name FROM adventurer WHERE age IS NOT NULL",
    "SELECT code_name FROM adventurer WHERE region IN ('蒙德','璃月')",
    "SELECT code_name FROM adventurer WHERE NOT (age > 24)",
    # 排序与分页
    "SELECT code_name, age FROM adventurer ORDER BY age",
    "SELECT code_name, age FROM adventurer ORDER BY age DESC",
    "SELECT code_name FROM adventurer ORDER BY region, age",
    "SELECT code_name FROM adventurer LIMIT 3",
    "SELECT code_name FROM adventurer LIMIT 2 OFFSET 2",
    "SELECT code_name FROM adventurer ORDER BY age LIMIT 1, 2",
    "SELECT code_name FROM adventurer ORDER BY 1 DESC LIMIT 2",
    # 聚合
    "SELECT COUNT(*) FROM adventurer",
    "SELECT COUNT(age) FROM adventurer",
    "SELECT SUM(age) FROM adventurer",
    "SELECT AVG(age) FROM adventurer",
    "SELECT MIN(age), MAX(age) FROM adventurer",
    "SELECT COUNT(DISTINCT region) FROM adventurer",
    "SELECT SUM(DISTINCT age) FROM adventurer",
    "SELECT COUNT(*) FROM adventurer WHERE 1 = 0",
    "SELECT SUM(age) FROM adventurer WHERE 1 = 0",
    # 分组
    "SELECT region, COUNT(*) FROM adventurer GROUP BY region",
    "SELECT region, SUM(age) FROM adventurer GROUP BY region",
    "SELECT region, AVG(age) FROM adventurer GROUP BY region",
    "SELECT region, MIN(age), MAX(age) FROM adventurer GROUP BY region",
    "SELECT region, COUNT(*) c FROM adventurer GROUP BY region HAVING c > 1",
    "SELECT region, COUNT(*) FROM adventurer GROUP BY region HAVING COUNT(*) > 1",
    "SELECT region, COUNT(*) FROM adventurer GROUP BY region ORDER BY COUNT(*) DESC, region",
    "SELECT gender, AVG(age) FROM adventurer GROUP BY gender ORDER BY gender",
    # 连接
    "SELECT a.code_name, c.amount FROM adventurer a JOIN commission c ON a.adv_id=c.adv_id",
    "SELECT COUNT(*) FROM adventurer a JOIN commission c ON a.adv_id=c.adv_id",
    "SELECT COUNT(*) FROM adventurer a LEFT JOIN commission c ON a.adv_id=c.adv_id",
    "SELECT COUNT(*) FROM adventurer a RIGHT JOIN commission c ON a.adv_id=c.adv_id",
    "SELECT COUNT(*) FROM adventurer a CROSS JOIN commission c",
    "SELECT COUNT(*) FROM adventurer a, commission c",
    "SELECT a.code_name, d.adv_id FROM adventurer a RIGHT JOIN adv_dept d ON a.adv_id=d.adv_id WHERE a.code_name IS NULL",
    # 子查询
    "SELECT code_name FROM adventurer WHERE age > (SELECT AVG(age) FROM adventurer)",
    "SELECT code_name FROM adventurer WHERE adv_id IN (SELECT adv_id FROM commission WHERE amount > 200)",
    "SELECT code_name FROM adventurer a WHERE EXISTS (SELECT 1 FROM commission c WHERE c.adv_id=a.adv_id)",
    "SELECT * FROM (SELECT code_name, age FROM adventurer) t WHERE t.age > 24",
    "SELECT (SELECT COUNT(*) FROM commission)",
    # 集合运算
    "SELECT region FROM adventurer UNION SELECT region FROM adventurer",
    "SELECT age FROM adventurer UNION ALL SELECT age FROM adventurer",
    # 表达式与函数
    "SELECT 1 + 1",
    "SELECT 2 * 3 + 4",
    "SELECT (2 + 3) * 4",
    "SELECT 10 % 3",
    "SELECT ABS(-5)",
    "SELECT CEIL(3.2)",
    "SELECT FLOOR(3.8)",
    "SELECT MOD(10, 3)",
    "SELECT UPPER(code_name) FROM adventurer LIMIT 3",
    "SELECT LOWER(code_name) FROM adventurer LIMIT 3",
    "SELECT LENGTH(code_name) FROM adventurer LIMIT 3",
    "SELECT SUBSTRING(code_name, 1, 1) FROM adventurer LIMIT 3",
    "SELECT age * 2 FROM adventurer ORDER BY age",
    "SELECT CASE WHEN age > 24 THEN 'old' ELSE 'young' END FROM adventurer",
    "SELECT CASE age WHEN 21 THEN 'a' ELSE 'b' END FROM adventurer",
    "SELECT COALESCE(NULL, NULL, 7)",
    "SELECT NULLIF(1, 1)",
    # 其他表
    "SELECT * FROM contacts",
    "SELECT * FROM dept",
    "SELECT * FROM quest_log LIMIT 5",
    "SELECT * FROM sign_in LIMIT 5",
    "SELECT status, SUM(amount) FROM commission GROUP BY status",
    "SELECT adv_id, COUNT(*) FROM commission GROUP BY adv_id ORDER BY adv_id",
]


# ---------- 从 data_tables.lua 解析出表结构 ----------

def split_cells(s):
    """按逗号切分，跳过引号内的逗号。"""
    out, buf, quote, i = [], [], None, 0
    while i < len(s):
        c = s[i]
        if quote:
            if c == quote:
                quote = None
            else:
                buf.append(c)
        elif c in '"\'':
            quote = c
        elif c == ',':
            out.append(''.join(buf).strip())
            buf = []
        else:
            buf.append(c)
        i += 1
    if buf:
        out.append(''.join(buf).strip())
    return out


def convert(cell):
    if cell in ('NULL_TAG', 'nil'):
        return None
    if re.fullmatch(r'-?\d+', cell):
        return int(cell)
    if re.fullmatch(r'-?\d*\.\d+', cell):
        return float(cell)
    return cell


def load_tables():
    src = io.open(DATA_LUA, encoding='utf-8').read()
    tables = {}
    for m in re.finditer(r'M\.T\["(\w+)"\]\s*=\s*\{', src):
        name = m.group(1)
        i, depth = m.end() - 1, 0
        while i < len(src):
            if src[i] == '{':
                depth += 1
            elif src[i] == '}':
                depth -= 1
                if depth == 0:
                    break
            i += 1
        body = src[m.end():i]
        cols_m = re.search(r'cols\s*=\s*\{([^}]*)\}', body)
        if not cols_m:
            continue
        cols = [c.strip().strip('"') for c in cols_m.group(1).split(',') if c.strip()]
        rows = []
        rows_m = re.search(r'rows\s*=\s*\{', body)
        if rows_m:
            j, depth = rows_m.end() - 1, 0
            while j < len(body):
                if body[j] == '{':
                    depth += 1
                elif body[j] == '}':
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            for rm in re.finditer(r'\{([^{}]*)\}', body[rows_m.end():j]):
                cells = [convert(c) for c in split_cells(rm.group(1))]
                if len(cells) == len(cols):
                    rows.append(cells)
        tables[name] = {'cols': cols, 'rows': rows}
    return tables


# ---------- 比较 ----------

def norm(v):
    """把两边都归一成可比较的字符串。"""
    if v is None:
        return 'NULL'
    if isinstance(v, bool):
        return '1' if v else '0'
    if isinstance(v, (int, float)):
        f = float(v)
        if f == int(f) and abs(f) < 1e15:
            return str(int(f))
        return '%.10g' % f
    s = str(v)
    if s.replace('.', '', 1).replace('-', '', 1).isdigit():
        return norm(float(s))
    return s


def rowkey(row):
    return '\x01'.join(norm(c) for c in row)


def is_known_diff(sql):
    for pat, why in KNOWN_DIALECT_DIFFS:
        if re.search(pat, sql, re.IGNORECASE):
            return why
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--queries', help='每行一条 SQL 的文件')
    ap.add_argument('--verbose', action='store_true')
    ap.add_argument('--lua', default=shutil.which('lua') or 'lua', help='lua 可执行文件')
    args = ap.parse_args()

    if args.queries:
        queries = [l.strip() for l in io.open(args.queries, encoding='utf-8')
                   if l.strip() and not l.strip().startswith('#')]
    else:
        queries = DEFAULT_QUERIES + DIALECT_CASES

    tables = load_tables()
    if not tables:
        sys.exit('FAIL: 没能从 data_tables.lua 解析出任何表')

    # 导入 SQLite
    db = sqlite3.connect(':memory:')
    total_rows = 0
    for name, t in tables.items():
        db.execute('CREATE TABLE "%s" (%s)' % (name, ', '.join('"%s"' % c for c in t['cols'])))
        if t['rows']:
            ph = ', '.join('?' * len(t['cols']))
            db.executemany('INSERT INTO "%s" VALUES (%s)' % (name, ph), t['rows'])
            total_rows += len(t['rows'])
    db.commit()
    print('数据集: %d 张表 / %d 行' % (len(tables), total_rows))

    # 用 Lua 跑同一批
    tmpdir = tempfile.mkdtemp(prefix='sqllua-')
    qpath = os.path.join(tmpdir, 'queries.txt')
    opath = os.path.join(tmpdir, 'results.json')
    io.open(qpath, 'w', encoding='utf-8', newline='\n').write('\n'.join(queries))
    try:
        subprocess.run([args.lua, DUMP_LUA, qpath, opath, ROOT], check=True,
                       stdout=subprocess.DEVNULL)
    except FileNotFoundError:
        sys.exit('FAIL: 找不到 lua 可执行文件（用 --lua 指定）')
    except subprocess.CalledProcessError as e:
        sys.exit('FAIL: Lua 执行失败: %s' % e)

    lua_results = json.load(io.open(opath, encoding='utf-8'))
    shutil.rmtree(tmpdir, ignore_errors=True)

    if len(lua_results) != len(queries):
        sys.exit('FAIL: Lua 返回 %d 条，预期 %d 条' % (len(lua_results), len(queries)))

    ok = skipped = failed = 0
    failures = []
    for q, r in zip(queries, lua_results):
        diff_reason = is_known_diff(q)
        if diff_reason:
            skipped += 1
            if args.verbose:
                print('SKIP  %s\n      %s' % (q, diff_reason))
            continue

        try:
            cur = db.execute(q)
            srows = cur.fetchall()
            serr = None
        except Exception as e:
            srows, serr = [], str(e)

        if 'err' in r:
            # 两边都报错算通过；只有一边报错算失败
            if serr:
                ok += 1
                if args.verbose:
                    print('OK    %s  (两边都报错)' % q)
            else:
                failed += 1
                failures.append((q, 'Lua 报错 / SQLite 成功: %s' % r['err'], ''))
            continue
        if serr:
            failed += 1
            failures.append((q, 'SQLite 报错 / Lua 成功: %s' % serr, ''))
            continue

        lrows = [[norm(c) for c in row] for row in r['rows']]
        srowsn = [[norm(c) for c in row] for row in srows]

        if len(lrows) != len(srowsn):
            failed += 1
            failures.append((q, '行数 %d vs %d' % (len(lrows), len(srowsn)), ''))
            continue

        ordered = 'order by' in q.lower()
        if ordered:
            same = [rowkey(a) for a in lrows] == [rowkey(b) for b in srowsn]
        else:
            same = sorted(rowkey(a) for a in lrows) == sorted(rowkey(b) for b in srowsn)

        if same:
            ok += 1
            if args.verbose:
                print('OK    %s' % q)
        else:
            failed += 1
            detail = ''
            for k in range(min(len(lrows), len(srowsn))):
                if rowkey(lrows[k]) != rowkey(srowsn[k]):
                    detail = '第 %d 行: Lua=%s | SQLite=%s' % (k + 1, lrows[k], srowsn[k])
                    break
            failures.append((q, '结果不同', detail))

    print('\n=== 对拍结果 ===')
    print('一致 %d / 跳过（已知方言差异）%d / 不一致 %d / 共 %d'
          % (ok, skipped, failed, len(queries)))
    if failures:
        print('\n--- 不一致明细 ---')
        for q, why, detail in failures:
            print('  SQL: %s\n       %s %s' % (q, why, detail))
        sys.exit(1)
    print('\nALL PASS: 与 SQLite 结果一致（已知方言差异已跳过）')


if __name__ == '__main__':
    main()
