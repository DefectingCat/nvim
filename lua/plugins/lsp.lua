-- =============================================================================
-- LSP、格式化与诊断配置 (lua/plugins/lsp.lua)
-- =============================================================================
-- 本文件配置 Neovim 的 LSP 客户端、代码格式化（conform.nvim）和诊断导航。
--
-- 加载方式：
--   本文件启动时注册文件类型、格式化与键位；Mason/LSP 由 pack.lua 在普通文件的
--   FileType 首次触发时调用 setup()，空启动不会加载相关插件。
--
-- 依赖加载顺序：
--   1. conform.nvim（BufWritePre 时按需 packadd 加载）
--   2. nvim-lspconfig（直接 packadd）
--   3. mason.nvim（直接 setup）
-- =============================================================================
local lazy = require("lazy")
local M = {}

-- 首个文件就可能是 Go 模板，不能等 FileType 触发后再注册。
vim.filetype.add({ extension = { gotmpl = "gotmpl" } })

-- ---------------------------------------------------------------------------
-- conform.nvim — 代码格式化（BufWritePre 懒加载）
-- ---------------------------------------------------------------------------
-- conform.nvim 是一个轻量级格式化器包装器，支持保存时自动格式化。
-- 由于格式化器通常不是立即需要的，通过 lazy.on_event 在 BufWritePre 时
-- 才进行 packadd 和 setup。
local function setup_conform()
	-- 插件仅在 vim.pack 中登记，首次格式化时再加入 runtimepath 并加载入口。
	vim.cmd.packadd("conform.nvim")

	-- 动态判断使用 Biome 还是 Prettierd。
	-- 从目标 Buffer 向上搜索 biome.json / biome.jsonc，如果找到则使用 Biome，
	-- 否则回退到 Prettierd。
	local function biome_or_prettier(bufnr)
		if vim.fs.root(bufnr, { "biome.json", "biome.jsonc" }) then
			return { "biome-check", "biome", stop_after_first = true }
		end
		return { "prettierd" }
	end

	require("conform").setup({
		-- 按文件类型配置格式化器
		formatters_by_ft = {
			lua = { "stylua" }, -- Lua 格式化
			go = { "gofumpt", "goimports" }, -- Go：先 gofumpt 格式化，再 goimports 整理导入
			javascript = biome_or_prettier, -- JS：Biome 或 Prettierd
			typescript = biome_or_prettier, -- TS：Biome 或 Prettierd
			javascriptreact = biome_or_prettier, -- JSX：Biome 或 Prettierd
			typescriptreact = biome_or_prettier, -- TSX：Biome 或 Prettierd
			json = biome_or_prettier, -- JSON：Biome 或 Prettierd
			jsonc = biome_or_prettier, -- JSONC：Biome 或 Prettierd
			css = { "prettierd" }, -- CSS：Prettierd
			html = { "prettierd" }, -- HTML：Prettierd
			markdown = { "prettierd" }, -- Markdown：Prettierd
			toml = { "taplo" }, -- TOML：taplo
		},

		-- 保存时自动格式化回调
		-- 可通过 vim.b[bufnr].autoformat = false 关闭当前 buffer 的自动格式化
		-- 或通过 vim.g.autoformat = false 全局关闭
		format_on_save = function(bufnr)
			if vim.b[bufnr].autoformat == false or vim.g.autoformat == false then
				return nil -- 返回 nil 表示不格式化
			end
			return { timeout_ms = 500, lsp_format = "fallback" }
		end,
	})
end

-- BufWritePre 时触发 conform 加载。
-- 注意：conform 的 setup 内部会注册自己的 BufWritePre autocmd，
-- 但新创建的 autocmd 不会在同一次事件中触发。
-- 因此这里手动调用 format 补偿第一次保存（确保首次保存也能格式化）。
lazy.on_event("conform", "BufWritePre", "*", function()
	setup_conform()
	local bufnr = vim.api.nvim_get_current_buf()
	if vim.b[bufnr].autoformat ~= false and vim.g.autoformat ~= false then
		require("conform").format({ bufnr = bufnr, timeout_ms = 500, lsp_format = "fallback" })
	end
end)

-- ---------------------------------------------------------------------------
-- Mason + LSP 配置
-- ---------------------------------------------------------------------------
-- Mason 是 LSP 服务器、DAP 适配器和格式化工具的安装管理器。
-- nvim-lspconfig 提供常见 LSP 服务器的预设配置。
-- 默认源首次 get_package 会解析整个注册表并构造所有包。跨进程只复用
-- 包名 → lspconfig 名称（false 表示没有服务），不缓存安装状态和 runtimepath。
local function registry_key()
	local settings = require("mason.settings").current
	if not vim.deep_equal(settings.registries, { "github:mason-org/mason-registry" }) then
		return
	end

	local dir = vim.fs.joinpath(settings.install_root_dir, "registries/github/mason-org/mason-registry")
	local stat = vim.uv.fs_stat(dir .. "/registry.json")
	if not stat or not vim.uv.fs_stat(dir .. "/info.json") then
		return
	end
	local rev = vim.pack.get({ "mason.nvim" }, { info = false })[1].rev
	if rev then
		return table.concat({ rev, dir, stat.size, stat.mtime.sec, stat.mtime.nsec, stat.ctime.sec, stat.ctime.nsec }, ":")
	end
