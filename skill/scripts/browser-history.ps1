[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$CliArgs
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:ProductName = 'Codex Browser History Backup'
$script:ToolDownloadUrl = 'https://www.nirsoft.net/utils/browsinghistoryview-x64.zip'
$script:DefaultTaskName = 'Codex Browser History Backup'
$script:ScriptPath = $PSCommandPath

function Get-DefaultRoot {
    $rootOverride = [Environment]::GetEnvironmentVariable('BROWSER_HISTORY_BACKUP_ROOT')
    if (-not [string]::IsNullOrWhiteSpace($rootOverride)) {
        $expandedRoot = [Environment]::ExpandEnvironmentVariables($rootOverride)
        if (-not [IO.Path]::IsPathRooted($expandedRoot)) {
            throw '环境变量 BROWSER_HISTORY_BACKUP_ROOT 必须是绝对路径。'
        }
        return [IO.Path]::GetFullPath($expandedRoot)
    }

    $localAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if ([string]::IsNullOrWhiteSpace($localAppData)) {
        throw '无法解析当前用户的 LocalAppData 目录。请通过 --root 指定运行数据目录。'
    }
    return (Join-Path $localAppData 'BrowserHistoryBackup')
}

function Resolve-FullPath {
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$BasePath = (Get-Location).Path
    )

    $expanded = [Environment]::ExpandEnvironmentVariables($Path)
    if ([IO.Path]::IsPathRooted($expanded)) {
        return [IO.Path]::GetFullPath($expanded)
    }
    return [IO.Path]::GetFullPath((Join-Path $BasePath $expanded))
}

function Ensure-Directory {
    param([Parameter(Mandatory)][string]$Path)

    [void][IO.Directory]::CreateDirectory($Path)
    return $Path
}

function Get-ConfigPath {
    param([Parameter(Mandatory)][string]$Root)
    return (Join-Path $Root 'config.json')
}

function Get-StatePath {
    param([Parameter(Mandatory)][string]$Root)
    return (Join-Path $Root 'last-export.json')
}

function Get-DefaultConfig {
    param([Parameter(Mandatory)][string]$Root)

    return @{
        schemaVersion = 1
        toolPath = (Join-Path $Root 'tools\BrowsingHistoryView\BrowsingHistoryView.exe')
        outputDirectory = (Join-Path $Root 'exports')
        format = 'csv'
        taskName = $script:DefaultTaskName
        scheduleTime = '00:10'
    }
}

function Get-Config {
    param([Parameter(Mandatory)][string]$Root)

    $config = Get-DefaultConfig -Root $Root
    $configPath = Get-ConfigPath -Root $Root
    if (-not (Test-Path -LiteralPath $configPath)) {
        return $config
    }

    $loaded = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable
    foreach ($key in @($config.Keys)) {
        if ($loaded.ContainsKey($key) -and $null -ne $loaded[$key]) {
            $config[$key] = $loaded[$key]
        }
    }
    return $config
}

function Save-Config {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][hashtable]$Config
    )

    Ensure-Directory -Path $Root | Out-Null
    $Config | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Get-ConfigPath -Root $Root) -Encoding utf8
}

function Get-State {
    param([Parameter(Mandatory)][string]$Root)

    $statePath = Get-StatePath -Root $Root
    if (-not (Test-Path -LiteralPath $statePath)) {
        return $null
    }
    return (Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json -AsHashtable)
}

function Save-State {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][hashtable]$State
    )

    $State | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Get-StatePath -Root $Root) -Encoding utf8
}

function Parse-Cli {
    param([string[]]$Arguments)

    $valueOptions = @('root', 'output', 'file', 'date', 'from', 'to', 'format', 'time', 'tool', 'task-name')
    $flags = @('help', 'open', 'json', 'quiet', 'force', 'overwrite', 'all')
    $parsed = @{
        command = 'help'
        positionals = [System.Collections.Generic.List[string]]::new()
        options = @{}
        flags = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    }

    $tokens = @($Arguments)
    for ($index = 0; $index -lt $tokens.Count; $index++) {
        $token = $tokens[$index]
        if ($token -in @('--help', '-h')) {
            [void]$parsed.flags.Add('help')
            continue
        }
        if ($token.StartsWith('--')) {
            $name = $token.Substring(2).ToLowerInvariant()
            if ($valueOptions -contains $name) {
                if ($index + 1 -ge $tokens.Count -or $tokens[$index + 1].StartsWith('--')) {
                    throw "选项 --$name 需要一个值。"
                }
                $index++
                $parsed.options[$name] = $tokens[$index]
                continue
            }
            if ($flags -contains $name) {
                [void]$parsed.flags.Add($name)
                continue
            }
            throw "未知选项：$token。运行 --help 查看可用命令。"
        }
        if ($parsed.command -eq 'help') {
            $parsed.command = $token.ToLowerInvariant()
        }
        else {
            [void]$parsed.positionals.Add($token)
        }
    }

    return $parsed
}

