-- =============================================================================
-- 用户自定义命令 (lua/usercmds.lua)
-- =============================================================================
-- 定义 Neovim 命令行可用的自定义命令，封装 vim.pack API 的日常操作。
--
-- 0.13 起更新和删除交给原生命令处理，保留原有大写命令的用法。
-- =============================================================================

local native_pack = vim.fn.has("nvim-0.13") == 1

-- ---------------------------------------------------------------------------
-- :PackAdd — 添加插件
-- ---------------------------------------------------------------------------
-- 用法：:PackAdd user/repo1 user/repo2 ...
-- 示例：:PackAdd stevearc/conform.nvim lewis6991/gitsigns.nvim
--
-- 原理：
--   将 user/repo 简写补全为 GitHub URL，完整 URI 和已存在的本地路径保持不变，
--   再传递给 vim.pack.add()。
--
-- nargs = "+" 表示至少需要 1 个参数。
vim.api.nvim_create_user_command("PackAdd", function(opts)
	local sources = vim.tbl_map(function(source)
		if not vim.uv.fs_stat(source) and source:match("^[%w][%w_.-]*/[%w_.-]+$") then
			return "https://github.com/" .. source
		end
		return source
	end, opts.fargs)
	vim.pack.add(sources)
end, { nargs = "+", desc = "添加插件 (:PackAdd user/repo1 user/repo2)" })

-- ---------------------------------------------------------------------------
-- :PackDel — 删除插件
-- ---------------------------------------------------------------------------
-- 用法：:PackDel plugin1 plugin2 ...
-- 示例：:PackDel conform.nvim gitsigns.nvim
--
-- 参数是插件目录名，不是完整 URL。不要强制删除已启用的插件。
vim.api.nvim_create_user_command("PackDel", function(opts)
	if native_pack then
		vim.cmd.packdel({ args = opts.fargs })
	else
		vim.pack.del(opts.fargs)
	end
end, { nargs = "+", desc = "删除插件 (:PackDel plugin1 plugin2)" })

-- ---------------------------------------------------------------------------
-- :PackUpdate — 更新插件
-- ---------------------------------------------------------------------------
-- 用法：
--   :PackUpdate        → 更新所有插件
--   :PackUpdate name1 name2 ... → 更新指定插件
--
-- 保持直接更新；0.13 上需要先审阅变更时使用小写 :packupdate。
vim.api.nvim_create_user_command("PackUpdate", function(opts)
	if native_pack then
		vim.cmd.packupdate({ args = opts.fargs, bang = true })
	else
		vim.pack.update(#opts.fargs > 0 and opts.fargs or nil, { force = true })
	end
end, { nargs = "*", desc = "直接更新全部或指定插件（跳过确认）" })

-- ---------------------------------------------------------------------------
-- :PackClean — 清理已从配置移除的插件
-- ---------------------------------------------------------------------------
-- 用法：:PackClean
--
-- 修改配置后先 :restart。只需启用状态，不查询 Git；没有可清理项时不报 E5809。
vim.api.nvim_create_user_command("PackClean", function()
	local to_clean = vim.iter(vim.pack.get(nil, { info = false }))
		:filter(function(x)
			return not x.active
		end)
		:map(function(x)
			return x.spec.name
		end)
		:totable()

	if #to_clean == 0 then
		vim.notify("没有需要清理的插件", vim.log.levels.INFO)
		return
	end

	vim.pack.del(to_clean)
end, { desc = "删除已从配置移除的本地插件" })