end

local function read_index(path, key)
	local file = io.open(path, "rb")
	if not file then
		return
	end
	local data = file:read("*a")
	file:close()
	local ok, cache = pcall(vim.json.decode, data)
	if ok and type(cache) == "table" and cache.key == key and type(cache.index) == "table" then
		return cache.index
	end
end

local function write_index(path, key, index)
	-- 多个实例可能同时首次启动；只发布写完的文件，缓存不可写不影响本次启用。
	local data = vim.json.encode({ key = key, index = index })
	local fd, tmp = vim.uv.fs_mkstemp(path .. ".XXXXXX")
	if not fd then
		return
	end
	local written = vim.uv.fs_write(fd, data)
	if not vim.uv.fs_close(fd) or written ~= #data or not vim.uv.fs_rename(tmp, path) then
		vim.uv.fs_unlink(tmp)
	end
end

local function installed_servers()
	local registry = require("mason-registry")
	local names = registry.get_installed_package_names()
	if #names == 0 then
		return {}
	end

	local key = registry_key()
	local path = vim.fn.stdpath("cache") .. "/mason-lsp.json"
	local index = key and read_index(path, key) or {}
	local changed = false
	local servers = {}
	for _, name in ipairs(names) do
		local server = index[name]
		if server == nil then
			-- 单个包解析失败不影响其他包，也不缓存失败结果。
			local ok, pkg = pcall(registry.get_package, name)
			if ok then
				server = pkg.spec.neovim and pkg.spec.neovim.lspconfig or false
				index[name] = server
				changed = true
			end
		end
		-- StyLua 由 Conform 调用；本机 lspconfig 可能落后于注册表。
		if server and server ~= "stylua" and #vim.api.nvim_get_runtime_file("lsp/" .. server .. ".lua", false) > 0 then
			servers[server] = true
		end
	end
	if key and changed then
		write_index(path, key, index)
	end
	return vim.tbl_keys(servers)
end

M.setup = function()
	vim.cmd.packadd("nvim-lspconfig")
	lazy.track("lspconfig")

	vim.cmd("packadd! mason.nvim")
	require("mason").setup()
	lazy.track("mason")

	-- 构建 LSP 客户端 capabilities（能力声明），告知服务器客户端支持的功能。
	-- 先获取 Neovim 默认 capabilities，再与 mini.completion 的 LSP 补全能力合并。
	-- 注意：这里 require("mini.completion") 会提前加载该模块（其 setup 仍在 InsertEnter），
	-- 但 capabilities 必须在 LSP 启动前就位，无法再延迟。用 pcall 保护避免插件未安装时报错。
	local capabilities = vim.lsp.protocol.make_client_capabilities()
	local ok_mc, mini_completion = pcall(require, "mini.completion")
	if ok_mc and mini_completion.get_lsp_capabilities then
		capabilities = vim.tbl_deep_extend("force", capabilities, mini_completion.get_lsp_capabilities())
	end

	-- 为所有 LSP 服务器设置默认 capabilities
	vim.lsp.config("*", { capabilities = capabilities })

	-- Lua 语言服务器特殊配置：将 "vim" 声明为全局变量，避免 "Undefined global" 诊断
	vim.lsp.config("lua_ls", {
		settings = {
			Lua = {
				diagnostics = { globals = { "vim" } },
			},
		},
	})

	vim.lsp.config("gopls", {
		settings = {
			gopls = { templateExtensions = { "gotmpl" } },
		},
	})

	-- Rust 语言服务器特殊配置：关闭 inactive_code 诊断。
	-- 该诊断会对所有不满足 #[cfg] 条件的代码块（如 target_arch = "wasm32"）
	-- 逐行报 "code is inactive due to #[cfg] directives"，在跨平台项目中噪声很大。
	--
	-- 采用双层防御（实测缺一不可）：
	--   1. 服务端：diagnostics.disabled = { "inactive_code" }
	--      rust-analyzer 官方开关，从源头不发该诊断。
	--   2. 客户端：在 client 级 handler 里按 code == "inactive-code" 过滤兜底。
	--
	-- rust-analyzer 声明了 diagnosticProvider，Neovim 通过 textDocument/diagnostic
	-- 拉取诊断。只过滤 full 响应中的 items，unchanged 交给默认处理器复用上次结果。
	vim.lsp.config("rust_analyzer", {
		settings = {
			["rust-analyzer"] = {
				diagnostics = {
					disabled = { "inactive_code" },
				},
			},
		},
		handlers = {
			["textDocument/diagnostic"] = function(err, result, ctx, config)
				if result and result.kind == "full" and result.items then
					result.items = vim.tbl_filter(function(d)
						return d.code ~= "inactive-code"
					end, result.items)
				end
				return vim.lsp.diagnostic.on_diagnostic(err, result, ctx, config)
			end,
		},
	})

	local servers = installed_servers()
	if #servers > 0 then
		vim.lsp.enable(servers)
	end

	-- 诊断显示配置在 LSP 首次启用时再加载 vim.diagnostic。
	vim.diagnostic.config({
		virtual_text = true,
		signs = {
			text = {
				[vim.diagnostic.severity.ERROR] = "󰅚", -- mdi-alert
				[vim.diagnostic.severity.WARN] = "󰀧", -- mdi-alert-outline
				[vim.diagnostic.severity.INFO] = "󰋼", -- mdi-information-outline
				[vim.diagnostic.severity.HINT] = "󰌵", -- mdi-lightbulb-outline
			},
		},
	})
