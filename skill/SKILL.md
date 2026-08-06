---
name: browser-history-backup
description: 安全导出、查看、诊断并按日定时备份当前 Windows 用户的 Chrome 浏览历史。用户提出“导出浏览记录”“备份昨天或指定日期的 Chrome 历史”“打开历史 CSV”“检查历史备份状态”“设置或删除每日历史备份任务”时使用；适用于本地 Windows Chrome 数据，不上传任何历史记录。
---

> [English](SKILL.en.md)

# 浏览历史备份

使用随 Skill 提供的 scripts/browser-history.ps1，不要直接拼接
BrowsingHistoryView.exe 的旧式参数。CLI 提供标准 --help、可靠等待、日期范围、
元数据与隐私安全输出。

~~~powershell
$skillRoot = if ($env:CODEX_HOME) {
  Join-Path $env:CODEX_HOME 'skills\browser-history-backup'
} else {
  Join-Path $env:USERPROFILE '.codex\skills\browser-history-backup'
}
$cli = Join-Path $skillRoot 'scripts\browser-history.ps1'
~~~

## 工作流

1. 先运行 doctor --json。只报告版本、配置、任务状态和导出目录，绝不读取或输出 URL。
2. 首次使用时运行 setup。它从 NirSoft 官方地址下载完整的 x64 工具包到当前用户的
   `%LOCALAPPDATA%\BrowserHistoryBackup\tools`；已有官方路径时可用
   setup --tool <路径>。用 `--root <目录>` 或绝对路径形式的
   `BROWSER_HISTORY_BACKUP_ROOT` 可覆盖运行数据目录。
3. 导出时始终明确日期或范围，默认目录为运行数据目录的 `exports` 子目录。使用
   --json 获取文件路径和行数，不把 CSV 内容发送到聊天。
4. 用户要求查看时使用 open 或在 export 后加 --open；优先 VS Code。
5. 仅在用户明确要求自动化后安装任务计划。默认在 00:10 导出前一天历史；
   安装后再运行 schedule status --json 验证。删除任务必须先取得确认，再使用
   schedule remove --force。

## 常用命令

~~~powershell
$desktopOutput = Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop)) 'Browser History Backup'
pwsh -NoProfile -File $cli doctor --json
pwsh -NoProfile -File $cli setup --output $desktopOutput
pwsh -NoProfile -File $cli export --date yesterday --open --json
pwsh -NoProfile -File $cli export --from 2026-08-01 --to 2026-08-03 --format csv --json
pwsh -NoProfile -File $cli schedule install --time 00:10 --output $desktopOutput --json
pwsh -NoProfile -File $cli schedule status --json
~~~

## 隐私和限制

- 浏览历史、标题和 URL 都是敏感数据。只报告文件路径、格式、日期范围和行数。
- CLI 只读取当前 Windows 用户的 Chrome 历史，不记录无痕模式数据，不上传数据。
- 每个导出会附带不含 URL 的 .metadata.json，用于核验来源、范围、版本和行数。
- 任务使用交互式当前用户身份；用户未登录 Windows 时不会运行。这符合 Chrome
  个人资料的访问边界。
- 桌面可能会被同步或被其他用户看到；导出到桌面前须确认该目录适合存放 URL 和标题。
- NirSoft 原工具不支持标准 --help，但本 CLI 支持。需要所有参数时运行
  pwsh -NoProfile -File $cli --help。
