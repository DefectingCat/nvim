-- =============================================================================
-- Neovim 配置文件入口 (init.lua)
-- =============================================================================
-- 本文件是 Neovim 启动时第一个加载的配置文件。
-- 设计目标：最小化启动开销，所有重模块均通过自定义懒加载框架延迟加载。
--
-- 文件加载顺序：
--   1. init.lua      → 检查版本、禁用内置插件、加载核心模块，最后设置配色
--   2. options.lua   → UI2 与全局选项
--   3. keymaps.lua   → 键位映射 (leader = space)
--   4. autocmds.lua  → 自动命令 (恢复光标位置、折叠、yank 高亮等)
--   5. usercmds.lua  → :PackAdd 安装插件
--   6. pack.lua      → 插件声明与懒加载配置
-- =============================================================================

if vim.fn.has("nvim-0.13") == 0 then
	vim.notify("此配置需要 Neovim 0.13 或更高版本，已跳过加载。", vim.log.levels.ERROR)
	return
end

-- 记录启动时间点，用于在 starter 页脚展示同步配置段耗时。
-- 该口径有意只覆盖 init.lua，不包含后续 plugin/ 扫描与 VimEnter；
-- 用于观察配置本身的开销，不代表 Neovim 完整首屏时间。
_G.nvim_start_time = vim.uv.hrtime()

-- 启用实验性的 Lua 字节码缓存，减少重复 require 的解析开销。
-- 若 Neovim 升级后出现模块加载异常，注释这一行即可回退。
vim.loader.enable()

-- =============================================================================
-- 禁用不需要的内置插件
-- =============================================================================
-- 仅禁用默认加载的插件。保留内置 dir 处理目录，mini.files 由按键打开。
vim.g.loaded_netrw = 1
vim.g.loaded_gzip = 1
vim.g.loaded_tar = 1
vim.g.loaded_tarPlugin = 1
vim.g.loaded_nvim_zip_plugin = 1
vim.g.loaded_matchit = 1
vim.g.loaded_matchparen = 1
vim.g.loaded_spellfile_plugin = 1
vim.g.loaded_tutor_mode_plugin = 1
vim.g.loaded_remote_plugins = 1

-- =============================================================================
-- 加载核心配置模块
-- =============================================================================
-- 这些模块按顺序加载，后续模块可以依赖前面模块的设置。
-- 例如 pack.lua 中使用的键位映射依赖于 keymaps.lua 中设置的 leader 键。
require("options") -- 全局 vim 选项设置
require("keymaps") -- 键位映射定义
require("autocmds") -- 自动命令（autocmd）
require("usercmds") -- 用户自定义命令
require("pack") -- 插件管理与懒加载配置

-- =============================================================================
-- Colorscheme 设置
-- =============================================================================
-- 使用 clay 默认配色（透明背景），插件由 pack.lua 提前加入 runtimepath。
vim.cmd.colorscheme("clay")

-- 记录 init.lua 同步配置完成时间（含 colorscheme）。
-- starter 固定使用该时间点，刻意排除后续 plugin/ 扫描与 VimEnter。
_G.nvim_init_done = vim.uv.hrtime()