end

-- ---------------------------------------------------------------------------
-- LSP 键位映射
-- ---------------------------------------------------------------------------
-- 使用函数包装器包裹 LSP 调用，延迟加载 vim.lsp / vim.diagnostic 模块，
-- 避免在启动时预加载这些重型模块。

-- gd - Go to Definition：跳转到定义位置
vim.keymap.set("n", "gd", function()
	vim.lsp.buf.definition()
end, { desc = "跳转到定义" })

-- gh - Hover：显示光标下符号的文档悬浮窗
vim.keymap.set("n", "gh", function()
	vim.lsp.buf.hover()
end, { desc = "悬停查看文档" })

-- <leader>fm - 手动格式化当前 buffer
vim.keymap.set("n", "<leader>fm", function()
	lazy.load("conform", setup_conform)
	require("conform").format({ lsp_format = "fallback" })
end, { desc = "格式化当前 Buffer" })

-- <leader>df - 显示当前行的诊断浮动窗口
-- 注意：原映射 "df" 会破坏 df{char}（删除到字符）操作符动作，故改用 <leader> 前缀。
vim.keymap.set("n", "<leader>df", function()
	vim.diagnostic.open_float()
end, { desc = "显示行诊断" })

-- <leader>ca - Code Action：显示可用的代码操作（如自动修复、重构）
vim.keymap.set("n", "<leader>ca", function()
	vim.lsp.buf.code_action()
end, { desc = "代码操作" })

-- <leader>cr - Rename：重命名光标下的符号
vim.keymap.set("n", "<leader>cr", function()
	vim.lsp.buf.rename()
end, { desc = "重命名符号" })

-- ---------------------------------------------------------------------------
-- 诊断导航
-- ---------------------------------------------------------------------------
-- 保持诊断跳转后的浮窗展示，不把焦点移入浮窗。
local function open_jump_float(_, bufnr)
	vim.diagnostic.open_float({ bufnr = bufnr, scope = "cursor", focus = false })
end

-- 辅助函数：创建诊断跳转的闭包。
-- 参数：
--   next     - true 表示向后跳，false 表示向前跳
--   severity - 可选的严重性过滤（"ERROR", "WARN", "INFO", "HINT"）
--
-- vim.v.count1 是计数前缀的默认值（无数字时为 1），
-- 支持 3]d 跳转到第 3 个诊断。
local diagnostic_goto = function(next, severity)
	return function()
		vim.diagnostic.jump({
			count = (next and 1 or -1) * vim.v.count1,
			severity = severity and vim.diagnostic.severity[severity] or nil,
			on_jump = open_jump_float,
		})
	end
end

-- ]d / [d - 下一个 / 上一个诊断（所有级别）
vim.keymap.set("n", "]d", diagnostic_goto(true), { desc = "下一个诊断" })
vim.keymap.set("n", "[d", diagnostic_goto(false), { desc = "上一个诊断" })

-- ]e / [e - 下一个 / 上一个错误
vim.keymap.set("n", "]e", diagnostic_goto(true, "ERROR"), { desc = "下一个错误" })
vim.keymap.set("n", "[e", diagnostic_goto(false, "ERROR"), { desc = "上一个错误" })

-- ]w / [w - 下一个 / 上一个警告
vim.keymap.set("n", "]w", diagnostic_goto(true, "WARN"), { desc = "下一个警告" })
vim.keymap.set("n", "[w", diagnostic_goto(false, "WARN"), { desc = "上一个警告" })

return M
