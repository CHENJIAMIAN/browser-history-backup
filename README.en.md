[中文](./README.md)

# Browser History Backup

<!-- codex-github-rules:bilingual-summary -->
> **English summary**: A privacy-first local Chrome history backup CLI and Codex Skill for Windows.

---

This Windows tool backs up local Chrome browsing history. It wraps NirSoft BrowsingHistoryView in a PowerShell CLI with standard help, date ranges, reliable waiting, metadata, and Windows Task Scheduler support, and includes a Chinese Skill for Codex automation.

History stays on the local machine. The tool does not upload browsing history, print URLs to the terminal, or place runtime data in the Git repository.

## Capabilities

- Download and manage the BrowsingHistoryView x64 package from the official NirSoft site.
- Export today's, yesterday's, a specified date, a date range, or all Chrome history as CSV, TSV, HTML, or XML.
- Write metadata without URLs after each export, including date range, row count, Chrome version, and tool version.
- Open completed exports with VS Code.
- Install, inspect, run, and remove a daily Windows task; the default is 00:10 for the previous day.
- Read only the current Windows user's Chrome profile; standard output never exposes history content.

## Quick Start

Run in PowerShell 7:

~~~powershell
$cli = Join-Path $PWD 'skill\scripts\browser-history.ps1'
$desktopOutput = Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop)) 'Browser History Backup'
pwsh -NoProfile -File $cli setup --output $desktopOutput
pwsh -NoProfile -File $cli doctor --json
pwsh -NoProfile -File $cli export --date yesterday --open --json
~~~

The first setup downloads the complete x64 package from NirSoft into %LOCALAPPDATA%\BrowserHistoryBackup\tools. Exports go to its exports subdirectory unless --output specifies another directory. The example resolves the Desktop through the Windows known-folder API, so it also works with drive changes, OneDrive redirection, and non-English systems.

Override the runtime directory with --root <directory>, or set the absolute BROWSER_HISTORY_BACKUP_ROOT environment variable for the current terminal. A scheduled task stores the root selected at installation time and does not guess a drive at runtime.

## Daily Backup

Run setup first, then explicitly install the task:

~~~powershell
pwsh -NoProfile -File $cli schedule install --time 00:10 --output $desktopOutput
pwsh -NoProfile -File $cli schedule status --json
~~~

The task runs as the current Windows user's interactive identity, so it does not run while that user is logged out. This preserves Chrome profile access boundaries.

Remove the task with explicit confirmation:

~~~powershell
pwsh -NoProfile -File $cli schedule remove --force
~~~

## Codex Skill

Copy the skill directory to:

~~~text
C:\Users\<username>\.codex\skills\browser-history-backup
~~~

Then use $browser-history-backup in Codex. The Skill runs diagnostics first, avoids exposing URLs in chat, and creates or removes scheduled tasks only after an explicit request.

## Privacy and Limits

- History, titles, and URLs are sensitive. The CLI creates exports only in a local directory chosen by the user.
- Desktop folders are visible and often synchronized; review permissions and sync policy before exporting there.
- Incognito history is not supported, and old records are never written back to Chrome's history database.
- NirSoft date filtering has second-level precision; audit metadata around boundary seconds for consecutive daily backups.
- NirSoft executables are not included in this repository and remain subject to NirSoft's license.

## License

The wrapper code and Skill in this repository are released under [MIT](LICENSE).
