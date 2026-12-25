# 开发 / 验证

本配置要求 **Neovim 0.13+**，使用内置 `vim.pack` 管理插件。以下命令默认在
`~/.config/nvim`（本仓库根目录）执行。

## 文件结构

```
init.lua                   -- 入口：禁用内置插件、加载核心模块并设置 colorscheme
lua/options.lua            -- 全局选项、剪贴板与折叠默认值
lua/keymaps.lua            -- 全局键位映射（Leader = Space）
lua/autocmds.lua           -- 光标恢复、注释延续、Treesitter 折叠
lua/usercmds.lua           -- :PackAdd 安装插件
lua/pack.lua               -- 插件声明、模块配置与懒加载绑定
lua/lazy.lua               -- 自定义懒加载原语（load / on_event / on_keys）
lua/plugins/
  lsp.lua                  -- LSP、Mason 与 conform 格式化
  treesitter.lua            -- 启动加载、延迟安装 parser、更新后同步 parser、按 buffer 启用高亮
  pick.lua                 -- mini.pick 封装：文件、buffer、filetype picker
  files.lua                -- mini.files 文件浏览器与文件操作映射
  git.lua                  -- gitsigns、Neogit、CodeDiff Git 工具链
  starter.lua              -- mini.starter 启动页与模块加载统计
  markdown.lua             -- md-render.nvim Markdown 渲染预览
  neovide.lua              -- Neovide GUI 专属选项与映射
colors/
  ex-catppuccin-mocha.lua   -- 保留的本地配色，当前未启用；默认 clay 由插件提供
nvim-pack-lock.json        -- vim.pack 插件版本锁定文件
PLUGINS.md                 -- 插件列表与加载说明
MAPS.md                    -- 键位映射速查表
DEVELOPMENT.md             -- 开发、验证与常用命令
```

## 启动与懒加载顺序

`init.lua` 先检查 Neovim 版本。低于 0.13 时提示并停止加载，其他版本按以下顺序初始化：

1. `options.lua`：启用 UI2，设置全局选项。
2. `keymaps.lua`：设置 Leader 和全局映射。
3. `autocmds.lua`：注册通用自动命令。
4. `usercmds.lua`：注册 `:PackAdd`。
5. `pack.lua`：登记插件，立即初始化 Treesitter，再注册其他功能域的懒加载入口。
6. 应用 `clay` colorscheme（由 `VOD-Studio/clay.nvim` 提供）。

重型模块不会全部在启动阶段初始化：

| 触发条件                                                  | 模块 / 插件                                                           |
| --------------------------------------------------------- | --------------------------------------------------------------------- |
| 启动阶段                                                  | Treesitter 插件与查询文件；parser 安装检查延后 100ms                  |
| `VimEnter`                                                | `mini.icons`、`mini.statusline`、`mini.clue`                          |
| 普通 buffer 的 `FileType` 或 Mason 命令                    | LSP、Mason（服务器按自身 filetypes 匹配）                             |
| `InsertEnter`                                             | `mini.completion`、`mini.snippets`、`friendly-snippets`、`mini.pairs` |
| `BufReadPost` / `BufWritePost`                            | gitsigns                                                              |
| `BufReadPost` / `BufNewFile` / `BufNew`                    | `mini.surround`、`mini.ai`、`mini.cursorword`                           |
| `BufWritePre` 或 `<leader>fm`                             | conform.nvim                                                          |
| 按键触发                                                  | `mini.pick`、`mini.files`、Neogit、CodeDiff、grug-far                 |
| `<leader>tm` 或 `:MdRender`                               | md-render.nvim                                                        |
| 首次按 `:`                                                | `mini.cmdline`                                                        |

完整插件说明见 [PLUGINS.md](./PLUGINS.md)，完整映射见 [MAPS.md](./MAPS.md)。

命令懒加载使用原生 `CmdUndefined`，加载后由 Neovim 原样重试。不要手工拼接命令，
以免破坏 `:silent` 等修饰符、参数及原命令的校验。

## 语法与启动检查