function Test-Flag {
    param(
        [Parameter(Mandatory)][hashtable]$Parsed,
        [Parameter(Mandatory)][string]$Name
    )
    return $Parsed.flags.Contains($Name)
}

function Get-Option {
    param(
        [Parameter(Mandatory)][hashtable]$Parsed,
        [Parameter(Mandatory)][string]$Name,
        $DefaultValue = $null
    )
    if ($Parsed.options.ContainsKey($Name)) {
        return $Parsed.options[$Name]
    }
    return $DefaultValue
}

function Get-Root {
    param([Parameter(Mandatory)][hashtable]$Parsed)

    $rootOption = Get-Option -Parsed $Parsed -Name 'root'
    $root = if ($rootOption) {
        Resolve-FullPath -Path $rootOption
    }
    else {
        Get-DefaultRoot
    }
    Ensure-Directory -Path $root | Out-Null
    return $root
}

function Get-ChromeExecutable {
    $programFilesX86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
    $candidates = @(
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
        (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe')
    )
    if ($programFilesX86) {
        $candidates += (Join-Path $programFilesX86 'Google\Chrome\Application\chrome.exe')
    }
    $candidates = $candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
    return ($candidates | Select-Object -First 1)
}

function Get-ChromeVersion {
    $chrome = Get-ChromeExecutable
    if (-not $chrome) {
        return $null
    }
    return (Get-Item -LiteralPath $chrome).VersionInfo.ProductVersion
}

function Get-ToolVersion {
    param([Parameter(Mandatory)][string]$ToolPath)
    return (Get-Item -LiteralPath $ToolPath).VersionInfo.ProductVersion
}

function Resolve-ToolPath {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][hashtable]$Parsed
    )

    $toolOverride = Get-Option -Parsed $Parsed -Name 'tool'
    $candidate = if ($toolOverride) {
        Resolve-FullPath -Path $toolOverride
    }
    else {
        Resolve-FullPath -Path ([string]$Config.toolPath) -BasePath $Root
    }
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
        throw "未找到 BrowsingHistoryView.exe。先运行 setup，或通过 --tool 指定官方工具路径。"
    }
    return $candidate
}

function Invoke-ProcessAndWait {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string[]]$ArgumentList,
        [int]$TimeoutSeconds = 120
    )

    # Start-Process joins string arrays without preserving embedded spaces.
    # Quote each native argument so NirSoft receives date-time filters intact.
    $commandLine = ($ArgumentList | ForEach-Object {
            $argument = [string]$_
            if ($argument -match '[\s"]') {
                '"' + $argument.Replace('"', '\"') + '"'
            }
            else {
                $argument
            }
        }) -join ' '
    $process = Start-Process -FilePath $FilePath -ArgumentList $commandLine -WindowStyle Hidden -PassThru
    try {
        $process | Wait-Process -Timeout $TimeoutSeconds -ErrorAction Stop
    }
    catch {
        if (-not $process.HasExited) {
            $process | Stop-Process -Force
        }
        throw "命令在 $TimeoutSeconds 秒内没有完成：$FilePath"
    }
    if ($process.ExitCode -ne 0) {
        throw "命令失败，退出码：$($process.ExitCode)"
    }
}

