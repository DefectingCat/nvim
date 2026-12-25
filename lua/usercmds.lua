-- =============================================================================
-- 用户自定义命令 (lua/usercmds.lua)
-- =============================================================================
-- :PackAdd 安装插件；原生 :packadd 只加载本地已有的插件。
-- =============================================================================

-- 支持 GitHub 的 user/repo 简写，完整 URI 和已有本地路径保持原样。
vim.api.nvim_create_user_command("PackAdd", function(opts)
	local sources = vim.tbl_map(function(source)
		if not vim.uv.fs_stat(source) and source:match("^[%w][%w_.-]*/[%w_.-]+$") then
			return "https://github.com/" .. source
		end
		return source
	end, opts.fargs)
	vim.pack.add(sources)
end, { nargs = "+", desc = "添加插件 (:PackAdd user/repo1 user/repo2)" })

-- 0.13 起直接使用 :packupdate、:packdel 和 :packdel ++all。
if vim.fn.has("nvim-0.13") == 1 then
	return
end

vim.api.nvim_create_user_command("PackUpdate", function(opts)
	vim.pack.update(#opts.fargs > 0 and opts.fargs or nil, { force = true })
end, { nargs = "*", desc = "直接更新全部或指定插件（跳过确认）" })

vim.api.nvim_create_user_command("PackDel", function(opts)
	vim.pack.del(opts.fargs)
end, { nargs = "+", desc = "删除指定的未启用插件" })

vim.api.nvim_create_user_command("PackClean", function()
	local to_clean = {}
	for _, plugin in ipairs(vim.pack.get(nil, { info = false })) do
		if not plugin.active then
			to_clean[#to_clean + 1] = plugin.spec.name
		end
	end

	if #to_clean == 0 then
		vim.notify("没有需要清理的插件", vim.log.levels.INFO)
		return
	end

	vim.pack.del(to_clean)
end, { desc = "删除已从配置移除的本地插件" })
