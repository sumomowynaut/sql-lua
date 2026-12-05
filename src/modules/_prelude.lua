--[[
  模块引导层 —— MODS 表 + 假 require

  引擎各模块写成 MODS["name"] = (function() ... end)() 的形式，
  由这里提供的 myRequire 互相引用，从而在「没有 require 的沙箱环境」
  （例如游戏内嵌 Lua）里也能加载。

  在普通 Lua 里使用时，可以照 examples/basic.lua 的写法：
  先定义 MODS 与 myRequire，再依次 loadfile 各模块。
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