function Install-Tool {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][hashtable]$Parsed
    )

    $outputOption = Get-Option -Parsed $Parsed -Name 'output'
    if ($outputOption) {
        $Config.outputDirectory = Resolve-FullPath -Path $outputOption
        Ensure-Directory -Path $Config.outputDirectory | Out-Null
    }

    $toolOverride = Get-Option -Parsed $Parsed -Name 'tool'
    if ($toolOverride) {
        $providedPath = Resolve-FullPath -Path $toolOverride
        if (-not (Test-Path -LiteralPath $providedPath -PathType Leaf)) {
            throw "--tool 指定的文件不存在：$providedPath"
        }
        $Config.toolPath = $providedPath
        Save-Config -Root $Root -Config $Config
        return @{
            action = 'setup'
            toolPath = $providedPath
            toolVersion = Get-ToolVersion -ToolPath $providedPath
            downloaded = $false
            outputDirectory = $Config.outputDirectory
        }
    }

    $toolDirectory = Join-Path $Root 'tools\BrowsingHistoryView'
    $toolPath = Join-Path $toolDirectory 'BrowsingHistoryView.exe'
    if ((Test-Path -LiteralPath $toolPath) -and -not (Test-Flag -Parsed $Parsed -Name 'force')) {
        $Config.toolPath = $toolPath
        Save-Config -Root $Root -Config $Config
        return @{
            action = 'setup'
            toolPath = $toolPath
            toolVersion = Get-ToolVersion -ToolPath $toolPath
            downloaded = $false
            outputDirectory = $Config.outputDirectory
        }
    }

    Ensure-Directory -Path $toolDirectory | Out-Null
    $archive = Join-Path $toolDirectory 'browsinghistoryview-x64.zip'
    $aria2 = Get-Command aria2c -ErrorAction SilentlyContinue
    if ($aria2) {
        Invoke-ProcessAndWait -FilePath $aria2.Source -ArgumentList @(
            '--allow-overwrite=true',
            '--file-allocation=none',
            "--dir=$toolDirectory",
            '--out=browsinghistoryview-x64.zip',
            $script:ToolDownloadUrl
        ) -TimeoutSeconds 120
    }
    else {
        Invoke-WebRequest -Uri $script:ToolDownloadUrl -OutFile $archive
    }
    if (-not (Test-Path -LiteralPath $archive -PathType Leaf)) {
        throw "官方下载未生成 ZIP：$archive"
    }

    $sevenZip = Get-Command 7z -ErrorAction SilentlyContinue
    if ($sevenZip) {
        Invoke-ProcessAndWait -FilePath $sevenZip.Source -ArgumentList @(
            'x',
            '-y',
            $archive,
            "-o$toolDirectory"
        ) -TimeoutSeconds 60
    }
    else {
        Expand-Archive -LiteralPath $archive -DestinationPath $toolDirectory -Force
    }
    if (-not (Test-Path -LiteralPath $toolPath -PathType Leaf)) {
        throw "官方 ZIP 中没有找到 BrowsingHistoryView.exe。"
    }

    $Config.toolPath = $toolPath
    Save-Config -Root $Root -Config $Config
    return @{
        action = 'setup'
        toolPath = $toolPath
        toolVersion = Get-ToolVersion -ToolPath $toolPath
        downloaded = $true
        outputDirectory = $Config.outputDirectory
    }
}

function Resolve-Day {
    param([Parameter(Mandatory)][string]$Value)

    switch ($Value.ToLowerInvariant()) {
        'today' { return (Get-Date).Date }
        'yesterday' { return (Get-Date).Date.AddDays(-1) }
        default {
            $parsedDate = [datetime]::MinValue
            if (-not [datetime]::TryParseExact(
                    $Value,
                    'yyyy-MM-dd',
                    [Globalization.CultureInfo]::InvariantCulture,
                    [Globalization.DateTimeStyles]::None,
                    [ref]$parsedDate
                )) {
                throw "日期必须是 today、yesterday 或 yyyy-MM-dd：$Value"
            }
            return $parsedDate.Date
        }
    }
}

function Get-ExportRange {
    param([Parameter(Mandatory)][hashtable]$Parsed)

    if (Test-Flag -Parsed $Parsed -Name 'all') {
        return $null
    }
    $dateOption = Get-Option -Parsed $Parsed -Name 'date'
    $fromOption = Get-Option -Parsed $Parsed -Name 'from'
    $toOption = Get-Option -Parsed $Parsed -Name 'to'
    if ($dateOption -and ($fromOption -or $toOption)) {
        throw '--date 不能与 --from 或 --to 同时使用。'
    }
    if ($fromOption -xor $toOption) {
        throw '--from 与 --to 必须同时提供。'
    }

    if ($dateOption) {
        $from = Resolve-Day -Value $dateOption
        $to = $from.AddDays(1).AddSeconds(-1)
    }
    elseif ($fromOption) {
        $from = Resolve-Day -Value $fromOption
        $to = (Resolve-Day -Value $toOption).AddDays(1).AddSeconds(-1)
        if ($to -lt $from) {
            throw '--to 不能早于 --from。'
        }
    }
    else {
        $from = (Get-Date).Date
        $to = Get-Date
    }
    return @{ from = $from; to = $to }
}

