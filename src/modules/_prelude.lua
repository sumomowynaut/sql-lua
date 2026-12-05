--[[
  main.bundle.lua —— 提瓦特 SQL 委托簿 · 单文件打包版

  由 tools/gen_bundle.py 自动生成，请勿手改。
  把 data_tables / sql_lexer / sql_parser / sql_exec / sql_engine /
  questions / session 全部内联进一个脚本，避免千星 require 导入根路径问题。
]]

-- ============================================================
-- 模块表 + 假 require
-- ============================================================
local MODS = {}
local LOADING = {}

local function myRequire(name)
  -- 兼容带前缀的写法
  local short = name:match("([%w_]+)$") or name
  if MODS[short] then return MODS[short] end
  if LOADING[short] then
    printerr("[bundle] 循环依赖：" .. short)
    return nil
  end
  return nil
end

-- 把全局 require 换成我们的（仅在未提供时）
if not require then require = myRequire end

