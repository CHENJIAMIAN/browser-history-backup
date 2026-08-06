---
name: browser-history-backup
description: Safely export, inspect, diagnose, and schedule daily backups of the current Windows user's Chrome browsing history. Use when the user asks to export browsing history, back up yesterday's or a specified day's Chrome history, open a history CSV, check backup status, or set up or remove a daily history backup task. This skill works with local Windows Chrome data and never uploads history.
---

> [中文](SKILL.md)

# Browser History Backup

Use the `scripts/browser-history.ps1` script supplied with this Skill. Do not build
legacy `BrowsingHistoryView.exe` arguments directly. The CLI provides standard
`--help`, reliable waiting, date ranges, metadata, and privacy-safe output.

~~~powershell
$skillRoot = if ($env:CODEX_HOME) {
  Join-Path $env:CODEX_HOME 'skills\browser-history-backup'
} else {
  Join-Path $env:USERPROFILE '.codex\skills\browser-history-backup'
}
$cli = Join-Path $skillRoot 'scripts\browser-history.ps1'
~~~

## Workflow

1. Run `doctor --json` first. Report only the version, configuration, task status,
   and export directory; never read or output URLs.
2. On first use, run `setup`. It downloads the complete x64 tool bundle from the
   official NirSoft source to `%LOCALAPPDATA%\BrowserHistoryBackup\tools` for the
   current user. Where an official local path already exists, use
   `setup --tool <path>`. Use `--root <directory>` or an absolute
   `BROWSER_HISTORY_BACKUP_ROOT` value to override the runtime-data directory.
3. Always specify a date or range when exporting. The default output directory is
   the `exports` child directory of the runtime-data directory. Use `--json` for
   file paths and row counts; do not send CSV contents to the chat.
4. When the user asks to inspect results, use `open` or add `--open` after
   `export`; prefer VS Code.
5. Install a scheduled task only after the user explicitly asks for automation.
   By default it exports the prior day's history at 00:10. After installation,
   verify it with `schedule status --json`. Obtain confirmation before deleting a
   task, then use `schedule remove --force`.

## Common commands

~~~powershell
$desktopOutput = Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop)) 'Browser History Backup'
pwsh -NoProfile -File $cli doctor --json
pwsh -NoProfile -File $cli setup --output $desktopOutput
pwsh -NoProfile -File $cli export --date yesterday --open --json
pwsh -NoProfile -File $cli export --from 2026-08-01 --to 2026-08-03 --format csv --json
pwsh -NoProfile -File $cli schedule install --time 00:10 --output $desktopOutput --json
pwsh -NoProfile -File $cli schedule status --json
~~~

## Privacy and limitations

- Browsing history, titles, and URLs are sensitive data. Report only file paths,
  format, date range, and row count.
- The CLI reads only the current Windows user's Chrome history. It does not record
  Incognito data and does not upload data.
- Each export includes a URL-free `.metadata.json` file for verifying the source,
  range, version, and row count.
- The scheduled task runs as the interactive current user and does not run when
  the user is not signed in to Windows. This respects the Chrome-profile access
  boundary.
- The desktop may be synchronized or visible to other users. Before exporting
  there, confirm that the directory is appropriate for URLs and titles.
- The original NirSoft tool does not support standard `--help`, but this CLI does.
  Run `pwsh -NoProfile -File $cli --help` to see all arguments.