```bash
# 检查完整配置并退出
nvim --headless -c 'lua dofile("init.lua")' -c 'qa!'

# 只加载插件声明与懒加载配置
nvim --headless -c 'lua require("pack")' -c 'qa!'

# 直接初始化懒加载的 Mason/LSP，避免 Mason 界面异步打开时切走健康检查 buffer
nvim --headless -c 'lua require("lazy").load("lsp", require("plugins.lsp").setup)' \
  -c 'checkhealth mason vim.lsp nvim-treesitter' \
  -c 'lua assert(vim.wait(10000, function() return vim.bo.filetype == "checkhealth" end))' \
  -c 'lua print(table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n"))' \
  -c 'qa!'
```

本配置没有独立的构建、lint、类型检查或测试套件；改动后至少运行完整配置检查。

空启动时 Mason 尚未进入 runtimepath，直接执行 `:checkhealth mason` 可能提示找不到
健康检查。交互使用时，先执行 `:Mason`，待界面加载完成并关闭后再检查；也可先打开普通文件
使其初始化。上述 headless 命令直接初始化模块、不打开 Mason 界面，验证工具环境与 LSP 配置；
服务器是否实际附着仍需打开对应项目文件并查看 `:checkhealth vim.lsp`。

## 性能测量

```bash
# 测量启动时间，日志写入 /tmp/startup.log
nvim --headless --startuptime /tmp/startup.log \
  --cmd 'autocmd VimEnter * ++once lua vim.schedule(function() vim.cmd("qa!") end)'
```

`init.lua` 中记录的启动时间只覆盖同步配置加载和 colorscheme，不包含后续
插件扫描与 `VimEnter` 回调；`--startuptime` 可用于观察完整启动过程。

## 常用命令

`:PackAdd user/repo1 user/repo2` 安装插件，支持 GitHub 简写、完整 URL 和已有本地路径。
小写 `:packadd` 只加载已经安装的插件。要在重启后自动加载，仍需在 `lua/pack.lua` 声明。

| 原生命令 | 操作 |
| --- | --- |
| `:packupdate [name ...]` | 审阅更新，`:write` 应用、`:quit` 取消 |
| `:packupdate! [name ...]` | 跳过确认，直接更新全部或指定插件 |
| `:packupdate ++offline` | 使用本地缓存检查更新，不联网 |
| `:packupdate ++lockfile` | 以锁文件中的版本为目标，预览同步操作 |
| `:packdel name ...` | 删除指定的未启用插件 |
| `:packdel ++all` | 清理全部未启用插件 |

`:packupdate` 和 `:packdel` 可简写为 `:packu` 和 `:packd`。删除前先从 `lua/pack.lua`
移除声明并 `:restart`。清理时不要给 `:packdel ++all` 加 `!`，否则连已启用的插件也会被删除。

当前默认 colorscheme 为 `clay`，由 `lua/pack.lua` 声明的 `VOD-Studio/clay.nvim`
提供；`colors/ex-catppuccin-mocha.lua` 仅保留为未启用的本地配色。`ex-colors.nvim`
未启用，因此当前没有 `:ExColors!` 命令。

LSP 初始化时只扫描当时已经安装的 Mason 包。执行 `:MasonInstall <pkg>` 后，重启
Neovim，新的服务器才会进入自动启用列表。

`nvim-treesitter/main` 不支持懒加载，因此在首次 `FileType` 前加载插件和查询文件，
高亮仍按 buffer 启用。更新该插件后，原生 `PackChanged` 事件会异步更新已安装的
parser；普通启动、其他插件更新及安装/删除事件不会触发这次全量 parser 更新。
需要单独更新 parser 时可执行 `:TSUpdate`。等待更新完成后再 `:restart`，
让已加载的 parser、查询与插件代码一并重新生效。

## 会话重启

`:restart` / `ZR` 会保存并恢复当前会话；`:restart!` 不恢复会话。
配置在重启的 `SessionLoadPost` 中重建各窗口里的 `ministarter://` 启动页，
保留普通文件窗口、标签页和当前焦点，不覆盖全局 `ZR`。

验证时分别从启动页、普通文件执行 `ZR`；再保留一个非当前标签页中的启动页执行
`:restart`，确认启动页仍有内容，普通文件的当前标签页与光标位置保持不变。
