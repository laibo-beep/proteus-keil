#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [ValidateSet('Detect', 'Inspect', 'NewProject', 'EnableHex', 'Open', 'Build', 'Rebuild')]
    [string]$Action,
    [string]$Project,
    [string]$Target,
    [string]$UvExe,
    [string]$Device,
    [string]$ImportXml,
    [string]$LogPath,
    [string]$ExpectedFirmware,
    [ValidateRange(1, 7200)]
    [int]$TimeoutSeconds = 300
)

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Keil uVision 5 requires Windows.' }

function Get-LocalPath([string]$Path) {
    $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}

function Find-UVision([string]$Override) {
    if ($Override) {
        $candidate = Get-Item -LiteralPath (Get-LocalPath $Override)
        if ($candidate.PSIsContainer -or $candidate.Name -notmatch '^UV[45]\.exe$' -or
            $candidate.VersionInfo.FileMajorPart -ne 5) {
            throw "Expected a uVision 5 executable at '$Override'."
        }
        return $candidate
    }

    $candidates = @(
        Get-Command UV4.exe, UV5.exe -CommandType Application -ErrorAction SilentlyContinue |
            ForEach-Object Source

        $uninstallPaths = @(
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        )
        foreach ($entry in (Get-ItemProperty -Path $uninstallPaths -ErrorAction SilentlyContinue)) {
            if ($entry.DisplayName -notmatch 'Keil|MDK|Vision') { continue }
            if ($entry.DisplayIcon -match '(?i)^\s*"?(.*?\.exe)"?(?:,\s*-?\d+)?\s*$') {
                [Environment]::ExpandEnvironmentVariables($Matches[1])
            }
            if ($entry.InstallLocation) {
                Join-Path $entry.InstallLocation.Trim('"') 'UV4\UV4.exe'
            }
        }

        try {
            $shell = New-Object -ComObject WScript.Shell
            foreach ($menu in @($env:APPDATA, $env:ProgramData)) {
                if (!$menu) { continue }
                $programs = Join-Path $menu 'Microsoft\Windows\Start Menu\Programs'
                Get-ChildItem -LiteralPath $programs -Filter '*Vision*.lnk' -Recurse -ErrorAction SilentlyContinue |
                    ForEach-Object { $shell.CreateShortcut($_.FullName).TargetPath }
            }
        } catch {
            Write-Verbose "Start menu shortcuts could not be read: $($_.Exception.Message)"
        }

        foreach ($base in @("$env:SystemDrive\", $env:ProgramFiles, ${env:ProgramFiles(x86)})) {
            if (!$base) { continue }
            Join-Path $base 'Keil_v5\UV4\UV4.exe'
            Join-Path $base 'Keil\UV4\UV4.exe'
        }
    )
    foreach ($path in ($candidates | Where-Object { $_ } | Select-Object -Unique)) {
        $candidate = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
        if ($candidate -and !$candidate.PSIsContainer -and $candidate.Name -match '^UV[45]\.exe$' -and
            $candidate.VersionInfo.FileMajorPart -eq 5) {
            return $candidate
        }
    }
    throw 'Keil uVision 5 was not found. Specify -UvExe or set KEIL_UVISION_EXE to the full UV4.exe path.'
}

function Read-Project([string]$Path) {
    $xml = New-Object System.Xml.XmlDocument
    $xml.PreserveWhitespace = $true
    $settings = New-Object System.Xml.XmlReaderSettings
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $reader = [System.Xml.XmlReader]::Create($Path, $settings)
    try { $xml.Load($reader) }
    finally { $reader.Dispose() }
    return ,$xml
}

function Select-ProjectTarget($Targets, [string]$Name) {
    if (!$Name -and $Targets.Count -eq 1) { return $Targets[0] }
    $selected = @($Targets | Where-Object { $Name -and $_.TargetName -eq $Name })
    if ($selected.Count -eq 1) { return $selected[0] }
    $names = ($Targets | ForEach-Object TargetName) -join ', '
    throw "Specify a matching -Target. Project targets: $names"
}

function Get-TargetDetails($Node) {
    $options = $Node.TargetOption.TargetCommonOption
    $groups = @(foreach ($group in $Node.SelectNodes('Groups/Group')) {
        [pscustomobject]@{
            Name = [string]$group.GroupName
            Sources = @($group.SelectNodes('Files/File/FilePath') | ForEach-Object InnerText)
        }
    })
    [pscustomobject]@{
        Name = [string]$Node.TargetName
        Device = [string]$options.Device
        Toolset = [string]$Node.ToolsetName
        CompilerVersion = [string]$Node.pCCUsed
        Pack = [string]$options.PackID
        OutputDirectory = [string]$options.OutputDirectory
        OutputName = [string]$options.OutputName
        CreateHexFile = ([string]$options.CreateHexFile -eq '1')
        Groups = $groups
    }
}

function Quote-ProcessArgument([string]$Value) {
    # Start-Process joins its arguments into one Windows command line.
    $escaped = $Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1'
    '"' + $escaped + '"'
}

function Invoke-UVision([string]$Executable, [string]$Directory, [string[]]$Arguments) {
    $process = Start-Process -FilePath $Executable -WorkingDirectory $Directory `
        -ArgumentList ($Arguments -join ' ') -PassThru -WindowStyle Hidden
    try {
        if (!$process.WaitForExit($TimeoutSeconds * 1000)) {
            if (!$process.HasExited) {
                & "$env:WINDIR\System32\taskkill.exe" /PID $process.Id /T /F 2>&1 | Out-Null
            }
            throw "uVision exceeded the $TimeoutSeconds-second timeout. Its command was stopped."
        }
        return $process.ExitCode
    } finally {
        $process.Dispose()
    }
}

function Get-FirmwareCandidates($Details, [string]$Directory, [string]$Expected) {
    if ($Expected) {
        if ([IO.Path]::IsPathRooted($Expected)) { return [IO.Path]::GetFullPath($Expected) }
        return [IO.Path]::GetFullPath((Join-Path $Directory $Expected))
    }
    if (!$Details.OutputName) { return }
    $folder = $Details.OutputDirectory
    if (!$folder) { $folder = '.' }
    if (![IO.Path]::IsPathRooted($folder)) { $folder = Join-Path $Directory $folder }
    $output = [IO.Path]::GetFullPath((Join-Path $folder $Details.OutputName))
    $known = @('.hex', '.axf', '.elf', '.omf', '.omf51', '.out', '.bin', '.abs')
    $stem = $output
    if ([IO.Path]::GetExtension($output) -in $known) { $stem = [IO.Path]::ChangeExtension($output, $null) }
    foreach ($extension in $known) { $stem + $extension }
    $output
}

function Get-NonemptyFile([string]$Path) {
    $artifact = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($artifact -and !$artifact.PSIsContainer -and $artifact.Length -gt 0) { return $artifact }
}

function Get-OperationLock([string]$Path) {
    $hasher = [Security.Cryptography.SHA256]::Create()
    try { $key = [BitConverter]::ToString($hasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($Path.ToUpperInvariant()))) }
    finally { $hasher.Dispose() }
    New-Object Threading.Mutex($false, "Local\Codex-UVision-$key")
}

function Enable-ProjectHex([string]$Path, $Targets, $Selected) {
    $setting = $Selected.SelectSingleNode('TargetOption/TargetCommonOption/CreateHexFile')
    if (!$setting) { throw 'The selected project target has no CreateHexFile XML element.' }
    if ($setting.InnerText.Trim() -eq '1') { return }

    # Treat each byte as one character so a one-digit edit preserves the original
    # BOM, line endings, and non-ASCII text. Some older uVision builds reject a new BOM.
    $bytes = [IO.File]::ReadAllBytes($Path)
    $byteEncoding = [Text.Encoding]::GetEncoding(28591)
    $content = $byteEncoding.GetString($bytes)
    $blocks = [regex]::Matches($content, '(?s)<Target(?:\s[^>]*)?>.*?</Target\s*>')
    if ($blocks.Count -ne $Targets.Count) {
        throw 'Project layout is unfamiliar. Enable Create HEX File in uVision Output options.'
    }
    $block = $blocks[[array]::IndexOf([object[]]$Targets, $Selected)]
    $fields = [regex]::Matches($block.Value, '<CreateHexFile>\s*(?<value>0)\s*</CreateHexFile\s*>')
    if ($fields.Count -ne 1) {
        throw 'Project HEX setting is unfamiliar. Enable Create HEX File in uVision Output options.'
    }
    $bytes[($block.Index + $fields[0].Groups['value'].Index)] = [byte][char]'1'
    $staging = Join-Path (Split-Path -Parent $Path) ([IO.Path]::GetRandomFileName())
    try {
        [IO.File]::WriteAllBytes($staging, $bytes)
        $check = Read-Project $staging
        $checkNodes = @($check.SelectNodes('/Project/Targets/Target'))
        $checkTarget = Select-ProjectTarget $checkNodes $Selected.TargetName
        if ($checkTarget.TargetOption.TargetCommonOption.CreateHexFile.Trim() -ne '1') {
            throw 'The selected target HEX setting was not changed.'
        }
        [IO.File]::Replace($staging, $Path, [NullString]::Value)
    } finally {
        if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging }
    }
}

function Run-Keil {
    if ($Action -eq 'Detect') {
        if (!$UvExe) { $UvExe = $env:KEIL_UVISION_EXE }
        $uv = Find-UVision $UvExe
        $installRoot = Split-Path -Parent $uv.DirectoryName
        $toolchains = @('ARM\ARMCC\bin\armcc.exe', 'ARM\bin\armcc.exe', 'ARM\ARMCLANG\bin\armclang.exe',
            'ARM\ARMCLANG\bin\armclang', 'C51\BIN\C51.exe')
        return [pscustomobject]@{
            Executable = $uv.FullName
            Version = $uv.VersionInfo.FileVersion
            CompilersInInstall = @($toolchains | ForEach-Object { Join-Path $installRoot $_ } |
                Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })
        }
    }

    if (!$Project) { throw '-Project is required for this action.' }
    $projectPath = Get-LocalPath $Project
    if ([IO.Path]::GetExtension($projectPath) -notin @('.uvprojx', '.uvproj')) {
        throw 'Specify a .uvprojx or .uvproj project file.'
    }
    $workingDirectory = Split-Path -Parent $projectPath
    if (!(Test-Path -LiteralPath $workingDirectory -PathType Container)) {
        throw "Project directory does not exist: $workingDirectory"
    }

    $mutex = Get-OperationLock $projectPath
    $ownsMutex = $false
    try {
        try { $ownsMutex = $mutex.WaitOne(0) }
        catch [Threading.AbandonedMutexException] { $ownsMutex = $true }
        if (!$ownsMutex) { throw "Another helper operation is running for $projectPath." }

        if ($Action -eq 'NewProject') {
            if (Test-Path -LiteralPath $projectPath) { throw "Project already exists: $projectPath" }
            if (!$Device -and !$ImportXml) { throw 'Supply -Device or -ImportXml when creating a project.' }
            if ($ImportXml) {
                $importPath = Get-LocalPath $ImportXml
                if (!(Test-Path -LiteralPath $importPath -PathType Leaf)) { throw "Import XML does not exist: $importPath" }
            }
        } else {
            if (!(Test-Path -LiteralPath $projectPath -PathType Leaf)) { throw "Project does not exist: $projectPath" }
            $xml = Read-Project $projectPath
            $nodes = @($xml.SelectNodes('/Project/Targets/Target'))
            if (!$nodes.Count) { throw "No project targets found in $projectPath." }
            if ($Target -or $Action -in @('EnableHex', 'Build', 'Rebuild')) {
                $selected = Select-ProjectTarget $nodes $Target
            }
        }

        if ($Action -eq 'Inspect') {
            if ($selected) { $nodes = @($selected) }
            return [pscustomobject]@{ Project = $projectPath; Targets = @($nodes | ForEach-Object { Get-TargetDetails $_ }) }
        }

        if ($Action -eq 'EnableHex') {
            Enable-ProjectHex $projectPath $nodes $selected
            return [pscustomobject]@{ Project = $projectPath; Target = $selected.TargetName; CreateHexFile = $true }
        }

        if (!$UvExe) { $UvExe = $env:KEIL_UVISION_EXE }
        $uv = Find-UVision $UvExe
        $projectArgument = Quote-ProcessArgument $projectPath
        if ($Action -eq 'Open') {
            $arguments = @($projectArgument)
            if ($selected) { $arguments += '-t' + (Quote-ProcessArgument $selected.TargetName) }
            $launched = Start-Process -FilePath $uv.FullName -WorkingDirectory $workingDirectory `
                -ArgumentList ($arguments -join ' ') -PassThru
            return [pscustomobject]@{ Project = $projectPath; ProcessId = $launched.Id }
        }

        if ($Action -eq 'NewProject') {
            $arguments = @($projectArgument)
            if ($ImportXml) { $arguments += '-i' + (Quote-ProcessArgument $importPath) }
            if ($Device) { $arguments += '-n' + (Quote-ProcessArgument $Device) }
            if ($Target) { $arguments += '-t' + (Quote-ProcessArgument $Target) }
            $code = Invoke-UVision $uv.FullName $workingDirectory ($arguments + '-j0')
            if ($code -ne 0 -or !(Test-Path -LiteralPath $projectPath -PathType Leaf)) {
                throw "uVision did not create the requested project (exit $code): $projectPath"
            }
            $xml = Read-Project $projectPath
            $created = Select-ProjectTarget @($xml.SelectNodes('/Project/Targets/Target')) $Target
            $details = Get-TargetDetails $created
            if ($Device -and $details.Device -ne $Device) {
                throw "uVision created device '$($details.Device)' while '$Device' was requested: $projectPath"
            }
            return [pscustomobject]@{ Project = $projectPath; ExitCode = $code; Target = $details }
        }

        $details = Get-TargetDetails $selected
        $paths = @(Get-FirmwareCandidates $details $workingDirectory $ExpectedFirmware | Select-Object -Unique)
        $prior = @{}
        foreach ($path in $paths) {
            $item = Get-NonemptyFile $path
            if ($item) { $prior[$path] = @($item.LastWriteTimeUtc.Ticks, $item.Length) }
        }
        if ($LogPath) { $log = Get-LocalPath $LogPath }
        else { $log = Join-Path ([IO.Path]::GetTempPath()) ('uvision-' + [guid]::NewGuid().ToString('N') + '.log') }
        # Reserve a fresh log so a prior run cannot supply this invocation's evidence.
        $reservation = [IO.File]::Open($log, [IO.FileMode]::CreateNew)
        $reservation.Dispose()

        $command = '-b'
        if ($Action -eq 'Rebuild') { $command = '-r' }
        $arguments = @($command, $projectArgument, ('-t' + (Quote-ProcessArgument $details.Name)),
            ('-o' + (Quote-ProcessArgument $log)), '-j0')
        try { $code = Invoke-UVision $uv.FullName $workingDirectory $arguments }
        catch { throw "$($_.Exception.Message) Build log: $log" }
        $hasLog = $null -ne (Get-NonemptyFile $log)
        $buildSucceeded = ($code -in @(0, 1)) -and $hasLog
        $summary = $null
        if ($hasLog) {
            $lines = [IO.File]::ReadAllLines($log, [Text.Encoding]::Default)
            if ($lines.Length) { $summary = $lines[$lines.Length - 1] }
        }

        $artifacts = @(if ($buildSucceeded) {
            foreach ($path in $paths) {
                $item = Get-NonemptyFile $path
                if (!$item) { continue }
                $previous = $prior[$path]
                [pscustomobject]@{
                    Path = $item.FullName
                    Bytes = $item.Length
                    Updated = (!$previous -or $item.LastWriteTimeUtc.Ticks -ne $previous[0] -or $item.Length -ne $previous[1])
                }
            }
        })
        $firmwareVerified = !$ExpectedFirmware -or ($artifacts.Count -eq 1 -and
            ($Action -eq 'Build' -or $artifacts[0].Updated))
        [pscustomobject]@{
            Project = $projectPath
            Target = $details.Name
            Device = $details.Device
            KeilExitCode = $code
            BuildSucceeded = $buildSucceeded
            Warnings = ($code -eq 1)
            Log = $log
            Summary = $summary
            Firmware = $artifacts
            ExpectedFirmware = $ExpectedFirmware
            ExpectedFirmwareVerified = $(if ($ExpectedFirmware) { $firmwareVerified })
        }
        if (!$buildSucceeded) { $script:exitStatus = 2 }
        elseif (!$firmwareVerified) { $script:exitStatus = 3 }
    } finally {
        if ($ownsMutex) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

$exitStatus = 0
try { Run-Keil | ConvertTo-Json -Depth 8 }
catch {
    Write-Error $_.Exception.Message -ErrorAction Continue
    $exitStatus = 1
}
exit $exitStatus
