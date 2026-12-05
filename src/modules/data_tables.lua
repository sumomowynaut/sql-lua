MODS["data_tables"] = (function()
local _M = {}
local M = {}

-- 全局唯一的 NULL 哨兵：Lua table 里不能用 nil 表示「有值但是 NULL」
local NULL_TAG = setmetatable({}, { __tostring = function() return "NULL" end })
M.NULL = NULL_TAG

-- 类型推断结果，供显示层决定是否补零（rank_score 3.5 -> 3.50）
M.T = {}

-- ===== adv_dept · 冒险者归属（3 列 × 8 行）=====
M.T["adv_dept"] = {
  name = "adv_dept",
  cn = "冒险者归属",
  cols = { "adv_id", "dept_id", "join_date" },
  colCn = { "冒险者编号", "分部编号", "加入日期" },
  types = { "int", "int", "text" },
  rows = {
    { 1, 1, "2025-03-01" },
    { 2, 2, "2025-01-15" },
    { 3, 3, "2024-11-20" },
    { 4, 4, "2025-06-01" },
    { 5, 1, "2026-02-10" },
    { 6, 5, "2024-08-08" },
    { 7, 2, "2026-01-01" },
    { 9, 5, "2026-03-03" },
  },
}

-- ===== adventurer · 冒险者名录（9 列 × 8 行）=====
M.T["adventurer"] = {
  name = "adventurer",
  cn = "冒险者名录",
  cols = { "adv_id", "code_name", "gender", "age", "region", "rank_score", "active_days", "quest_cnt", "reply_cnt" },
  colCn = { "编号", "代号", "性别", "年龄", "所属国度", "评级分", "近30日活跃天数", "完成委托数", "协办数" },
  types = { "int", "text", "text", "int", "text", "num", "int", "int", "int" },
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
}

-- ===== commission · 委托订单（6 列 × 13 行）=====
M.T["commission"] = {
  name = "commission",
  cn = "委托订单",
  cols = { "order_id", "adv_id", "quest_id", "order_date", "amount", "status" },
  colCn = { "订单号", "冒险者编号", "委托编号", "下单日期", "金额(摩拉)", "状态(done 完成 / cancel 取消)" },
  types = { "int", "int", "int", "text", "num", "text" },
  rows = {
    { 1001, 1, 101, "2026-08-01", 120.0, "done" },
    { 1002, 1, 102, "2026-08-03", 80.0, "done" },
    { 1003, 2, 101, "2026-08-01", 200.0, "done" },
    { 1004, 2, 103, "2026-08-05", 150.0, "done" },
    { 1005, 3, 102, "2026-08-02", 60.0, "cancel" },
    { 1006, 5, 101, "2026-08-03", 320.0, "done" },
    { 1007, 6, 104, "2026-08-04", 90.0, "done" },
    { 1008, 2, 104, "2026-08-06", 45.0, "done" },
    { 1009, 4, 101, "2026-08-07", 260.0, "done" },
    { 1010, 1, 103, "2026-09-01", 180.0, "done" },
    { 1012, 8, 101, "2026-09-03", 210.0, "done" },
    { 1013, 5, 102, "2026-09-05", 130.0, "done" },
    { 1014, 6, 103, "2026-09-08", 95.0, "done" },
  },
}

-- ===== contacts · 联络簿（3 列 × 5 行）=====
M.T["contacts"] = {
  name = "contacts",
  cn = "联络簿",
  cols = { "id", "name", "phone" },
  colCn = { "序号", "姓名", "联络号码" },
  types = { "int", "text", "text" },
  rows = {
    { 1, "琴", "138-012-3456" },
    { 2, "刻晴", "012-345-6789" },
    { 3, "宵宫", 1391234567 },
    { 4, "钟离", "139-888-0000" },
    { 5, "纳西妲", "abc-defg" },
  },
}

-- ===== daily_gain · 每日摩拉收益（3 列 × 5 行）=====
M.T["daily_gain"] = {
  name = "daily_gain",
  cn = "每日摩拉收益",
  cols = { "entry_id", "gain_date", "gain" },
  colCn = { "序号", "日期", "当日摩拉收益(可为负)" },
  types = { "int", "text", "int" },
  rows = {
    { 1, "2026-08-01", 120 },
    { 2, "2026-08-02", 80 },
    { 3, "2026-08-03", 200 },
    { 4, "2026-08-04", -50 },
    { 5, "2026-08-05", 150 },
  },
}

-- ===== dept · 协会分部（3 列 × 6 行）=====
M.T["dept"] = {
  name = "dept",
  cn = "协会分部",
  cols = { "dept_id", "dept_name", "region" },
  colCn = { "分部编号", "分部名称", "所在国度" },
  types = { "int", "text", "text" },
  rows = {
    { 1, "西风分部", "蒙德" },
    { 2, "璃月总务司", "璃月" },
    { 3, "稻妻奉行所", "稻妻" },
    { 4, "须弥教令院", "须弥" },
    { 5, "枫丹巡律庭", "枫丹" },
    { 6, "至冬联络站", "至冬" },
  },
}

-- ===== goods · 货品目录（5 列 × 8 行）=====
M.T["goods"] = {
  name = "goods",
  cn = "货品目录",
  cols = { "goods_id", "goods_name", "category", "price", "stock" },
  colCn = { "货品编号", "名称", "类别", "单价", "库存" },
  types = { "int", "text", "text", "num", "int" },
  rows = {
    { 1, "甜甜花酿鸡", "食粮", 35.0, 120 },
    { 2, "冒险家薯饼", "食粮", 18.0, 80 },
    { 3, "水晶蝶标本", "素材", 260.0, 15 },
    { 4, "星螺挂饰", "工艺", 88.0, 45 },
    { 5, "便携营帐", "装备", 420.0, 6 },
    { 6, "元素试纸", "素材", 12.0, 200 },
    { 7, "琉璃百合束", "工艺", 150.0, 0 },
    { 8, "晨露酒", "食粮", 28.0, 60 },
  },
}

-- ===== live_watch · 观播记录（5 列 × 9 行）=====
M.T["live_watch"] = {
  name = "live_watch",
  cn = "观播记录",
  cols = { "watch_id", "adv_id", "room", "in_time", "out_time" },
  colCn = { "记录号", "冒险者编号", "讲坛名", "进入时间", "离开时间" },
  types = { "int", "int", "text", "text", "text" },
  rows = {
    { 1, 1, "风与牧歌", "2026-08-01 19:00:00", "2026-08-01 20:30:00" },
    { 2, 2, "风与牧歌", "2026-08-01 19:30:00", "2026-08-01 21:00:00" },
    { 3, 3, "风与牧歌", "2026-08-01 20:00:00", "2026-08-01 20:15:00" },
    { 4, 5, "岩港夜话", "2026-08-01 20:00:00", "2026-08-01 21:30:00" },
    { 5, 6, "岩港夜话", "2026-08-01 20:30:00", "2026-08-01 22:00:00" },
    { 6, 1, "风与牧歌", "2026-08-02 19:10:00", "2026-08-02 20:00:00" },
    { 7, 4, "雷鸣讲坛", "2026-08-02 19:00:00", "2026-08-02 20:00:00" },
    { 8, 8, "雷鸣讲坛", "2026-08-02 19:40:00", "2026-08-02 20:20:00" },
    { 9, 2, "岩港夜话", "2026-08-03 20:00:00", "2026-08-03 21:00:00" },
  },
}

-- ===== measure · 观测数值表（2 列 × 4 行）=====
M.T["measure"] = {
  name = "measure",
  cn = "观测数值表",
  cols = { "id", "val" },
  colCn = { "序号", "观测值" },
  types = { "int", "num" },
  rows = {
    { 1, -12.345 },
    { 2, 7.8 },
    { 3, 0.0 },
    { 4, -3.5 },
  },
}

-- ===== order_item · 委托明细（5 列 × 13 行）=====
M.T["order_item"] = {
  name = "order_item",
  cn = "委托明细",
  cols = { "item_id", "order_id", "goods_id", "qty", "unit_price" },
  colCn = { "明细号", "订单号", "货品编号", "数量", "成交单价" },
  types = { "int", "int", "int", "int", "num" },
  rows = {
    { 1, 1001, 1, 2, 35.0 },
    { 2, 1001, 2, 1, 18.0 },
    { 3, 1002, 3, 1, 260.0 },
    { 4, 1003, 4, 2, 88.0 },
    { 5, 1004, 5, 1, 420.0 },
    { 6, 1006, 1, 4, 35.0 },
    { 7, 1006, 6, 3, 12.0 },
    { 8, 1007, 2, 5, 18.0 },
    { 9, 1009, 3, 1, 260.0 },
    { 10, 1010, 4, 1, 88.0 },
    { 11, 1012, 1, 3, 35.0 },
    { 12, 1013, 7, 2, 150.0 },
    { 13, 1014, 5, 1, 420.0 },
  },
}

-- ===== quest_catalog · 委托目录（2 列 × 5 行）=====
M.T["quest_catalog"] = {
  name = "quest_catalog",
  cn = "委托目录",
  cols = { "quest_id", "difficulty" },
  colCn = { "委托编号", "难度(easy / normal / hard)" },
  types = { "int", "text" },
  rows = {
    { 101, "easy" },
    { 102, "normal" },
    { 103, "hard" },
    { 104, "easy" },
    { 105, "hard" },
  },
}

-- ===== quest_log · 委托记录（5 列 × 12 行）=====
M.T["quest_log"] = {
  name = "quest_log",
  cn = "委托记录",
  cols = { "log_id", "adv_id", "quest_id", "result", "log_date" },
  colCn = { "记录号", "冒险者编号", "委托编号", "结果(right 正确 / wrong 失败)", "记录日期" },
  types = { "int", "int", "int", "text", "text" },
  rows = {
    { 1, 1, 101, "right", "2026-08-01" },
    { 2, 1, 102, "wrong", "2026-08-01" },
    { 3, 2, 101, "right", "2026-08-01" },
    { 4, 2, 103, "right", "2026-08-02" },
    { 5, 3, 102, "wrong", "2026-08-02" },
    { 6, 1, 103, "right", "2026-08-02" },
    { 7, 5, 101, "right", "2026-08-03" },
    { 8, 6, 104, "right", "2026-08-03" },
    { 9, 2, 104, "wrong", "2026-08-03" },
    { 10, 4, 101, "right", "2026-08-05" },
    { 11, 3, 101, "right", "2026-08-08" },
    { 12, 1, 105, "right", "2026-09-01" },
  },
}

-- ===== registration · 报名登记表（3 列 × 4 行）=====
M.T["registration"] = {
  name = "registration",
  cn = "报名登记表",
  cols = { "adv_id", "profile", "journal_url" },
  colCn = { "编号", "报名串「身高,体重,年龄,性别」", "冒险日志主页地址" },
  types = { "int", "text", "text" },
  rows = {
    { 1, "170,62,21,male", "https://journal.teyvat.org/u/lumine" },
    { 2, "165,50,23,female", "https://journal.teyvat.org/u/keqing" },
    { 3, "180,75,25,male", "https://journal.teyvat.org/u/ayaka" },
    { 5, "168,52,20,female", "https://journal.teyvat.org/u/venti" },
  },
}

-- ===== sign_in · 签到流水（4 列 × 18 行）=====
M.T["sign_in"] = {
  name = "sign_in",
  cn = "签到流水",
  cols = { "sign_id", "adv_id", "sign_date", "coin" },
  colCn = { "记录号", "冒险者编号", "签到日期", "当日金币" },
  types = { "int", "int", "text", "int" },
  rows = {
    { 1, 1, "2026-08-01", 10 },
    { 2, 1, "2026-08-02", 10 },
    { 3, 1, "2026-08-03", 10 },
    { 4, 1, "2026-08-05", 10 },
    { 5, 2, "2026-08-01", 20 },
    { 6, 2, "2026-08-02", 20 },
    { 7, 2, "2026-08-04", 20 },
    { 8, 3, "2026-08-01", 5 },
    { 9, 3, "2026-08-02", 5 },
    { 10, 3, "2026-08-03", 5 },
    { 11, 3, "2026-08-04", 5 },
    { 12, 5, "2026-08-03", 10 },
    { 13, 5, "2026-08-04", 10 },
    { 14, 6, "2026-08-01", 30 },
    { 15, 6, "2026-08-06", 30 },
    { 16, 8, "2026-08-02", 15 },
    { 17, 8, "2026-08-03", 15 },
    { 18, 8, "2026-08-04", 15 },
  },
}

-- 表名（小写）-> 表对象，供引擎按 FROM 查找
M.byName = {}
for k, v in pairs(M.T) do M.byName[k:lower()] = v end

-- 全部表名，排序后用于 E003 报错提示
function M.tableNames()
  local n = {}
  for k in pairs(M.byName) do n[#n + 1] = k end
  table.sort(n)
  return n
end

-- 按表名取表；不存在返回 nil
function M.get(name)
  if type(name) ~= "string" then return nil end
  return M.byName[name:lower()]
end

-- 取列索引（大小写不敏感）；不存在返回 nil
function M.colIndex(tbl, colName)
  if not tbl or not tbl.cols or type(colName) ~= "string" then return nil end
  local n = colName:lower()
  for i, c in ipairs(tbl.cols) do
    if c:lower() == n then return i end
  end
  return nil
end

return M

end)()

