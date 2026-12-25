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