function Get-FormatDetails {
    param([Parameter(Mandatory)][string]$Format)

    switch ($Format.ToLowerInvariant()) {
        'csv' { return @{ extension = 'csv'; switch = '/scomma' } }
        'tsv' { return @{ extension = 'tsv'; switch = '/stab' } }
        'html' { return @{ extension = 'html'; switch = '/shtml' } }
        'xml' { return @{ extension = 'xml'; switch = '/sxml' } }
        default { throw "不支持的格式：$Format。可用值：csv、tsv、html、xml。" }
    }
}

function Get-ExportDirectory {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][hashtable]$Parsed
    )

    $outputOption = Get-Option -Parsed $Parsed -Name 'output'
    $directory = if ($outputOption) {
        Resolve-FullPath -Path $outputOption
    }
    else {
        Resolve-FullPath -Path ([string]$Config.outputDirectory) -BasePath $Root
    }
    Ensure-Directory -Path $directory | Out-Null
    return $directory
}

function Get-ExportFileName {
    param(
        [hashtable]$Range,
        [Parameter(Mandatory)][string]$Extension
    )

    if ($null -eq $Range) {
        return 'chrome-history-all-{0}.{1}' -f (Get-Date -Format 'yyyy-MM-dd_HHmmss'), $Extension
    }
    $fromStamp = $Range.from.ToString('yyyy-MM-dd')
    $toStamp = $Range.to.ToString('yyyy-MM-dd')
    if ($fromStamp -eq $toStamp) {
        return 'chrome-history-{0}.{1}' -f $fromStamp, $Extension
    }
    return 'chrome-history-{0}_to_{1}.{2}' -f $fromStamp, $toStamp, $Extension
}

function Get-AvailableFilePath {
    param(
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][string]$FileName,
        [bool]$Overwrite
    )

    $candidate = Join-Path $Directory $FileName
    if ($Overwrite -or -not (Test-Path -LiteralPath $candidate)) {
        return $candidate
    }
    $baseName = [IO.Path]::GetFileNameWithoutExtension($FileName)
    $extension = [IO.Path]::GetExtension($FileName)
    for ($number = 2; $number -lt 10000; $number++) {
        $candidate = Join-Path $Directory ('{0}-{1}{2}' -f $baseName, $number, $extension)
        if (-not (Test-Path -LiteralPath $candidate)) {
            return $candidate
        }
    }
    throw "无法为导出文件分配可用文件名：$FileName"
}

function Wait-ForOutputFile {
    param(
        [Parameter(Mandatory)][string]$Path,
        [int]$TimeoutSeconds = 15
    )

    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        return $true
    }
    $directory = Split-Path -Parent $Path
    $name = Split-Path -Leaf $Path
    $watcher = [IO.FileSystemWatcher]::new($directory, $name)
    $watcher.EnableRaisingEvents = $true
    try {
        if (Test-Path -LiteralPath $Path -PathType Leaf) {
            return $true
        }
        [void]$watcher.WaitForChanged(
            [IO.WatcherChangeTypes]::Created -bor [IO.WatcherChangeTypes]::Changed,
            $TimeoutSeconds * 1000
        )
        return (Test-Path -LiteralPath $Path -PathType Leaf)
    }
    finally {
        $watcher.Dispose()
    }
}

function Get-DataRowCount {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Format
    )

    if ($Format -notin @('csv', 'tsv')) {
        return $null
    }
    $lineCount = 0
    foreach ($unused in [IO.File]::ReadLines($Path)) {
        $lineCount++
    }
    return [Math]::Max(0, $lineCount - 1)
}

