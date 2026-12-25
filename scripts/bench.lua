-- 在配置根目录执行：nvim --headless -i NONE -n -c 'luafile scripts/bench.lua'
-- 使用已安装的插件和工具。每组丢弃前两轮，报告中位数和 P90。
local api, clock = vim.api, vim.uv.hrtime

local function report(name, samples, unit)
	table.sort(samples)
	local scale = unit == "ms" and 1e6 or 1e3
	local function percentile(p)
		return samples[math.ceil(#samples * p)] / scale
	end
	io.stdout:write(("%s (n=%d): %.3f / %.3f %s\n"):format(name, #samples, percentile(0.5), percentile(0.9), unit))
end

-- 同机单调时钟，从创建子进程前到 VimEnter 后排在已有回调之后的采样点。
-- 不计退出耗时，不等待外部语言服务器就绪或 100ms 后的 parser 安装检查。
local marker = ([[autocmd VimEnter * ++once lua vim.schedule(function()
	local stop = vim.uv.hrtime()
	local loaded = package.loaded.lazy and package.loaded.lazy._loaded or {}
	local init = nvim_init_done and nvim_init_done - nvim_start_time
	local result = {stop=stop, init=init, ft=vim.bo.filetype, err=vim.v.errmsg}
	result.ui = loaded.treesitter and loaded.icons and loaded.clue and loaded.statusline
	result.lsp = loaded.lsp
	local function finish()
		result.file = vim.bo.filetype=='lua' and loaded.gitsigns and loaded.lsp and loaded.mason
			and vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()] ~= nil
		io.stdout:write(vim.json.encode(result))
		vim.cmd('qa!')
	end
	if result.ft~='ministarter' then return finish() end
	local start = vim.uv.hrtime()
	vim.cmd.edit('init.lua')
	vim.schedule(function()
		result.edit = vim.uv.hrtime() - start
		finish()
	end)
end)]]):gsub("\n", " ")

local function startup()
	local edit = {}
	local cases = {
		{ name = "空启动（无配置）", bare = true },
		{ name = "启动页" },
		{ name = "打开 init.lua（无配置）", bare = true, file = "init.lua" },
		{ name = "打开 init.lua", file = "init.lua" },
	}
	for _, case in ipairs(cases) do
		case.cmd = { vim.v.progpath, "--headless", "-i", "NONE", "-n", "-c", marker }
		if case.bare then
			vim.list_extend(case.cmd, { "-u", "NONE" })
		end
		case.cmd[#case.cmd + 1] = case.file
		case.wall, case.init = {}, {}
	end
	for i = -1, 11 do
		for _, case in ipairs(cases) do
			local start = clock()
			local proc = vim.system(case.cmd, { text = true }):wait(5000)
			assert(proc.code == 0, proc.stderr)
			local res = vim.json.decode(proc.stdout)
			assert(res.err == "", res.err)
			if not case.bare then
				assert(res.ui and res.init and res.file, case.name)
				if case.file then
					assert(res.ft == "lua" and res.lsp, case.name)
				else
					assert(res.ft == "ministarter" and not res.lsp and res.edit, case.name)
					if i > 0 then
						edit[i] = res.edit
					end
				end
			end
			if i > 0 then
				case.wall[i] = res.stop - start
				case.init[i] = res.init
			end
		end
	end
	for _, case in ipairs(cases) do
		report(case.name, case.wall, "ms")
		if #case.init > 0 then
			report("  其中同步配置", case.init, "ms")
		end
	end
	report("从启动页首次 :edit init.lua（不含启动）", edit, "ms")
end

local function completion()
	local function type_keys(keys)
		api.nvim_feedkeys(vim.keycode(keys), "xt", false)
	end
	vim.o.showmode = false
	api.nvim_set_current_buf(api.nvim_create_buf(true, false))
	type_keys("i<CR><Esc>")
	assert(api.nvim_buf_line_count(0) == 2, "无菜单时未换行")
	api.nvim_buf_set_lines(0, 0, -1, false, { "()" })
	type_keys("a<CR><Esc>")
	assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), { "(", "", ")" }), "括号内换行异常")

	-- 用真实函数名驱动内置菜单；计时从回车映射入口到 CompleteDone，不含生成候选。
	local words = vim.fn.getcompletion("", "function")
	local items, state, start, returned, done, accepted
	vim.keymap.set("i", "<F5>", function()
		vim.fn.complete(1, items)
	end, { buf = 0 })
	local action = _G.cr_action
	_G.cr_action = function()
		state = vim.fn.complete_info({ "selected", "pum_visible" })
		start = clock()
		local keys = action()
		returned = clock()
		return keys
	end
	api.nvim_create_autocmd("CompleteDone", {
		callback = function()
			done = clock()
			accepted = vim.v.event.reason == "accept" and vim.v.completed_item.word
		end,
	})
	for _, group in ipairs({ vim.list_slice(words, 1, 32), words }) do
		items = group
		for _, selected in ipairs({ -1, 1 }) do
			local keys = selected == -1 and "i<F5><CR><Esc>" or "i<F5><C-n><C-n><CR><Esc>"
			local expected = items[selected == -1 and 1 or 2]
			local mapping, total, rest = {}, {}, {}
			for i = -1, 31 do
				api.nvim_buf_set_lines(0, 0, -1, false, { "" })
				state, done, accepted = nil, nil, nil
				type_keys(keys)
				assert(state and state.pum_visible == 1 and state.selected == selected, "菜单或选中状态不符")
				assert(accepted == expected and api.nvim_get_current_line() == expected, "确认候选错误")
				if i > 0 then
					mapping[i], total[i], rest[i] = returned - start, done - start, done - returned
				end
			end
			report(("回车确认 %d 项（%s）"):format(#items, selected == -1 and "未选" or "选中第二项"), total, "us")
			report("  映射", mapping, "us")
			report("  映射返回后", rest, "us")
		end
	end
end

api.nvim_create_autocmd("VimEnter", {
	once = true,
	callback = vim.schedule_wrap(function()
		local ok, err = xpcall(function()
			io.stdout:write(("Neovim %s, %s, P50 / P90\n"):format(vim.version(), jit and jit.version or _VERSION))
			startup()
			completion()
		end, debug.traceback)
		if not ok then
			io.stderr:write(err, "\n")
			vim.cmd("cquit")
		end
		vim.cmd("qa!")
	end),
})
