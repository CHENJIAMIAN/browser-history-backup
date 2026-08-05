[English](./README.en.md)

# 浏览历史备份

<!-- codex-github-rules:bilingual-summary -->
> **中文简介**：面向 Windows 的隐私优先本地 Chrome 历史备份 CLI 和 Codex 技能

> **English summary**: A privacy-first local Chrome history backup CLI and Codex Skill for Windows

---

面向 Windows 的本地 Chrome 浏览历史备份工具。它把 NirSoft
BrowsingHistoryView 封装为一个有标准 --help、日期范围、可靠等待、元数据和
Windows 任务计划支持的 PowerShell CLI，并附带可供 Codex 自动调用的中文 Skill。

浏览记录始终保留在本机：工具不上传历史、不打印 URL 到终端，也不把任何运行数据纳入
Git 仓库。

## 能力

- 从 NirSoft 官方地址下载并管理 BrowsingHistoryView x64 工具包。
- 导出今天、昨天、指定日期、日期范围或全部 Chrome 历史为 CSV、TSV、HTML、XML。
- 每次导出生成不含 URL 的元数据文件，记录日期范围、行数、Chrome 与工具版本。
- 导出完成后可用 VS Code 打开结果。
- 创建、检查、手动运行和删除 Windows 每日任务；默认每天 00:10 备份前一天。
- 只读取当前 Windows 用户的 Chrome 配置文件，标准输出不泄露历史内容。

## 快速开始

在 PowerShell 7 中运行：

~~~powershell
$cli = Join-Path $PWD 'skill\scripts\browser-history.ps1'
$desktopOutput = Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop)) 'Browser History Backup'
pwsh -NoProfile -File $cli setup --output $desktopOutput
pwsh -NoProfile -File $cli doctor --json
pwsh -NoProfile -File $cli export --date yesterday --open --json
~~~

首次 setup 会从 NirSoft 官方站点下载完整 x64 工具包到当前用户的
`%LOCALAPPDATA%\BrowserHistoryBackup\tools`。导出文件默认保存到同一目录的
`exports` 子目录；使用 `--output` 可指定其他目录。上面的示例通过 Windows
已知文件夹 API 解析桌面，因此适用于盘符变化、OneDrive 重定向和非英文系统。

运行数据目录也可以通过 `--root <目录>` 覆盖；需要在同一终端持续覆盖默认目录时，
设置绝对路径形式的 `BROWSER_HISTORY_BACKUP_ROOT` 环境变量即可。定时任务会保存安装时使用的根目录，
不会在运行时猜测盘符。

## 每日备份

先完成 setup，然后明确安装任务：

~~~powershell
pwsh -NoProfile -File $cli schedule install --time 00:10 --output $desktopOutput
pwsh -NoProfile -File $cli schedule status --json
~~~

任务以当前 Windows 用户的交互式身份运行，因此用户未登录时不会执行。这符合 Chrome
个人资料的数据访问边界。

删除任务需要显式确认：

~~~powershell
pwsh -NoProfile -File $cli schedule remove --force
~~~

## Codex Skill

把 skill 文件夹复制为：

~~~text
C:\Users\<用户名>\.codex\skills\browser-history-backup
~~~

之后可以在 Codex 中使用 $browser-history-backup。Skill 会先运行诊断、避免在聊天
中暴露 URL，并只在用户明确要求后创建或删除定时任务。

## 隐私和限制

- 浏览历史、标题和 URL 均为敏感数据。CLI 仅在用户指定的本地目录中生成导出文件。
- 桌面是显眼且常被同步的位置；将导出放在桌面前，请确认该目录的访问权限和同步策略。
- 不支持无痕模式历史，也不会把旧记录写回 Chrome 自己的历史数据库。
- NirSoft 的日期筛选精度为秒；连续每日备份在边界秒可能需要按元数据审计。
- 本仓库不包含 NirSoft 可执行文件。其下载和使用受 NirSoft 自身许可证约束。

## 许可证

本仓库中的封装代码和 Skill 以 [MIT](LICENSE) 许可证发布。