function Export-History {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][hashtable]$Parsed
    )

    $toolPath = Resolve-ToolPath -Root $Root -Config $Config -Parsed $Parsed
    $format = ([string](Get-Option -Parsed $Parsed -Name 'format' -DefaultValue $Config.format)).ToLowerInvariant()
    $formatDetails = Get-FormatDetails -Format $format
    $range = Get-ExportRange -Parsed $Parsed
    $outputDirectory = Get-ExportDirectory -Root $Root -Config $Config -Parsed $Parsed
    $fileOption = Get-Option -Parsed $Parsed -Name 'file'
    $overwrite = (Test-Flag -Parsed $Parsed -Name 'overwrite') -or (Test-Flag -Parsed $Parsed -Name 'force')

    if ($fileOption) {
        $outputPath = Resolve-FullPath -Path $fileOption -BasePath $outputDirectory
        $actualExtension = [IO.Path]::GetExtension($outputPath).TrimStart('.').ToLowerInvariant()
        if ($actualExtension -and $actualExtension -ne $formatDetails.extension) {
            throw "--file 的扩展名 .$actualExtension 与 --format $format 不一致。"
        }
        if (-not $actualExtension) {
            $outputPath = "$outputPath.$($formatDetails.extension)"
        }
    }
    else {
        $fileName = Get-ExportFileName -Range $range -Extension $formatDetails.extension
        $outputPath = Get-AvailableFilePath -Directory $outputDirectory -FileName $fileName -Overwrite $overwrite
    }

    $partialPath = "$outputPath.partial"
    if (Test-Path -LiteralPath $partialPath) {
        [IO.File]::Delete($partialPath)
    }
    $arguments = @(
        '/HistorySource', '2',
        '/LoadIE', '0',
        '/LoadFirefox', '0',
        '/LoadChrome', '1',
        '/LoadSafari', '0',
        '/StopIECacheTask', '0'
    )
    if ($range) {
        $arguments += @(
            '/VisitTimeFilterType', '4',
            '/VisitTimeFrom', $range.from.ToString('dd-MM-yyyy HH:mm:ss'),
            '/VisitTimeTo', $range.to.ToString('dd-MM-yyyy HH:mm:ss')
        )
    }
    $arguments += @('/sort', '~Visit Time', $formatDetails.switch, $partialPath)

    try {
        Invoke-ProcessAndWait -FilePath $toolPath -ArgumentList $arguments -TimeoutSeconds 180
        if (-not (Wait-ForOutputFile -Path $partialPath)) {
            throw "导出程序没有生成文件：$partialPath"
        }
        if (Test-Path -LiteralPath $outputPath) {
            if (-not $overwrite) {
                throw "目标文件已存在：$outputPath"
            }
            [IO.File]::Delete($outputPath)
        }
        [IO.File]::Move($partialPath, $outputPath)
    }
    catch {
        if (Test-Path -LiteralPath $partialPath) {
            [IO.File]::Delete($partialPath)
        }
        throw
    }

    $rows = Get-DataRowCount -Path $outputPath -Format $format
    $metadata = @{
        schemaVersion = 1
        generatedAt = (Get-Date).ToString('o')
        browser = 'Chrome'
        source = 'current-user'
        chromeVersion = Get-ChromeVersion
        historyToolVersion = Get-ToolVersion -ToolPath $toolPath
        format = $format
        dataRows = $rows
        range = if ($range) {
            @{ from = $range.from.ToString('o'); to = $range.to.ToString('o') }
        }
        else {
            $null
        }
        file = [IO.Path]::GetFileName($outputPath)
    }
    $metadataPath = "$outputPath.metadata.json"
    $metadata | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $metadataPath -Encoding utf8
    Save-State -Root $Root -State @{
        lastExportPath = $outputPath
        metadataPath = $metadataPath
        generatedAt = $metadata.generatedAt
    }

    return @{
        action = 'export'
        file = $outputPath
        metadataFile = $metadataPath
        dataRows = $rows
        format = $format
        range = $metadata.range
    }
}

