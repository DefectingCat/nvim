-- 启动缓存只存可再生的数据。缓存缺失、损坏或不可写时，仍按原路径初始化。
local M = {}

function M.read(path, decode)
	local file = io.open(path, "rb")
	if not file then
		return
	end
	local data = file:read("*a")
	file:close()
	local ok, value = pcall(decode, data)
	if ok and type(value) == "table" then
		return value
	end
end

-- 多个实例可能同时首次启动，只发布完整文件。
function M.write(path, data)
	local fd, tmp = vim.uv.fs_mkstemp(path .. ".XXXXXX")
	if not fd then
		return
	end
	local written = vim.uv.fs_write(fd, data)
	if not vim.uv.fs_close(fd) or written ~= #data or not vim.uv.fs_rename(tmp, path) then
		vim.uv.fs_unlink(tmp)
	end
end

-- 只合并读取，不预执行任何模块。返回值负责结束这一批加载。
local function begin_batch(kind)
	local path = vim.fn.stdpath("cache") .. "/startup-" .. kind .. ".mpack"
	local modules = M.read(path, vim.mpack.decode) or {}
	local changed = false
	local function search(name)
		-- 仍由原生加载器按当前 runtimepath 决定模块路径，避免旧缓存遮蔽新插件。
		local info = vim.loader.find(name)[1]
		if not info or not info.stat then
			return
		end
		local stat, entry = info.stat, modules[name]
		if
			type(entry) == "table"
			and entry.path == info.modpath
			and entry.size == stat.size
			and entry.sec == stat.mtime.sec
			and entry.nsec == stat.mtime.nsec
			and type(entry.chunk) == "string"
		then
			local chunk = load(entry.chunk, "@" .. info.modpath, "b")
			if chunk then
				return chunk
			end
		end

		-- 未命中或字节码版本不兼容时，复用 vim.loader 的单文件加载和错误处理。
		local chunk = assert(loadfile(info.modpath))
		modules[name] = {
			path = info.modpath,
			size = stat.size,
			sec = stat.mtime.sec,
			nsec = stat.mtime.nsec,
			chunk = string.dump(chunk),
		}
		changed = true
		return chunk
	end

	-- 保留 package.preload 的优先级。卸载后让后续插件使用原生加载器。
	table.insert(package.loaders, 2, search)
	return function()
		for i, loader in ipairs(package.loaders) do
			if loader == search then
				table.remove(package.loaders, i)
				break
			end
		end
		if changed then
			M.write(path, vim.mpack.encode(modules))
		end
	end
end

function M.enable()
	if vim.v.vim_did_init == 1 then
		return
	end

	local empty = vim.fn.argc() == 0
	local finish = begin_batch(empty and "empty" or "file")
	vim.api.nvim_create_autocmd("VimEnter", {
		once = true,
		callback = vim.schedule_wrap(function()
			-- 等启动时已排队的 FileType / BufReadPost 回调完成。
			finish()
			if empty and vim.bo.filetype == "ministarter" then
				-- 停留在启动页时不保留字节码，实际读文件才加载 LSP 和 Git 所在的批次。
				vim.api.nvim_create_autocmd("BufReadPre", {
					once = true,
					callback = function()
						local finish_file = begin_batch("file")
						vim.schedule(finish_file)
					end,
				})
			end
		end),
	})
end

return M
