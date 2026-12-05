MODS["questions"] = (function()
local _M = {}
local D = myRequire("data_tables")
local NULL_TAG = D.NULL

local M = {}

-- 章节表（供目录与顶栏显示）
M.CHAPTERS = {
  { id = 1, name = "第一关 · 把台账看清楚", from = "Q001", to = "Q005" },
  { id = 2, name = "第二关 · 给名录排个序", from = "Q006", to = "Q008" },
  { id = 3, name = "第三关 · 按条件挑人", from = "Q009", to = "Q019" },
  { id = 4, name = "第四关 · 汇总分组", from = "Q020", to = "Q024" },
  { id = 5, name = "第五关 · 子查询与连接", from = "Q025", to = "Q029" },
  { id = 6, name = "第六关 · 函数与窗口", from = "Q030", to = "Q042" },
}

M.Q = {}
M.order = {}

-- ===== Q001 · 调出冒险者名录 =====
M.Q["Q001"] = {
  id = "Q001",
  kp = "KP01",
  chapter = 1,
  title = "调出冒险者名录",
  story = "凯瑟琳把冒险家协会的台账往柜台上一推：「向着星辰与深渊！新来的冒险家，先把在册名录整份看一遍吧。」派蒙凑过来：「哇，好多列！」",
  task = "凯瑟琳要核对全部在册冒险者。写一条查询，把 `adventurer` 表的**所有字段**原样输出。",
  kpTitle = "SELECT 与 FROM：取出全部列",
  kpText = "一条查询最少要有 SELECT 和 FROM：SELECT 决定看哪些列，FROM 决定看哪张表。星号 * 表示「所有列，按表里的原始顺序」。适合先快速核对一张表的全貌，但正式报表里更推荐写明列名。",
  kpSyntax = "SELECT * FROM 表名;",
  kpTip = "SELECT * 就像打开冒险之证把整页属性看一遍；正式报表还是点名要哪几栏更清楚。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer;",
  refSql = "SELECT *\nFROM adventurer;",
  ordered = false,
  expected = {
    cols = { "adv_id", "code_name", "gender", "age", "region", "rank_score", "active_days", "quest_cnt", "reply_cnt" },
    rows = {
      { 1, "A-2138", "male", 21, "蒙德", 3.5, 12, 5, 20 },
      { 2, "A-3214", "female", 23, "璃月", 3.8, 20, 12, 45 },
      { 3, "B-1102", "male", 25, "稻妻", 3.2, 7, 2, 8 },
      { 4, "C-0907", "male", NULL_TAG, "须弥", 3.9, 25, 15, 60 },
      { 5, "C-4416", "female", 20, "蒙德", 3.6, 15, 8, 30 },
      { 6, "D-7781", "female", 26, "枫丹", 4.0, 30, 20, 80 },
      { 7, "E-5520", "male", 22, "璃月", NULL_TAG, 5, 1, 3 },
      { 8, "F-3308", "female", 24, "稻妻", 3.7, 18, 10, 35 },
    },
  },
}
M.order[#M.order + 1] = "Q001"

-- ===== Q002 · 只取代号与档案字段 =====
M.Q["Q002"] = {
  id = "Q002",
  kp = "KP02",
  chapter = 1,
  title = "只取代号与档案字段",
  story = "冒险之证要印一份通告，派蒙赶紧拦住：「整本抄太费纸啦，只要代号、性别、年龄和国度这四栏就好！」",
  task = "通告只需要**代号、性别、年龄、所属国度**这四列，列名保持和表里一致（`code_name, gender, age, region`），别多带别的。",
  kpTitle = "投影指定列",
  kpText = "把需要的列名依次写在 SELECT 后面，用逗号分隔，就能只取这几列。列的输出顺序就是书写顺序，和表里的顺序无关。",
  kpSyntax = "SELECT 列1, 列2, 列3 FROM 表名;",
  kpTip = "只取需要的列 = 抄委托单只抄必要的格子，省纸也省传输。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer;",
  refSql = "SELECT code_name,\n       gender,\n       age,\n       region\nFROM adventurer;",
  ordered = false,
  expected = {
    cols = { "code_name", "gender", "age", "region" },
    rows = {
      { "A-2138", "male", 21, "蒙德" },
      { "A-3214", "female", 23, "璃月" },
      { "B-1102", "male", 25, "稻妻" },
      { "C-0907", "male", NULL_TAG, "须弥" },
      { "C-4416", "female", 20, "蒙德" },
      { "D-7781", "female", 26, "枫丹" },
      { "E-5520", "male", 22, "璃月" },
      { "F-3308", "female", 24, "稻妻" },
    },
  },
}
M.order[#M.order + 1] = "Q002"

-- ===== Q003 · 统计出现过哪些国度 =====
M.Q["Q003"] = {
  id = "Q003",
  kp = "KP03",
  chapter = 1,
  title = "统计出现过哪些国度",
  story = "派蒙翻着名录念：「蒙德、璃月、蒙德、璃月……重复啦！所以到底出现过几个国度啊？」",
  task = "派蒙只想知道名录里一共出现过哪些**国度**（`region`），重复的只留一次，输出一列就行。",
  kpTitle = "DISTINCT 去重",
  kpText = "一列里出现重复值时，在列名前加 DISTINCT 可以让每个取值只保留一行。它作用于整个 SELECT 列组合，而不是单独某一列。",
  kpSyntax = "SELECT DISTINCT 列名 FROM 表名;",
  kpTip = "DISTINCT = 「去过哪几个国度」，同一国度走过十次也只算一次。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer;",
  refSql = "SELECT DISTINCT region\nFROM adventurer;",
  ordered = false,
  expected = {
    cols = { "region" },
    rows = {
      { "蒙德" },
      { "璃月" },
      { "稻妻" },
      { "须弥" },
      { "枫丹" },
    },
  },
}
M.order[#M.order + 1] = "Q003"

-- ===== Q004 · 抽样前两条代号 =====
M.Q["Q004"] = {
  id = "Q004",
  kp = "KP04",
  chapter = 1,
  title = "抽样前两条代号",
  story = "凯瑟琳笑眯眯地说：「先抽查前两位就好，剩下的……明天的委托再说。」毕竟每天也就四个委托。",
  task = "抽查台账，只取**前 2 位**冒险者的代号（`code_name`）。",
  kpTitle = "LIMIT 限制行数",
  kpText = "LIMIT n 只返回查询结果的前 n 行，常用来抽样或做分页预览。它作用在排序之后的最终结果上；不写 ORDER BY 时，行的先后由数据库决定。",
  kpSyntax = "SELECT 列名 FROM 表名 LIMIT n;",
  kpTip = "LIMIT = 每天只接四个委托，先预览前两条就好。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nLIMIT ____;",
  refSql = "SELECT code_name\nFROM adventurer\nLIMIT 2;",
  ordered = false,
  expected = {
    cols = { "code_name" },
    rows = {
      { "A-2138" },
      { "A-3214" },
    },
  },
}
M.order[#M.order + 1] = "Q004"

-- ===== Q005 · 给代号换个表头 =====
M.Q["Q005"] = {
  id = "Q005",
  kp = "KP05",
  chapter = 1,
  title = "给代号换个表头",
  story = "报表要送去枫丹的自动誊录机，机器只认 `sample_code` 这个字段名。派蒙：「换个表头而已，数据又没变！」",
  task = "抽样表交给枫丹誊录机时，代号列要显示成 `sample_code`，而且**只取前 2 行**。",
  kpTitle = "AS 列别名",
  kpText = "AS 给查询结果里的列起一个新名字，只影响表头显示，不改动原表。",
  kpSyntax = "SELECT 原列名 AS 新列名 FROM 表名;",
  kpTip = "AS 只换表头、不改原表，像给圣遗物改个备注。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nLIMIT ____;",
  refSql = "SELECT code_name AS sample_code\nFROM adventurer\nLIMIT 2;",
  ordered = false,
  expected = {
    cols = { "sample_code" },
    rows = {
      { "A-2138" },
      { "A-3214" },
    },
  },
}
M.order[#M.order + 1] = "Q005"

-- ===== Q006 · 按年龄排队 =====
M.Q["Q006"] = {
  id = "Q006",
  kp = "KP06",
  chapter = 2,
  title = "按年龄排队",
  story = "西风骑士团点名，按年龄从小到大排好队，据说排在前面的能先领到甜甜花酿鸡。",
  task = "列出代号与年龄（`code_name, age`），按**年龄从小到大**排好队。",
  kpTitle = "ORDER BY 升序",
  kpText = "ORDER BY 列名 ASC 把结果按该列从小到大排列，ASC 可以省略。注意 MySQL 里 NULL 在升序时排在最前面。",
  kpSyntax = "SELECT 列名 FROM 表名 ORDER BY 列名 ASC;",
  kpTip = "ASC 升序 = 按冒险等阶从低到高点名；MySQL 里 NULL 会排在最前面。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nORDER BY ____;",
  refSql = "SELECT code_name,\n       age\nFROM adventurer\nORDER BY age ASC;",
  ordered = true,
  expected = {
    cols = { "code_name", "age" },
    rows = {
      { "C-0907", NULL_TAG },
      { "C-4416", 20 },
      { "A-2138", 21 },
      { "E-5520", 22 },
      { "A-3214", 23 },
      { "F-3308", 24 },
      { "B-1102", 25 },
      { "D-7781", 26 },
    },
  },
}
M.order[#M.order + 1] = "Q006"

-- ===== Q007 · 先评级后年龄 =====
M.Q["Q007"] = {
  id = "Q007",
  kp = "KP07",
  chapter = 2,
  title = "先评级后年龄",
  story = "协会要排评级榜：先看评级分，同分的再比年龄。派蒙：「并列的时候总得有个说法嘛。」",
  task = "列出代号、评级分、年龄（`code_name, rank_score, age`），先按**评级分升序**，同分再按**年龄升序**。",
  kpTitle = "多列排序",
  kpText = "ORDER BY 后面可以写多个列，用逗号分隔：先按第一列排，第一列相同的再按第二列排。每一列都能单独指定 ASC 或 DESC。",
  kpSyntax = "ORDER BY 列1 ASC, 列2 ASC;",
  kpTip = "多列排序 = 先比评级、同分再比年龄，跟游戏排行榜一个道理。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nORDER BY ____;",
  refSql = "SELECT code_name,\n       rank_score,\n       age\nFROM adventurer\nORDER BY rank_score ASC,\n         age ASC;",
  ordered = true,
  expected = {
    cols = { "code_name", "rank_score", "age" },
    rows = {
      { "E-5520", NULL_TAG, 22 },
      { "B-1102", 3.2, 25 },
      { "A-2138", 3.5, 21 },
      { "C-4416", 3.6, 20 },
      { "F-3308", 3.7, 24 },
      { "A-3214", 3.8, 23 },
      { "C-0907", 3.9, NULL_TAG },
      { "D-7781", 4.0, 26 },
    },
  },
}
M.order[#M.order + 1] = "Q007"

-- ===== Q008 · 评级榜倒序 =====
M.Q["Q008"] = {
  id = "Q008",
  kp = "KP08",
  chapter = 2,
  title = "评级榜倒序",
  story = "这回反过来，从评级最高的开始念。派蒙踮起脚：「第一名有额外原石吗？」",
  task = "还是代号、评级分、年龄，这回按**评级分降序**、同分再按**年龄降序**——榜首要排在最上面。",
  kpTitle = "DESC 降序排序",
  kpText = "DESC 表示从大到小。排行榜、取最新记录等场景常配合 LIMIT 使用。多列都降序时，每一列后面都要写 DESC。",
  kpSyntax = "ORDER BY 列1 DESC, 列2 DESC;",
  kpTip = "DESC = 榜单从第一名往下念；想「取最新一条」也是它配 LIMIT。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nORDER BY ____;",
  refSql = "SELECT code_name,\n       rank_score,\n       age\nFROM adventurer\nORDER BY rank_score DESC,\n         age DESC;",
  ordered = true,
  expected = {
    cols = { "code_name", "rank_score", "age" },
    rows = {
      { "D-7781", 4.0, 26 },
      { "C-0907", 3.9, NULL_TAG },
      { "A-3214", 3.8, 23 },
      { "F-3308", 3.7, 24 },
      { "C-4416", 3.6, 20 },
      { "A-2138", 3.5, 21 },
      { "B-1102", 3.2, 25 },
      { "E-5520", NULL_TAG, 22 },
    },
  },
}
M.order[#M.order + 1] = "Q008"

-- ===== Q009 · 筛出璃月冒险者 =====
M.Q["Q009"] = {
  id = "Q009",
  kp = "KP09",
  chapter = 3,
  title = "筛出璃月冒险者",
  story = "钟离托人办件事，指明只要璃月籍的冒险者——「契约嘛，总要写得清清楚楚」。（他照例没带摩拉。）",
  task = "钟离的契约只认璃月：只保留 `region = '璃月'` 的记录，输出代号与国度。",
  kpTitle = "WHERE 等值过滤",
  kpText = "WHERE 后面跟一个判断条件，只有条件为真的行才会进入结果。文本值要用单引号包起来，数值不用。",
  kpSyntax = "SELECT 列名 FROM 表名 WHERE 列 = '值';",
  kpTip = "WHERE 是关卡门口的守卫，只有条件为真才放行；文本值记得加单引号。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____;",
  refSql = "SELECT code_name,\n       region\nFROM adventurer\nWHERE region = '璃月';",
  ordered = false,
  expected = {
    cols = { "code_name", "region" },
    rows = {
      { "A-3214", "璃月" },
      { "E-5520", "璃月" },
    },
  },
}
M.order[#M.order + 1] = "Q009"

-- ===== Q010 · 年龄超过 24 岁 =====
M.Q["Q010"] = {
  id = "Q010",
  kp = "KP10",
  chapter = 3,
  title = "年龄超过 24 岁",
  story = "协会要挑年过 24 的资深冒险者去带新人。留意：没填年龄的人既不算「超过」，也不算「没超过」。",
  task = "挑出 `age > 24` 的资深冒险者，输出代号、性别、年龄、国度。",
  kpTitle = "比较运算符",
  kpText = "WHERE 里可以用 >、<、>=、<=、=、<>（或 !=）做数值与日期比较。注意 NULL 与任何值比较的结果都是「未知」，既不会被 > 选中，也不会被 <> 选中。",
  kpSyntax = "SELECT 列名 FROM 表名 WHERE 数值列 > n;",
  kpTip = "没填的年龄是 NULL，跟谁比较都「未知」——既不算大于，也不算不等于。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____;",
  refSql = "SELECT code_name,\n       gender,\n       age,\n       region\nFROM adventurer\nWHERE age > 24;",
  ordered = false,
  expected = {
    cols = { "code_name", "gender", "age", "region" },
    rows = {
      { "B-1102", "male", 25, "稻妻" },
      { "D-7781", "female", 26, "枫丹" },
    },
  },
}
M.order[#M.order + 1] = "Q010"

-- ===== Q011 · 20 到 23 岁之间 =====
M.Q["Q011"] = {
  id = "Q011",
  kp = "KP11",
  chapter = 3,
  title = "20 到 23 岁之间",
  story = "青年组的招募范围是 20 到 23 岁，两端都算。派蒙：「刚好 20 的也能进哦！」",
  task = "青年组的范围是 `age BETWEEN 20 AND 23`（**含 20 和 23**），输出代号、性别、年龄。",
  kpTitle = "BETWEEN 区间",
  kpText = "BETWEEN a AND b 等价于 >= a AND <= b，两端都包含。数值和日期都能用。",
  kpSyntax = "WHERE 列 BETWEEN 下限 AND 上限;",
  kpTip = "BETWEEN 是「含头含尾」的区间，别把端点漏掉。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____;",
  refSql = "SELECT code_name,\n       gender,\n       age\nFROM adventurer\nWHERE age BETWEEN 20 AND 23;",
  ordered = false,
  expected = {
    cols = { "code_name", "gender", "age" },
    rows = {
      { "A-2138", "male", 21 },
      { "A-3214", "female", 23 },
      { "C-4416", "female", 20 },
      { "E-5520", "male", 22 },
    },
  },
}
M.order[#M.order + 1] = "Q011"

-- ===== Q012 · 排除蒙德的记录 =====
M.Q["Q012"] = {
  id = "Q012",
  kp = "KP12",
  chapter = 3,
  title = "排除蒙德的记录",
  story = "温迪听说名单要排除蒙德人，一下子从酒馆里抬起头：「诶？我可没偷懒呀！」——不过没填国度的记录，可不会被「不等」挑出来。",
  task = "名单里不要蒙德人（`region <> '蒙德'`），输出代号、性别、年龄、国度。",
  kpTitle = "不等与排除",
  kpText = "<> 与 != 都表示「不等于」。NULL 参与时结果仍是「未知」，不会被选中。",
  kpSyntax = "WHERE 列 <> '值';",
  kpTip = "排除某类记录就用 <>；但 NULL 不会被 <> 选中，要单独处理。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____;",
  refSql = "SELECT code_name,\n       gender,\n       age,\n       region\nFROM adventurer\nWHERE region <> '蒙德';",
  ordered = false,
  expected = {
    cols = { "code_name", "gender", "age", "region" },
    rows = {
      { "A-3214", "female", 23, "璃月" },
      { "B-1102", "male", 25, "稻妻" },
      { "C-0907", "male", NULL_TAG, "须弥" },
      { "D-7781", "female", 26, "枫丹" },
      { "E-5520", "male", 22, "璃月" },
      { "F-3308", "female", 24, "稻妻" },
    },
  },
}
M.order[#M.order + 1] = "Q012"

-- ===== Q013 · 剔除年龄缺失的记录 =====
M.Q["Q013"] = {
  id = "Q013",
  kp = "KP13",
  chapter = 3,
  title = "剔除年龄缺失的记录",
  story = "教令院交上来的档案总有人不填年龄。纳西妲提醒：「空值不是 0 岁，也不是空字符串，得单独处理哦。」",
  task = "教令院漏填的年龄要剔掉（`age IS NOT NULL`），只保留有值的行，输出代号、性别、年龄、国度。",
  kpTitle = "IS NULL 判空",
  kpText = "判断「这一格没填」必须用 IS NULL / IS NOT NULL，不能写 = NULL——NULL 与任何值比较都是「未知」。",
  kpSyntax = "WHERE 列 IS NOT NULL;",
  kpTip = "NULL 是个特殊状态，不是 0 也不是空字符串，只能用 IS NULL 判断。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____;",
  refSql = "SELECT code_name,\n       gender,\n       age,\n       region\nFROM adventurer\nWHERE age IS NOT NULL;",
  ordered = false,
  expected = {
    cols = { "code_name", "gender", "age", "region" },
    rows = {
      { "A-2138", "male", 21, "蒙德" },
      { "A-3214", "female", 23, "璃月" },
      { "B-1102", "male", 25, "稻妻" },
      { "C-4416", "female", 20, "蒙德" },
      { "D-7781", "female", 26, "枫丹" },
      { "E-5520", "male", 22, "璃月" },
      { "F-3308", "female", 24, "稻妻" },
    },
  },
}
M.order[#M.order + 1] = "Q013"

-- ===== Q014 · 男性且评级高于 3.5 =====
M.Q["Q014"] = {
  id = "Q014",
  kp = "KP14",
  chapter = 3,
  title = "男性且评级高于 3.5",
  story = "双重筛选：既是男性、评级分又严格高于 3.50。派蒙：「条件越多，名单越短啦。」",
  task = "双重筛选：`gender = 'male'` **且** `rank_score > 3.5`，输出代号、性别、年龄、国度、评级分。",
  kpTitle = "AND 组合条件",
  kpText = "AND 表示两个条件都要满足。可以用括号改变优先级，但 AND 本身优先级高于 OR。",
  kpSyntax = "WHERE 条件1 AND 条件2;",
  kpTip = "AND = 双重筛选，两个条件都得成立才放行。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____;",
  refSql = "SELECT code_name,\n       gender,\n       age,\n       region,\n       rank_score\nFROM adventurer\nWHERE gender = 'male'\n  AND rank_score > 3.5;",
  ordered = false,
  expected = {
    cols = { "code_name", "gender", "age", "region", "rank_score" },
    rows = {
      { "C-0907", "male", NULL_TAG, "须弥", 3.9 },
    },
  },
}
M.order[#M.order + 1] = "Q014"

-- ===== Q015 · 璃月或高分 =====
M.Q["Q015"] = {
  id = "Q015",
  kp = "KP15",
  chapter = 3,
  title = "璃月或高分",
  story = "往生堂的邀请名单很宽松：璃月籍，或者评级分高于 3.70 都行。但 AND 和 OR 混在一起时，记得加括号。",
  task = "往生堂的名单：`region = '璃月'` **或** `rank_score > 3.7`，请用 `OR` 连接，输出代号、性别、年龄、国度、评级分。",
  kpTitle = "OR 组合条件",
  kpText = "OR 表示满足任一条件即可。AND 与 OR 混用时建议加括号，避免优先级误读。",
  kpSyntax = "WHERE 条件1 OR 条件2;",
  kpTip = "OR = 任一名单命中就算，像两份推荐名单取并集。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____;",
  refSql = "SELECT code_name,\n       gender,\n       age,\n       region,\n       rank_score\nFROM adventurer\nWHERE region = '璃月'\n  OR rank_score > 3.7;",
  ordered = false,
  expected = {
    cols = { "code_name", "gender", "age", "region", "rank_score" },
    rows = {
      { "A-3214", "female", 23, "璃月", 3.8 },
      { "C-0907", "male", NULL_TAG, "须弥", 3.9 },
      { "D-7781", "female", 26, "枫丹", 4.0 },
      { "E-5520", "male", 22, "璃月", NULL_TAG },
    },
  },
}
M.order[#M.order + 1] = "Q015"

-- ===== Q016 · 指定三个国度 =====
M.Q["Q016"] = {
  id = "Q016",
  kp = "KP16",
  chapter = 3,
  title = "指定三个国度",
  story = "七国巡礼先走前三站：蒙德、璃月、稻妻。用 IN 一次列完，比连写三个条件清爽得多。",
  task = "七国巡礼前三站：只要 `region IN ('蒙德','璃月','稻妻')` 的冒险者，输出代号、性别、年龄、国度、评级分。",
  kpTitle = "IN 列表匹配",
  kpText = "IN (值1, 值2, ...) 等价于一串 OR，写法更短、更好读。",
  kpSyntax = "WHERE 列 IN ('值1','值2','值3');",
  kpTip = "IN 是「点名册」，点到名的都放行。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____;",
  refSql = "SELECT code_name, gender, age, region, rank_score\nFROM adventurer\nWHERE region IN ('蒙德', '璃月', '稻妻');",
  ordered = false,
  expected = {
    cols = { "code_name", "gender", "age", "region", "rank_score" },
    rows = {
      { "A-2138", "male", 21, "蒙德", 3.5 },
      { "A-3214", "female", 23, "璃月", 3.8 },
      { "B-1102", "male", 25, "稻妻", 3.2 },
      { "C-4416", "female", 20, "蒙德", 3.6 },
      { "E-5520", "male", 22, "璃月", NULL_TAG },
      { "F-3308", "female", 24, "稻妻", 3.7 },
    },
  },
}
M.order[#M.order + 1] = "Q016"

-- ===== Q017 · 两组条件取并集 =====
M.Q["Q017"] = {
  id = "Q017",
  kp = "KP17",
  chapter = 3,
  title = "两组条件取并集",
  story = "协会同时收到两份推荐名单：「蒙德且高分」和「璃月且更高分」，要合并成一份。括号不写清楚，条件就会打架。",
  task = "两份推荐名单取并集：「**蒙德且评级分 > 3.50**」或「**璃月且评级分 > 3.80**」，按代号升序，输出代号、性别、年龄、国度、评级分。",
  kpTitle = "括号与优先级",
  kpText = "括号强制先算内部条件。AND 优先于 OR，所以「A OR B AND C」等于「A OR (B AND C)」，要小心。",
  kpSyntax = "WHERE (条件1 AND 条件2) OR (条件3 AND 条件4);",
  kpTip = "复杂条件一律加括号，别靠记优先级。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____\nORDER BY ____;",
  refSql = "SELECT code_name,\n       gender,\n       age,\n       region,\n       rank_score\nFROM adventurer\nWHERE (region = '蒙德'\n       AND rank_score > 3.5)\n  OR (region = '璃月'\n      AND rank_score > 3.8)\nORDER BY code_name;",
  ordered = true,
  expected = {
    cols = { "code_name", "gender", "age", "region", "rank_score" },
    rows = {
      { "C-4416", "female", 20, "蒙德", 3.6 },
    },
  },
}
M.order[#M.order + 1] = "Q017"

-- ===== Q018 · 国度名里带「月」 =====
M.Q["Q018"] = {
  id = "Q018",
  kp = "KP18",
  chapter = 3,
  title = "国度名里带「月」",
  story = "派蒙想找名字里带「月」的国度。翻了一圈：璃月算一个——「月亮」这个话题，挪德卡莱的人可有得聊了。",
  task = "找出国度名里**带「月」字**的（`LIKE '%月%'`），输出代号、年龄、国度。",
  kpTitle = "LIKE 模糊匹配",
  kpText = "LIKE 配合通配符：% 表示任意多个字符，_ 表示任意一个字符。",
  kpSyntax = "WHERE 列 LIKE '%关键词%';",
  kpTip = "LIKE 是「名字里带这个字的都找来」。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____;",
  refSql = "SELECT code_name,\n       age,\n       region\nFROM adventurer\nWHERE region LIKE '%月%';",
  ordered = false,
  expected = {
    cols = { "code_name", "age", "region" },
    rows = {
      { "A-3214", 23, "璃月" },
      { "E-5520", 22, "璃月" },
    },
  },
}
M.order[#M.order + 1] = "Q018"

-- ===== Q019 · 校验联络号码格式 =====
M.Q["Q019"] = {
  id = "Q019",
  kp = "KP19",
  chapter = 3,
  title = "校验联络号码格式",
  story = "协会联络簿要做格式校验：琴、刻晴、宵宫、钟离、纳西妲几位都登记了号码，可有人把字母填了进去。派蒙：「纳西妲大人的号码怎么会是 abc-defg 呀？」",
  task = "联络号码要合法：**10 位数字、首位不为 0**；允许写成 `138-012-3456`，也允许 `1391234567`（连字符可有可无，只能出现在第 3 位与第 7 位数字之后）。用 `REGEXP` 找出合法号码，**按 id 升序**输出全部字段。",
  kpTitle = "REGEXP 正则校验",
  kpText = "REGEXP 用正则表达式匹配。^ 表示开头，$ 表示结尾，[0-9] 表示数字，{n} 表示重复 n 次，-? 表示可选的连字符。",
  kpSyntax = "WHERE 列 REGEXP '^[1-9][0-9]{2}-?[0-9]{3}-?[0-9]{4}$';",
  kpTip = "REGEXP 用来校验格式，比 LIKE 更严格。",
  tables = { "contacts" },
  skeleton = "SELECT ____\nFROM contacts\nWHERE ____\nORDER BY ____;",
  refSql = "SELECT id,\n       name,\n       phone\nFROM contacts\nWHERE phone REGEXP '^[1-9][0-9]{2}-?[0-9]{3}-?[0-9]{4}$'\nORDER BY id;",
  ordered = true,
  expected = {
    cols = { "id", "name", "phone" },
    rows = {
      { 1, "琴", "138-012-3456" },
      { 3, "宵宫", 1391234567 },
      { 4, "钟离", "139-888-0000" },
    },
  },
}
M.order[#M.order + 1] = "Q019"

-- ===== Q020 · 蒙德的最高评级 =====
M.Q["Q020"] = {
  id = "Q020",
  kp = "KP20",
  chapter = 4,
  title = "蒙德的最高评级",
  story = "西风骑士团想知道蒙德冒险者的评级天花板有多高。派蒙：「最高分那位，是不是传说中的……」",
  task = "求蒙德冒险者的**最高评级分**，结果列名用 `top_score`。",
  kpTitle = "MAX / MIN 求极值",
  kpText = "MAX(列) 求最大值，MIN(列) 求最小值。聚合函数会把多行压成一个值，NULL 会被忽略。",
  kpSyntax = "SELECT MAX(列名) AS 别名 FROM 表名;",
  kpTip = "MAX = 找出最高分那一位。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____;",
  refSql = "SELECT MAX(rank_score) AS top_score\nFROM adventurer\nWHERE region = '蒙德';",
  ordered = false,
  expected = {
    cols = { "top_score" },
    rows = {
      { 3.6 },
    },
  },
}
M.order[#M.order + 1] = "Q020"

-- ===== Q021 · 女性人数与平均评级 =====
M.Q["Q021"] = {
  id = "Q021",
  kp = "KP21",
  chapter = 4,
  title = "女性人数与平均评级",
  story = "协会做人口普查：女性冒险者有多少人，平均评级又是多少？派蒙：「数人头和算平均可不一样哦。」",
  task = "统计女性冒险者的**人数**与**平均评级分**（保留 1 位小数），列名分别为 `member_cnt` 与 `avg_score`。",
  kpTitle = "COUNT 与 AVG",
  kpText = "COUNT(*) 数行数，COUNT(列) 只数该列非 NULL 的个数。AVG(列) 求平均，自动忽略 NULL。ROUND(x, n) 保留 n 位小数。",
  kpSyntax = "SELECT COUNT(*) AS cnt, ROUND(AVG(列名), 1) AS avg FROM 表名;",
  kpTip = "COUNT(*) 数人头，COUNT(列) 数填了的人数。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____;",
  refSql = "SELECT COUNT(*) AS member_cnt,\n       ROUND(AVG(rank_score), 1) AS avg_score\nFROM adventurer\nWHERE gender = 'female';",
  ordered = false,
  expected = {
    cols = { "member_cnt", "avg_score" },
    rows = {
      { 4, 3.8 },
    },
  },
}
M.order[#M.order + 1] = "Q021"

-- ===== Q022 · 按国度与性别汇总 =====
M.Q["Q022"] = {
  id = "Q022",
  kp = "KP22",
  chapter = 4,
  title = "按国度与性别汇总",
  story = "七国档案要按「国度 + 性别」切成一个个小格子，每格单独算人数、活跃天数和委托数。",
  task = "按**所属国度 + 性别**分组，统计每组人数、近 30 天平均活跃天数、平均完成委托数（两个平均值都保留 1 位小数），输出国度、性别、人数、平均活跃、平均委托。",
  kpTitle = "GROUP BY 分组统计",
  kpText = "GROUP BY 按某列分组，每组算一次聚合。SELECT 里非聚合的列必须出现在 GROUP BY 里。",
  kpSyntax = "SELECT 分组列, COUNT(*) FROM 表名 GROUP BY 分组列;",
  kpTip = "GROUP BY = 按国度把人分堆，每堆各算各的。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nGROUP BY ____;",
  refSql = "SELECT region,\n       gender,\n       COUNT(*) AS member_cnt,\n       ROUND(AVG(active_days), 1) AS avg_active,\n       ROUND(AVG(quest_cnt), 1) AS avg_quest\nFROM adventurer\nGROUP BY region,\n         gender;",
  ordered = false,
  expected = {
    cols = { "region", "gender", "member_cnt", "avg_active", "avg_quest" },
    rows = {
      { "蒙德", "male", 1, 12.0, 5.0 },
      { "璃月", "female", 1, 20.0, 12.0 },
      { "稻妻", "male", 1, 7.0, 2.0 },
      { "须弥", "male", 1, 25.0, 15.0 },
      { "蒙德", "female", 1, 15.0, 8.0 },
      { "枫丹", "female", 1, 30.0, 20.0 },
      { "璃月", "male", 1, 5.0, 1.0 },
      { "稻妻", "female", 1, 18.0, 10.0 },
    },
  },
}
M.order[#M.order + 1] = "Q022"

-- ===== Q023 · 找出低活跃国度 =====
M.Q["Q023"] = {
  id = "Q023",
  kp = "KP23",
  chapter = 4,
  title = "找出低活跃国度",
  story = "凯瑟琳皱起眉：哪些国度的平均委托量偏低？「分组之后再筛组」这句话，得用 HAVING 才说得清。",
  task = "按国度求平均完成委托数与平均协办数，只保留**平均委托数 < 8 或平均协办数 < 30** 的国度，输出国度、平均委托数、平均协办数。",
  kpTitle = "HAVING 分组后筛选",
  kpText = "HAVING 在分组之后过滤，条件里可以写聚合函数。WHERE 在分组之前过滤，不能写聚合。",
  kpSyntax = "GROUP BY 列 HAVING AVG(列) < 值;",
  kpTip = "WHERE 管单行，HAVING 管整组。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nGROUP BY ____\nHAVING ____;",
  refSql = "SELECT region,\n       AVG(quest_cnt) AS avg_quest,\n       AVG(reply_cnt) AS avg_reply\nFROM adventurer\nGROUP BY region\nHAVING AVG(quest_cnt) < 8\nOR AVG(reply_cnt) < 30;",
  ordered = false,
  expected = {
    cols = { "region", "avg_quest", "avg_reply" },
    rows = {
      { "蒙德", 6.5, 25.0 },
      { "璃月", 6.5, 24.0 },
      { "稻妻", 6.0, 21.5 },
    },
  },
}
M.order[#M.order + 1] = "Q023"

-- ===== Q024 · 国度委托榜 =====
M.Q["Q024"] = {
  id = "Q024",
  kp = "KP24",
  chapter = 4,
  title = "国度委托榜",
  story = "把各国度的平均委托量从小到大排一排，谁最勤快一目了然。温迪：「……为什么蒙德排在前面？」",
  task = "按国度求平均完成委托数，按这个平均值**升序**输出国度与平均委托数。",
  kpTitle = "分组后排序",
  kpText = "GROUP BY 之后可以 ORDER BY 聚合结果，也可以直接用 SELECT 里起的别名排序。",
  kpSyntax = "GROUP BY 列 ORDER BY 聚合别名 ASC;",
  kpTip = "先分堆再排名，榜单就出来了。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nGROUP BY ____\nORDER BY ____;",
  refSql = "SELECT region,\n       AVG(quest_cnt) AS avg_quest\nFROM adventurer\nGROUP BY region\nORDER BY avg_quest ASC;",
  ordered = true,
  expected = {
    cols = { "region", "avg_quest" },
    rows = {
      { "稻妻", 6.0 },
      { "蒙德", 6.5 },
      { "璃月", 6.5 },
      { "须弥", 15.0 },
      { "枫丹", 20.0 },
    },
  },
}
M.order[#M.order + 1] = "Q024"

-- ===== Q025 · 高于平均评级的冒险者 =====
M.Q["Q025"] = {
  id = "Q025",
  kp = "KP25",
  chapter = 5,
  title = "高于平均评级的冒险者",
  story = "想找出评级高于全表平均线的冒险者。派蒙：「平均线在哪儿呀？」——先跑一条子查询把它算出来。",
  task = "找出评级分**高于全表平均评级分**的冒险者，输出代号与评级分，按评级分**降序**。",
  kpTitle = "子查询：拿平均值做门槛",
  kpText = "子查询是写在括号里的另一条 SELECT。放在比较运算符右边时，它必须只返回一个值。",
  kpSyntax = "WHERE 列 > (SELECT AVG(列) FROM 表名);",
  kpTip = "先算出门槛，再拿门槛去筛人。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____ > (SELECT ____ FROM ____)\nORDER BY ____;",
  refSql = "SELECT code_name,\n       rank_score\nFROM adventurer\nWHERE rank_score >\n    (SELECT AVG(rank_score)\n     FROM adventurer)\nORDER BY rank_score DESC;",
  ordered = true,
  expected = {
    cols = { "code_name", "rank_score" },
    rows = {
      { "D-7781", 4.0 },
      { "C-0907", 3.9 },
      { "A-3214", 3.8 },
      { "F-3308", 3.7 },
    },
  },
}
M.order[#M.order + 1] = "Q025"

-- ===== Q026 · 有委托记录者的人均委托量 =====
M.Q["Q026"] = {
  id = "Q026",
  kp = "KP26",
  chapter = 5,
  title = "有委托记录者的人均委托量",
  story = "统计「有过委托记录」的人均委托次数。派蒙：「分母要数人，不是数记录条数哦！」",
  task = "统计每个国度里「**有过委托记录**」的冒险者人均委托次数（该国度委托记录条数 ÷ 有记录的冒险者人数），输出国度与人均次数，按国度升序。",
  kpTitle = "JOIN 两表连接",
  kpText = "JOIN ... ON 把两张表按条件拼起来。表可以起别名（a、l），引用列时写「别名.列名」避免歧义。",
  kpSyntax = "FROM 表1 a JOIN 表2 l ON a.列 = l.列;",
  kpTip = "JOIN = 按编号把两份台账对起来。",
  tables = { "adventurer", "quest_log" },
  skeleton = "SELECT ____\nFROM adventurer\nGROUP BY ____\nORDER BY ____;",
  refSql = "SELECT a.region,\n       COUNT(l.log_id) / COUNT(DISTINCT a.adv_id) AS avg_logs\nFROM adventurer a\nJOIN quest_log l ON a.adv_id = l.adv_id\nGROUP BY a.region\nORDER BY a.region;",
  ordered = true,
  expected = {
    cols = { "region", "avg_logs" },
    rows = {
      { "枫丹", 1.0 },
      { "璃月", 3.0 },
      { "稻妻", 2.0 },
      { "蒙德", 2.5 },
      { "须弥", 1.0 },
    },
  },
}
M.order[#M.order + 1] = "Q026"

-- ===== Q027 · 各国度各难度的委托量 =====
M.Q["Q027"] = {
  id = "Q027",
  kp = "KP27",
  chapter = 5,
  title = "各国度各难度的委托量",
  story = "名录接上委托记录，再接上委托目录，才能知道各国度、各难度各开了多少单。一行到底代表什么，先想清楚。",
  task = "按**国度 + 委托难度**分组统计委托记录条数，输出国度、难度、条数，按国度与难度升序。",
  kpTitle = "三表连接",
  kpText = "可以连续 JOIN 多张表，每张表都要写自己的 ON 条件。",
  kpSyntax = "FROM t1 a JOIN t2 b ON a.x=b.x JOIN t3 c ON b.y=c.y;",
  kpTip = "三张表就像三本台账，靠编号串成一条线。",
  tables = { "adventurer", "quest_catalog", "quest_log" },
  skeleton = "SELECT ____\nFROM adventurer\nGROUP BY ____\nORDER BY ____;",
  refSql = "SELECT a.region,\n       c.difficulty,\n       COUNT(*) AS log_cnt\nFROM adventurer a\nJOIN quest_log l ON a.adv_id = l.adv_id\nJOIN quest_catalog c ON l.quest_id = c.quest_id\nGROUP BY a.region,\n         c.difficulty\nORDER BY a.region,\n         c.difficulty;",
  ordered = true,
  expected = {
    cols = { "region", "difficulty", "log_cnt" },
    rows = {
      { "枫丹", "easy", 1 },
      { "璃月", "easy", 2 },
      { "璃月", "hard", 1 },
      { "稻妻", "easy", 1 },
      { "稻妻", "normal", 1 },
      { "蒙德", "easy", 2 },
      { "蒙德", "hard", 2 },
      { "蒙德", "normal", 1 },
      { "须弥", "easy", 1 },
    },
  },
}
M.order[#M.order + 1] = "Q027"

-- ===== Q028 · 蒙德各难度的委托量 =====
M.Q["Q028"] = {
  id = "Q028",
  kp = "KP28",
  chapter = 5,
  title = "蒙德各难度的委托量",
  story = "只看蒙德冒险者的委托记录，按难度统计条数。WHERE 要写在所有 JOIN 之后。",
  task = "只看**蒙德**冒险者的委托记录，按难度统计条数，输出难度与条数，按**条数降序**。",
  kpTitle = "连接后再筛选分组",
  kpText = "JOIN、WHERE、GROUP BY、ORDER BY 可以一起用，执行顺序是 FROM → WHERE → GROUP BY → HAVING → SELECT → ORDER BY → LIMIT。",
  kpSyntax = "FROM ... JOIN ... ON ... WHERE ... GROUP BY ... ORDER BY ...;",
  kpTip = "按顺序想，就不会写乱。",
  tables = { "adventurer", "quest_catalog", "quest_log" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____\nGROUP BY ____\nORDER BY ____;",
  refSql = "SELECT c.difficulty,\n       COUNT(*) AS log_cnt\nFROM adventurer a\nJOIN quest_log l ON a.adv_id = l.adv_id\nJOIN quest_catalog c ON l.quest_id = c.quest_id\nWHERE a.region = '蒙德'\nGROUP BY c.difficulty\nORDER BY log_cnt DESC;",
  ordered = true,
  expected = {
    cols = { "difficulty", "log_cnt" },
    rows = {
      { "easy", 2 },
      { "hard", 2 },
      { "normal", 1 },
    },
  },
}
M.order[#M.order + 1] = "Q028"

-- ===== Q029 · 两份名单上下拼接 =====
M.Q["Q029"] = {
  id = "Q029",
  kp = "KP29",
  chapter = 5,
  title = "两份名单上下拼接",
  story = "「蒙德名单」和「男性名单」上下贴在一起，重叠的人要各留一次。派蒙：「一个人出现两次？」「对，UNION ALL 就是不去重。」",
  task = "把「蒙德的冒险者」和「性别为男性的冒险者」两份名单**上下拼接**，输出代号、性别、年龄、评级分；重叠的记录两份**各留一次**（`UNION ALL`）。",
  kpTitle = "UNION ALL 上下拼接",
  kpText = "UNION ALL 把两个查询结果上下拼起来，保留重复行。UNION（不带 ALL）会去重。两边的列数和类型要一致。",
  kpSyntax = "SELECT ... UNION ALL SELECT ...;",
  kpTip = "UNION ALL 是「两份名单直接摞一起」。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____;",
  refSql = "SELECT code_name,\n       gender,\n       age,\n       rank_score\nFROM adventurer\nWHERE region = '蒙德'\nUNION ALL\nSELECT code_name,\n       gender,\n       age,\n       rank_score\nFROM adventurer\nWHERE gender = 'male';",
  ordered = false,
  expected = {
    cols = { "code_name", "gender", "age", "rank_score" },
    rows = {
      { "A-2138", "male", 21, 3.5 },
      { "C-4416", "female", 20, 3.6 },
      { "A-2138", "male", 21, 3.5 },
      { "B-1102", "male", 25, 3.2 },
      { "C-0907", "male", NULL_TAG, 3.9 },
      { "E-5520", "male", 22, NULL_TAG },
    },
  },
}
M.order[#M.order + 1] = "Q029"

-- ===== Q030 · 两档年龄段人数 =====
M.Q["Q030"] = {
  id = "Q030",
  kp = "KP30",
  chapter = 6,
  title = "两档年龄段人数",
  story = "协会按年龄分「25 岁以下 / 25 岁及以上」两组统计人数。教令院又漏填了一个年龄，就归到前一组吧。",
  task = "按年龄分「**25 岁以下**」和「**25 岁及以上**」两组统计人数；年龄为空的**计入「25 岁以下」**。输出组别与人数。",
  kpTitle = "CASE WHEN 分档",
  kpText = "CASE WHEN 条件 THEN 值 ... ELSE 值 END 做条件分支。可以在 SELECT 里造新列，也能在 GROUP BY 里按它分组。",
  kpSyntax = "SELECT CASE WHEN 条件 THEN '档A' ELSE '档B' END AS 档 FROM 表名;",
  kpTip = "CASE 是「按规则贴标签」。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nGROUP BY ____;",
  refSql = "SELECT CASE WHEN age < 25 OR age IS NULL THEN '25岁以下'\n            ELSE '25岁及以上' END AS age_group,\n       COUNT(*) AS member_cnt\nFROM adventurer\nGROUP BY age_group;",
  ordered = false,
  expected = {
    cols = { "age_group", "member_cnt" },
    rows = {
      { "25岁以下", 6 },
      { "25岁及以上", 2 },
    },
  },
}
M.order[#M.order + 1] = "Q030"

-- ===== Q031 · 三档年龄段明细 =====
M.Q["Q031"] = {
  id = "Q031",
  kp = "KP31",
  chapter = 6,
  title = "三档年龄段明细",
  story = "给每位冒险者贴标签：少年、青年、资深，年龄没填的写「未知」。派蒙：「『未知』也算一个档位呀。」",
  task = "给每位冒险者贴年龄段标签：`age < 20` 记「少年」、`20~24` 记「青年」、`>= 25` 记「资深」、空值记「未知」。输出代号、性别与年龄段。",
  kpTitle = "多分支 CASE",
  kpText = "CASE 可以写多个 WHEN，从上往下匹配，命中第一个就返回。都不命中时走 ELSE；没有 ELSE 则返回 NULL。",
  kpSyntax = "CASE WHEN c1 THEN v1 WHEN c2 THEN v2 ELSE v3 END",
  kpTip = "从上往下判，先命中先算数。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer;",
  refSql = "SELECT code_name,\n       gender,\n       CASE\n           WHEN age IS NULL THEN '未知'\n           WHEN age < 20 THEN '少年'\n           WHEN age <= 24 THEN '青年'\n           ELSE '资深'\n       END AS age_band\nFROM adventurer;",
  ordered = false,
  expected = {
    cols = { "code_name", "gender", "age_band" },
    rows = {
      { "A-2138", "male", "青年" },
      { "A-3214", "female", "青年" },
      { "B-1102", "male", "资深" },
      { "C-0907", "male", "未知" },
      { "C-4416", "female", "青年" },
      { "D-7781", "female", "资深" },
      { "E-5520", "male", "青年" },
      { "F-3308", "female", "青年" },
    },
  },
}
M.order[#M.order + 1] = "Q031"

-- ===== Q032 · 8 月每日委托量 =====
M.Q["Q032"] = {
  id = "Q032",
  kp = "KP32",
  chapter = 6,
  title = "8 月每日委托量",
  story = "凯瑟琳要统计 8 月每天发出去多少委托。用「月初 ≤ 日期 < 次月初」圈范围，比 BETWEEN 更稳妥。",
  task = "统计 **2026 年 8 月**每天的委托记录条数，输出「日」（1–31 的数字）与条数，**按日升序**。",
  kpTitle = "日期函数取日",
  kpText = "DAY(日期) 取「日」，MONTH 取月，YEAR 取年。日期字符串可以直接比较大小（格式必须是 YYYY-MM-DD）。",
  kpSyntax = "SELECT DAY(日期列) AS d FROM 表名 WHERE 日期列 >= '2026-08-01';",
  kpTip = "日期字符串按字典序比就是按时间比。",
  tables = { "quest_log" },
  skeleton = "SELECT ____\nFROM quest_log\nWHERE ____\nGROUP BY ____\nORDER BY ____;",
  refSql = "SELECT DAY(log_date) AS d,\n       COUNT(*) AS log_cnt\nFROM quest_log\nWHERE log_date >= '2026-08-01'\n  AND log_date < '2026-09-01'\nGROUP BY DAY(log_date)\nORDER BY d;",
  ordered = true,
  expected = {
    cols = { "d", "log_cnt" },
    rows = {
      { 1, 3 },
      { 2, 3 },
      { 3, 3 },
      { 5, 1 },
      { 8, 1 },
    },
  },
}
M.order[#M.order + 1] = "Q032"

-- ===== Q033 · 次日回访比例 =====
M.Q["Q033"] = {
  id = "Q033",
  kp = "KP33",
  chapter = 6,
  title = "次日回访比例",
  story = "「今天来接委托的人，明天还会再来吗？」——算一个次日回访比例，派蒙说这叫「真爱粉浓度」。",
  task = "把「某天有委托记录」视为一次到访，求所有到访中**同一冒险者第二天也有委托记录**的比例（保留 3 位小数），列名 `retention`。",
  kpTitle = "相关子查询与留存",
  kpText = "EXISTS 子查询可以引用外层的列（相关子查询）。DATE_ADD(d, INTERVAL 1 DAY) 把日期往后推一天。",
  kpSyntax = "WHERE EXISTS (SELECT 1 FROM t n\n              WHERE n.k = t.k\n                AND n.d = DATE_ADD(t.d, INTERVAL 1 DAY))",
  kpTip = "相关子查询是「每读一行，就去子表里问一次」。",
  tables = { "quest_log" },
  skeleton = "SELECT ____\nFROM quest_log\nWHERE ____ > (SELECT ____ FROM ____);",
  refSql = "SELECT ROUND(\n         SUM(CASE WHEN EXISTS (\n               SELECT 1 FROM quest_log n\n               WHERE n.adv_id = t.adv_id\n                 AND n.log_date = DATE_ADD(t.log_date, INTERVAL 1 DAY)\n             ) THEN 1 ELSE 0 END) / COUNT(*), 3\n       ) AS retention\nFROM (SELECT DISTINCT adv_id, log_date FROM quest_log) t;",
  ordered = false,
  expected = {
    cols = { "retention" },
    rows = {
      { 0.273 },
    },
  },
}
M.order[#M.order + 1] = "Q033"

-- ===== Q034 · 从报名串里取性别 =====
M.Q["Q034"] = {
  id = "Q034",
  kp = "KP34",
  chapter = 6,
  title = "从报名串里取性别",
  story = "报名表被写成一坨逗号串「身高,体重,年龄,性别」。先不管格式，把末段的性别切出来统计人数。",
  task = "`registration.profile` 是「**身高,体重,年龄,性别**」的逗号串。取出**末段的性别**，统计各性别的报名人数，输出性别与人数。",
  kpTitle = "SUBSTRING_INDEX 拆字符串",
  kpText = "SUBSTRING_INDEX(str, delim, n)：n 为正取前 n 段，n 为负取后 n 段。常用来拆逗号串。",
  kpSyntax = "SUBSTRING_INDEX(串, ',', -1)",
  kpTip = "逗号串拆段：-1 是最后一段，3 是前三段。",
  tables = { "registration" },
  skeleton = "SELECT ____\nFROM registration\nGROUP BY ____;",
  refSql = "SELECT SUBSTRING_INDEX(profile, ',', -1) AS gender_val,\n       COUNT(*) AS member_cnt\nFROM registration\nGROUP BY gender_val;",
  ordered = false,
  expected = {
    cols = { "gender_val", "member_cnt" },
    rows = {
      { "male", 2 },
      { "female", 2 },
    },
  },
}
M.order[#M.order + 1] = "Q034"

-- ===== Q035 · 提取日志主页用户名 =====
M.Q["Q035"] = {
  id = "Q035",
  kp = "KP35",
  chapter = 6,
  title = "提取日志主页用户名",
  story = "冒险日志主页地址的最后一级就是用户名：`lumine`、`keqing`、`ayaka`、`venti`……把它们取出来。",
  task = "`journal_url` 末尾斜杠之后就是用户名。输出 `adv_id` 与用户名，**按 adv_id 升序**。",
  kpTitle = "取 URL 末段",
  kpText = "用 SUBSTRING_INDEX 配合斜杠，可以取出 URL 最后一段作为用户名。",
  kpSyntax = "SUBSTRING_INDEX(url, '/', -1)",
  kpTip = "末尾斜杠之后就是用户名。",
  tables = { "registration" },
  skeleton = "SELECT ____\nFROM registration\nORDER BY ____;",
  refSql = "SELECT adv_id,\n       SUBSTRING_INDEX(journal_url, '/', -1) AS user_name\nFROM registration\nORDER BY adv_id;",
  ordered = true,
  expected = {
    cols = { "adv_id", "user_name" },
    rows = {
      { 1, "lumine" },
      { 2, "keqing" },
      { 3, "ayaka" },
      { 5, "venti" },
    },
  },
}
M.order[#M.order + 1] = "Q035"

-- ===== Q036 · 取出报名串中的年龄 =====
M.Q["Q036"] = {
  id = "Q036",
  kp = "KP36",
  chapter = 6,
  title = "取出报名串中的年龄",
  story = "还是那坨报名串，这回要中间的「年龄」——先切前 3 段，再取最后一段，拿到的正好是第 3 段。",
  task = "还是那串 `profile`，这回取**第 3 段的年龄**，统计每个年龄的报名人数，**按年龄升序**输出年龄与人数。",
  kpTitle = "嵌套拆分取中间段",
  kpText = "先取前 n 段，再从结果里取最后一段，就能拿到第 n 段。",
  kpSyntax = "SUBSTRING_INDEX(SUBSTRING_INDEX(串, ',', 3), ',', -1)",
  kpTip = "两次拆：先截前 3 段，再取最后一段。",
  tables = { "registration" },
  skeleton = "SELECT ____\nFROM registration\nGROUP BY ____\nORDER BY ____;",
  refSql = "SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(profile, ',', 3), ',', -1) AS age_val,\n       COUNT(*) AS member_cnt\nFROM registration\nGROUP BY age_val\nORDER BY age_val;",
  ordered = true,
  expected = {
    cols = { "age_val", "member_cnt" },
    rows = {
      { 20, 1 },
      { 21, 1 },
      { 23, 1 },
      { 25, 1 },
    },
  },
}
M.order[#M.order + 1] = "Q036"

-- ===== Q037 · 各国度评级最低者 =====
M.Q["Q037"] = {
  id = "Q037",
  kp = "KP37",
  chapter = 6,
  title = "各国度评级最低者",
  story = "找出每个国度评级分最低的那位。派蒙：「别把名字念出来啦……」（窗口函数能连人带分一起带出来。）",
  task = "找出每个国度**评级分最低**的冒险者，输出代号、国度、评级分；**评级分为空的跳过**，按国度升序。",
  kpTitle = "窗口函数分组取第一",
  kpText = "ROW_NUMBER() OVER (PARTITION BY 分组列 ORDER BY 排序列) 给每行在组内编号。把它放进子查询，外层筛 rn = 1 就能取每组第一。",
  kpSyntax = "ROW_NUMBER() OVER (PARTITION BY 列 ORDER BY 列 ASC) AS rn",
  kpTip = "窗口函数不压缩行数，只给每行加一列编号。",
  tables = { "adventurer" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____\nORDER BY ____;",
  refSql = "SELECT code_name, region, rank_score\nFROM (\n    SELECT code_name, region, rank_score,\n           ROW_NUMBER() OVER (PARTITION BY region ORDER BY rank_score ASC) AS rn\n    FROM adventurer\n    WHERE rank_score IS NOT NULL\n) t\nWHERE rn = 1\nORDER BY region;",
  ordered = true,
  expected = {
    cols = { "code_name", "region", "rank_score" },
    rows = {
      { "D-7781", "枫丹", 4.0 },
      { "A-3214", "璃月", 3.8 },
      { "B-1102", "稻妻", 3.2 },
      { "A-2138", "蒙德", 3.5 },
      { "C-0907", "须弥", 3.9 },
    },
  },
}
M.order[#M.order + 1] = "Q037"

-- ===== Q038 · 累计摩拉收入 =====
M.Q["Q038"] = {
  id = "Q038",
  kp = "KP38",
  chapter = 6,
  title = "累计摩拉收入",
  story = "摩拉是岩王帝君亲手铸造的货币，钟离却总忘记带钱包——那就把每日收益记成账，算算累计攒了多少。",
  task = "按日期升序，算到当天为止的**累计摩拉收益**，输出 `entry_id`、日期、当日收益、累计收益（列名 `cum_gain`），按日期升序。",
  kpTitle = "累计求和",
  kpText = "SUM(列) OVER (ORDER BY 日期 ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) 算「到今天为止」的累计值。",
  kpSyntax = "SUM(列) OVER (ORDER BY 列\n  ROWS BETWEEN UNBOUNDED PRECEDING\n           AND CURRENT ROW)",
  kpTip = "ROWS BETWEEN ... AND CURRENT ROW = 从头加到当前行。",
  tables = { "daily_gain" },
  skeleton = "SELECT ____\nFROM daily_gain\nORDER BY ____;",
  refSql = "SELECT entry_id, gain_date, gain,\n       SUM(gain) OVER (\n           ORDER BY gain_date\n           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW\n       ) AS cum_gain\nFROM daily_gain\nORDER BY gain_date;",
  ordered = true,
  expected = {
    cols = { "entry_id", "gain_date", "gain", "cum_gain" },
    rows = {
      { 1, "2026-08-01", 120, 120 },
      { 2, "2026-08-02", 80, 200 },
      { 3, "2026-08-03", 200, 400 },
      { 4, "2026-08-04", -50, 350 },
      { 5, "2026-08-05", 150, 500 },
    },
  },
}
M.order[#M.order + 1] = "Q038"

-- ===== Q039 · 数值的四种处理 =====
M.Q["Q039"] = {
  id = "Q039",
  kp = "KP39",
  chapter = 6,
  title = "数值的四种处理",
  story = "须弥的实验读数有正有负，绝对值、向上取整、向下取整、四舍五入各来一遍。注意负数上 CEIL 和 FLOOR 的方向。",
  task = "对 `measure.val` 分别求**绝对值、向上取整、向下取整、四舍五入到 2 位小数**，输出 `id`、原值以及四个结果，按 id 升序。",
  kpTitle = "数值四件套",
  kpText = "ABS 绝对值、CEIL 向上取整、FLOOR 向下取整、ROUND 四舍五入到指定位数。",
  kpSyntax = "SELECT ABS(v), CEIL(v), FLOOR(v), ROUND(v, 2) FROM 表名;",
  kpTip = "负数取绝对值，小数取整有方向。",
  tables = { "measure" },
  skeleton = "SELECT ____\nFROM measure\nORDER BY ____;",
  refSql = "SELECT id,\n       val,\n       ABS(val) AS abs_val,\n       CEIL(val) AS ceil_val,\n       FLOOR(val) AS floor_val,\n       ROUND(val, 2) AS round_val\nFROM measure\nORDER BY id;",
  ordered = true,
  expected = {
    cols = { "id", "val", "abs_val", "ceil_val", "floor_val", "round_val" },
    rows = {
      { 1, -12.345, 12.345, -12, -13, -12.35 },
      { 2, 7.8, 7.8, 8, 7, 7.8 },
      { 3, 0.0, 0.0, 0, 0, 0.0 },
      { 4, -3.5, 3.5, -3, -4, -3.5 },
    },
  },
}
M.order[#M.order + 1] = "Q039"

-- ===== Q040 · 8 月各冒险者委托与成功数 =====
M.Q["Q040"] = {
  id = "Q040",
  kp = "KP40",
  chapter = 6,
  title = "8 月各冒险者委托与成功数",
  story = "统计蒙德冒险者 8 月的委托量，**没做委托的也要留在名单里记 0**。温迪：「……这下藏不住了。」",
  task = "列出**蒙德所有冒险者**在 2026 年 8 月的委托总数与结果正确的条数；**没有委托记录的记 0**。输出代号、国度、委托数、正确数，按代号升序。",
  kpTitle = "LEFT JOIN 与条件聚合",
  kpText = "LEFT JOIN 保留左表全部行，右表没匹配上时填 NULL。SUM(CASE WHEN ... THEN 1 ELSE 0 END) 是「条件计数」的常用写法。",
  kpSyntax = "SUM(CASE WHEN 条件 THEN 1 ELSE 0 END) AS cnt",
  kpTip = "LEFT JOIN 保证左表的人一个不丢，没记录的算 0。",
  tables = { "adventurer", "quest_log" },
  skeleton = "SELECT ____\nFROM adventurer\nWHERE ____\nGROUP BY ____\nORDER BY ____;",
  refSql = "SELECT a.code_name,\n       a.region,\n       COUNT(l.log_id) AS log_cnt,\n       SUM(CASE WHEN l.result = 'right' THEN 1 ELSE 0 END) AS right_cnt\nFROM adventurer a\nLEFT JOIN quest_log l\n  ON a.adv_id = l.adv_id\n AND l.log_date >= '2026-08-01'\n AND l.log_date < '2026-09-01'\nWHERE a.region = '蒙德'\nGROUP BY a.code_name, a.region\nORDER BY a.code_name;",
  ordered = true,
  expected = {
    cols = { "code_name", "region", "log_cnt", "right_cnt" },
    rows = {
      { "A-2138", "蒙德", 3, 2 },
      { "C-4416", "蒙德", 1, 1 },
    },
  },
}
M.order[#M.order + 1] = "Q040"

-- ===== Q041 · 各难度的正确率 =====
M.Q["Q041"] = {
  id = "Q041",
  kp = "KP41",
  chapter = 6,
  title = "各难度的正确率",
  story = "委托目录里 easy / normal / hard 三档，各自的正确率是多少？一次算出来，不用先分组再相除。",
  task = "按委托难度统计「结果正确」的比例（正确条数 ÷ 总条数，**保留 3 位小数**），按正确率升序输出难度与正确率。",
  kpTitle = "比率与精度",
  kpText = "两个整数相除时注意：MySQL 的 / 返回小数。ROUND(x, 3) 保留三位小数。",
  kpSyntax = "ROUND(SUM(条件) / COUNT(*), 3)",
  kpTip = "比率 = 分子除分母，别忘了保留位数。",
  tables = { "quest_catalog", "quest_log" },
  skeleton = "SELECT ____\nFROM quest_catalog\nGROUP BY ____\nORDER BY ____;",
  refSql = "SELECT c.difficulty,\n       ROUND(SUM(CASE WHEN l.result = 'right' THEN 1 ELSE 0 END) / COUNT(*), 3) AS right_rate\nFROM quest_log l\nJOIN quest_catalog c ON l.quest_id = c.quest_id\nGROUP BY c.difficulty\nORDER BY right_rate ASC;",
  ordered = true,
  expected = {
    cols = { "difficulty", "right_rate" },
    rows = {
      { "normal", 0.0 },
      { "easy", 0.857 },
      { "hard", 1.0 },
    },
  },
}
M.order[#M.order + 1] = "Q041"

-- ===== Q042 · 8 月活跃规模 =====
M.Q["Q042"] = {
  id = "Q042",
  kp = "KP42",
  chapter = 6,
  title = "8 月活跃规模",
  story = "8 月到底有多少人接过委托、总共开了多少单？「数人」和「数次数」是两回事，别用错函数。",
  task = "统计 2026 年 8 月**有过委托记录的冒险者人数**与**委托总条数**，列名分别为 `adv_cnt` 与 `log_cnt`。",
  kpTitle = "COUNT DISTINCT 去重计数",
  kpText = "COUNT(DISTINCT 列) 数「有多少个不同的值」。常用来算「有多少人下过单」。",
  kpSyntax = "SELECT COUNT(DISTINCT 列) AS cnt FROM 表名;",
  kpTip = "COUNT 数条数，COUNT DISTINCT 数人头。",
  tables = { "quest_log" },
  skeleton = "SELECT ____\nFROM quest_log\nWHERE ____;",
  refSql = "SELECT COUNT(DISTINCT adv_id) AS adv_cnt,\n       COUNT(*) AS log_cnt\nFROM quest_log\nWHERE log_date >= '2026-08-01'\n  AND log_date < '2026-09-01';",
  ordered = false,
  expected = {
    cols = { "adv_cnt", "log_cnt" },
    rows = {
      { 6, 11 },
    },
  },
}
M.order[#M.order + 1] = "Q042"

-- 总数
M.count = #M.order

-- 按题号取题
function M.get(qid)
  return M.Q[qid]
end

-- 按序号取题（1 基）
function M.at(index)
  local qid = M.order[index]
  if not qid then return nil end
  return M.Q[qid]
end

-- 题号 -> 序号
function M.indexOf(qid)
  for i, v in ipairs(M.order) do
    if v == qid then return i end
  end
  return nil
end

-- 章节 -> 题号列表
function M.byChapter(chapterId)
  local out = {}
  for _, qid in ipairs(M.order) do
    if M.Q[qid].chapter == chapterId then out[#out + 1] = qid end
  end
  return out
end

return M

end)()