function Open-Export {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][hashtable]$Parsed
    )

    $fileOption = Get-Option -Parsed $Parsed -Name 'file'
    if ($fileOption) {
        $filePath = Resolve-FullPath -Path $fileOption
    }
    else {
        $state = Get-State -Root $Root
        if (-not $state -or -not $state.ContainsKey('lastExportPath')) {
            throw '没有可打开的历史导出文件。先运行 export，或使用 open --file <路径>。'
        }
        $filePath = [string]$state.lastExportPath
    }
    if (-not (Test-Path -LiteralPath $filePath -PathType Leaf)) {
        throw "文件不存在：$filePath"
    }

    $code = Get-Command code -ErrorAction SilentlyContinue
    if ($code) {
        $goto = '{0}:1' -f $filePath
        Start-Process -FilePath $code.Source -ArgumentList @('--reuse-window', '--goto', $goto) | Out-Null
        return @{ action = 'open'; file = $filePath; application = 'Visual Studio Code' }
    }
    Invoke-Item -LiteralPath $filePath
    return @{ action = 'open'; file = $filePath; application = 'system-default' }
}

function Get-TaskName {
    param(
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][hashtable]$Parsed
    )
    return [string](Get-Option -Parsed $Parsed -Name 'task-name' -DefaultValue $Config.taskName)
}

function Resolve-ScheduleTime {
    param([Parameter(Mandatory)][string]$Value)

    $time = [datetime]::MinValue
    if (-not [datetime]::TryParseExact(
            $Value,
            'HH:mm',
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::None,
            [ref]$time
        )) {
        throw '--time 必须是 24 小时制 HH:mm，例如 00:10。'
    }
    return $time
}

function Install-Schedule {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][hashtable]$Parsed
    )

    $toolPath = Resolve-ToolPath -Root $Root -Config $Config -Parsed $Parsed
    $outputDirectory = Get-ExportDirectory -Root $Root -Config $Config -Parsed $Parsed
    $timeText = [string](Get-Option -Parsed $Parsed -Name 'time' -DefaultValue $Config.scheduleTime)
    $time = Resolve-ScheduleTime -Value $timeText
    $taskName = Get-TaskName -Config $Config -Parsed $Parsed
    $pwsh = (Get-Command pwsh -ErrorAction Stop).Source
    $taskArguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" export --root "{1}" --date yesterday --output "{2}" --overwrite --quiet --json' -f $script:ScriptPath, $Root, $outputDirectory
    $action = New-ScheduledTaskAction -Execute $pwsh -Argument $taskArguments
    $trigger = New-ScheduledTaskTrigger -Daily -At ([datetime]::Today.Add($time.TimeOfDay))
    $userId = if ($env:USERDOMAIN) { "$env:USERDOMAIN\$env:USERNAME" } else { $env:USERNAME }
    $principal = New-ScheduledTaskPrincipal -UserId $userId -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Description '每天备份前一天的 Chrome 浏览历史。' -Force | Out-Null

    $Config.taskName = $taskName
    $Config.scheduleTime = $timeText
    $Config.toolPath = $toolPath
    $Config.outputDirectory = $outputDirectory
    Save-Config -Root $Root -Config $Config
    return @{
        action = 'schedule-install'
        taskName = $taskName
        time = $timeText
        outputDirectory = $outputDirectory
    }
}

function Get-ScheduleStatus {
    param(
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][hashtable]$Parsed
    )

    $taskName = Get-TaskName -Config $Config -Parsed $Parsed
    $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    if (-not $task) {
        return @{ action = 'schedule-status'; installed = $false; taskName = $taskName }
    }
    $info = Get-ScheduledTaskInfo -TaskName $taskName
    return @{
        action = 'schedule-status'
        installed = $true
        taskName = $taskName
        state = [string]$task.State
        lastRunTime = $info.LastRunTime.ToString('o')
        lastTaskResult = $info.LastTaskResult
        nextRunTime = $info.NextRunTime.ToString('o')
    }
}

function Remove-Schedule {
    param(
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][hashtable]$Parsed
    )

    if (-not ((Test-Flag -Parsed $Parsed -Name 'force') -or (Test-Flag -Parsed $Parsed -Name 'overwrite'))) {
        throw '删除定时任务需要明确添加 --force。'
    }
    $taskName = Get-TaskName -Config $Config -Parsed $Parsed
    if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
    }
    return @{ action = 'schedule-remove'; taskName = $taskName; removed = $true }
}

function Run-Schedule {
    param(
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][hashtable]$Parsed
    )

    $taskName = Get-TaskName -Config $Config -Parsed $Parsed
    if (-not (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue)) {
        throw "尚未安装定时任务：$taskName"
    }
    Start-ScheduledTask -TaskName $taskName
    return @{ action = 'schedule-run'; taskName = $taskName; started = $true }
}

function Get-DoctorResult {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][hashtable]$Parsed
    )

    $toolPath = $null
    try {
        $toolPath = Resolve-ToolPath -Root $Root -Config $Config -Parsed $Parsed
    }
    catch {
        $toolPath = $null
    }
    $profileRoot = Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data'
    $historyDatabases = if (Test-Path -LiteralPath $profileRoot) {
        @(Get-ChildItem -LiteralPath $profileRoot -Directory -ErrorAction SilentlyContinue |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'History') }).Count
    }
    else {
        0
    }
    $outputDirectory = Get-ExportDirectory -Root $Root -Config $Config -Parsed $Parsed
    return @{
        action = 'doctor'
        rootDirectory = $Root
        chromeVersion = Get-ChromeVersion
        chromeProfilesWithHistory = $historyDatabases
        toolInstalled = ($null -ne $toolPath)
        toolPath = $toolPath
        toolVersion = if ($toolPath) { Get-ToolVersion -ToolPath $toolPath } else { $null }
        outputDirectory = $outputDirectory
        outputDirectoryExists = (Test-Path -LiteralPath $outputDirectory)
        schedule = Get-ScheduleStatus -Config $Config -Parsed $Parsed
    }
}

function Update-Config {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][hashtable]$Parsed
    )

    $changed = $false
    $output = Get-Option -Parsed $Parsed -Name 'output'
    if ($output) {
        $Config.outputDirectory = Resolve-FullPath -Path $output
        Ensure-Directory -Path $Config.outputDirectory | Out-Null
        $changed = $true
    }
    $tool = Get-Option -Parsed $Parsed -Name 'tool'
    if ($tool) {
        $toolPath = Resolve-FullPath -Path $tool
        if (-not (Test-Path -LiteralPath $toolPath -PathType Leaf)) {
            throw "--tool 指定的文件不存在：$toolPath"
        }
        $Config.toolPath = $toolPath
        $changed = $true
    }
    $taskName = Get-Option -Parsed $Parsed -Name 'task-name'
    if ($taskName) {
        $Config.taskName = $taskName
        $changed = $true
    }
    if ($changed) {
        Save-Config -Root $Root -Config $Config
    }
    return @{ action = 'config'; changed = $changed; config = $Config }
}

function Write-Result {
    param(
        [Parameter(Mandatory)][hashtable]$Result,
        [Parameter(Mandatory)][hashtable]$Parsed
    )

    if (Test-Flag -Parsed $Parsed -Name 'json') {
        $Result | ConvertTo-Json -Depth 8
        return
    }
    if (Test-Flag -Parsed $Parsed -Name 'quiet') {
        return
    }

    switch ($Result.action) {
        'setup' {
            Write-Host "准备完成：$($Result.toolPath)（版本 $($Result.toolVersion)）"
        }
        'export' {
            $rowText = if ($null -eq $Result.dataRows) { '不适用' } else { [string]$Result.dataRows }
            Write-Host "已导出 Chrome 历史：$($Result.file)"
            Write-Host "数据行数：$rowText；元数据：$($Result.metadataFile)"
        }
        'open' {
            Write-Host "已用 $($Result.application) 打开：$($Result.file)"
        }
        'schedule-install' {
            Write-Host "已安装每日任务“$($Result.taskName)”，每天 $($Result.time) 备份前一天历史。"
        }
        'schedule-remove' {
            Write-Host "已删除定时任务：$($Result.taskName)"
        }
        'schedule-run' {
            Write-Host "已启动定时任务：$($Result.taskName)"
        }
        default {
            $Result | ConvertTo-Json -Depth 8
        }
    }
}

function Show-Help {
    @'
Codex Browser History Backup

全局选项：
  --root <目录>  覆盖运行数据目录；也可设置 BROWSER_HISTORY_BACKUP_ROOT（绝对路径）。

用法：
  browser-history.ps1 setup [--output <目录>] [--tool <BrowsingHistoryView.exe>]
  browser-history.ps1 doctor
  browser-history.ps1 export [--date today|yesterday|YYYY-MM-DD]
      [--from YYYY-MM-DD --to YYYY-MM-DD] [--all]
      [--format csv|tsv|html|xml] [--output <目录>] [--file <文件>]
      [--overwrite] [--open]
  browser-history.ps1 open [--file <文件>]
  browser-history.ps1 schedule install [--time HH:mm] [--output <目录>]
  browser-history.ps1 schedule status
  browser-history.ps1 schedule run
  browser-history.ps1 schedule remove --force
  browser-history.ps1 config show
  browser-history.ps1 config set [--output <目录>] [--tool <路径>] [--task-name <名称>]

示例：
  $desktopOutput = Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop)) 'Browser History Backup'
  .\browser-history.ps1 setup --output $desktopOutput
  .\browser-history.ps1 export --date yesterday --open
  .\browser-history.ps1 export --from 2026-08-01 --to 2026-08-03 --format csv
  .\browser-history.ps1 schedule install --time 00:10

行为：
  - 只读取当前 Windows 用户的 Chrome 历史；不会上传数据或打印 URL。
  - 运行数据默认保存在 %LOCALAPPDATA%\BrowserHistoryBackup；可用 --root 或
    BROWSER_HISTORY_BACKUP_ROOT 指定其他目录。
  - export 默认导出当天已有记录；定时任务固定导出前一天。
  - 每个导出文件都会生成不含 URL 的 .metadata.json 供核验。
'@ | Write-Output
}

function Invoke-Main {
    param([Parameter(Mandatory)][hashtable]$Parsed)

    if (Test-Flag -Parsed $Parsed -Name 'help') {
        Show-Help
        return
    }

    $root = Get-Root -Parsed $Parsed
    $config = Get-Config -Root $root
    switch ($Parsed.command) {
        'help' {
            Show-Help
            return
        }
        'setup' {
            $result = Install-Tool -Root $root -Config $config -Parsed $Parsed
            Write-Result -Result $result -Parsed $Parsed
            return
        }
        'doctor' {
            $result = Get-DoctorResult -Root $root -Config $config -Parsed $Parsed
            Write-Result -Result $result -Parsed $Parsed
            return
        }
        'export' {
            $result = Export-History -Root $root -Config $config -Parsed $Parsed
            Write-Result -Result $result -Parsed $Parsed
            if (Test-Flag -Parsed $Parsed -Name 'open') {
                $openParsed = @{
                    options = @{ file = $result.file }
                    flags = $Parsed.flags
                }
                $openResult = Open-Export -Root $root -Parsed $openParsed
                Write-Result -Result $openResult -Parsed $Parsed
            }
            return
        }
        'open' {
            $result = Open-Export -Root $root -Parsed $Parsed
            Write-Result -Result $result -Parsed $Parsed
            return
        }
        'schedule' {
            $subcommand = if ($Parsed.positionals.Count -gt 0) {
                $Parsed.positionals[0].ToLowerInvariant()
            }
            else {
                'status'
            }
            switch ($subcommand) {
                'install' { $result = Install-Schedule -Root $root -Config $config -Parsed $Parsed }
                'status' { $result = Get-ScheduleStatus -Config $config -Parsed $Parsed }
                'run' { $result = Run-Schedule -Config $config -Parsed $Parsed }
                'remove' { $result = Remove-Schedule -Config $config -Parsed $Parsed }
                default { throw "未知 schedule 子命令：$subcommand。可用值：install、status、run、remove。" }
            }
            Write-Result -Result $result -Parsed $Parsed
            return
        }
        'config' {
            $subcommand = if ($Parsed.positionals.Count -gt 0) {
                $Parsed.positionals[0].ToLowerInvariant()
            }
            else {
                'show'
            }
            switch ($subcommand) {
                'show' {
                    Write-Result -Result @{
                        action = 'config'
                        changed = $false
                        config = $config
                    } -Parsed $Parsed
                }
                'set' {
                    $result = Update-Config -Root $root -Config $config -Parsed $Parsed
                    Write-Result -Result $result -Parsed $Parsed
                }
                default { throw "未知 config 子命令：$subcommand。可用值：show、set。" }
            }
            return
        }
        default {
            throw "未知命令：$($Parsed.command)。运行 --help 查看可用命令。"
        }
    }
}

try {
    Invoke-Main -Parsed (Parse-Cli -Arguments $CliArgs)
}
catch {
    Write-Error "$script:ProductName：$($_.Exception.Message)"
    exit 1
}
