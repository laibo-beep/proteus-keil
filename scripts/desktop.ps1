#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('List', 'Capture', 'Run')][string]$Mode,
    [ValidateRange(1, 2147483647)][int]$ProcessId,
    [string]$OutputPath,
    [string]$SnapshotPath,
    [string]$ActionsPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'This tool requires a Windows desktop.' }

Add-Type -AssemblyName System.Windows.Forms
if (-not ('ProteusKeilDesktop' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class ProteusKeilDesktop {
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    private struct Point {
        public int X, Y;
        public Point(int x, int y) { X = x; Y = y; }
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Input { public uint Type; public InputData Data; }

    [StructLayout(LayoutKind.Explicit)]
    private struct InputData {
        [FieldOffset(0)] public MouseInput Mouse;
        [FieldOffset(0)] public KeyboardInput Keyboard;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MouseInput {
        public int X, Y, Data;
        public uint Flags, Time;
        public UIntPtr ExtraInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct KeyboardInput {
        public ushort VirtualKey, ScanCode;
        public uint Flags, Time;
        public UIntPtr ExtraInfo;
    }

    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] public static extern IntPtr GetLastActivePopup(IntPtr window);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr window, int command);
    [DllImport("user32.dll")] static extern bool AttachThreadInput(uint caller, uint other, bool attach);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr window, StringBuilder title, int count);
    [DllImport("user32.dll", SetLastError = true)] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll", SetLastError = true)] static extern bool GetWindowRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr window);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr window, uint attribute, out Rect rect, int size);
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(Point point);
    [DllImport("user32.dll", SetLastError = true)] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint count, Input[] inputs, int size);

    public static uint Owner(IntPtr window) {
        uint id;
        GetWindowThreadProcessId(window, out id);
        return id;
    }

    public static void ActivateFromForegroundQueue(IntPtr target) {
        uint ignored;
        uint foregroundThread = GetWindowThreadProcessId(GetForegroundWindow(), out ignored);
        uint caller = GetCurrentThreadId();
        if (foregroundThread == 0 || caller == foregroundThread) return;
        if (!AttachThreadInput(caller, foregroundThread, true)) return;
        try { SetForegroundWindow(target); }
        finally { AttachThreadInput(caller, foregroundThread, false); }
    }

    public static uint OwnerAt(int x, int y) {
        return Owner(WindowFromPoint(new Point(x, y)));
    }

    public static string Title(IntPtr window) {
        var title = new StringBuilder(1024);
        GetWindowText(window, title, title.Capacity);
        return title.ToString();
    }

    public static Rect Bounds(IntPtr window) {
        Rect rect;
        const uint extendedFrameBounds = 9;
        if (DwmGetWindowAttribute(window, extendedFrameBounds, out rect, Marshal.SizeOf(typeof(Rect))) == 0 &&
            rect.Right > rect.Left && rect.Bottom > rect.Top)
            return rect;
        if (!GetWindowRect(window, out rect))
            throw new InvalidOperationException("GetWindowRect failed: " + Marshal.GetLastWin32Error());
        return rect;
    }

    public static bool IsDrawable(IntPtr window) {
        if (!IsWindowVisible(window) || IsIconic(window)) return false;
        Rect rect = Bounds(window);
        return rect.Right > rect.Left && rect.Bottom > rect.Top;
    }

    public static void Move(int x, int y) {
        if (!SetCursorPos(x, y))
            throw new InvalidOperationException("SetCursorPos failed: " + Marshal.GetLastWin32Error());
    }

    public static void Mouse(uint flags, int data) {
        var input = new Input();
        input.Data.Mouse.Flags = flags;
        input.Data.Mouse.Data = data;
        Send(new[] { input });
    }

    public static void Chord(ushort[] keys) {
        var inputs = new Input[keys.Length * 2];
        for (int i = 0; i < keys.Length; i++) {
            uint extended = IsExtendedKey(keys[i]) ? 1u : 0u;
            inputs[i] = Key(keys[i], 0, extended);
            inputs[inputs.Length - i - 1] = Key(keys[i], 0, extended | 2u);
        }
        Send(inputs);
    }

    private static bool IsExtendedKey(ushort key) {
        return (key >= 0x21 && key <= 0x2e && key != 0x29 && key != 0x2a && key != 0x2b && key != 0x2c)
            || key == 0x6f || key == 0xa3 || key == 0xa5;
    }

    public static void TypeText(string text) {
        string normalized = text.Replace("\r\n", "\n").Replace('\r', '\n');
        var inputs = new Input[normalized.Length * 2];
        for (int i = 0; i < normalized.Length; i++) {
            char c = normalized[i];
            ushort key = c == '\n' ? (ushort)0x0d : c == '\t' ? (ushort)0x09 : (ushort)0;
            uint flags = key == 0 ? 4u : 0u;
            ushort scan = key == 0 ? c : (ushort)0;
            inputs[2 * i] = Key(key, scan, flags);
            inputs[2 * i + 1] = Key(key, scan, flags | 2u);
        }
        if (inputs.Length != 0) Send(inputs);
    }

    private static Input Key(ushort virtualKey, ushort scanCode, uint flags) {
        var input = new Input();
        input.Type = 1;
        input.Data.Keyboard.VirtualKey = virtualKey;
        input.Data.Keyboard.ScanCode = scanCode;
        input.Data.Keyboard.Flags = flags;
        return input;
    }

    private static void Send(Input[] inputs) {
        uint sent = SendInput((uint)inputs.Length, inputs, Marshal.SizeOf(typeof(Input)));
        if (sent != inputs.Length)
            throw new InvalidOperationException("Windows accepted " + sent + " of " + inputs.Length
                + " input events. Check the interactive session and application elevation.");
    }
}
'@ | Out-Null
}

function Get-WindowSnapshot {
    param([IntPtr]$Window)

    $owner = [ProteusKeilDesktop]::Owner($Window)
    if (-not $owner -or [ProteusKeilDesktop]::IsIconic($Window)) {
        throw 'The target window is unavailable or minimized.'
    }
    $process = Get-Process -Id $owner
    $bounds = [ProteusKeilDesktop]::Bounds($Window)
    $virtualScreen = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $left = [Math]::Max($bounds.Left, $virtualScreen.Left)
    $top = [Math]::Max($bounds.Top, $virtualScreen.Top)
    $right = [Math]::Min($bounds.Right, $virtualScreen.Right)
    $bottom = [Math]::Min($bounds.Bottom, $virtualScreen.Bottom)
    if ($right -le $left -or $bottom -le $top) { throw 'The window is outside the visible desktop.' }

    return [pscustomobject]@{
        processId = [int]$owner
        processStartTicks = $process.StartTime.ToUniversalTime().Ticks
        handle = $Window.ToInt64()
        title = [ProteusKeilDesktop]::Title($Window)
        dpi = [ProteusKeilDesktop]::GetDpiForWindow($Window)
        left = $left
        top = $top
        width = $right - $left
        height = $bottom - $top
    }
}

function Get-TargetForeground {
    param([int]$OwnerId)

    $window = [ProteusKeilDesktop]::GetForegroundWindow()
    if ([ProteusKeilDesktop]::Owner($window) -eq $OwnerId -and [ProteusKeilDesktop]::IsDrawable($window)) {
        return $window
    }
    return [IntPtr]::Zero
}

function Assert-SameWindow {
    param($Snapshot)

    $window = [ProteusKeilDesktop]::GetForegroundWindow()
    if ($window.ToInt64() -ne $Snapshot.handle) { throw 'Foreground window changed. Capture it again before running more actions.' }
    $current = Get-WindowSnapshot $window
    foreach ($field in 'processId', 'processStartTicks', 'title', 'dpi', 'left', 'top', 'width', 'height') {
        if ($current.$field -cne $Snapshot.$field) {
            throw "Window $field changed. Capture it again before running more actions."
        }
    }
}

function Move-WithinWindow {
    param([int]$X, [int]$Y, $Snapshot)

    $screenX = [int]$Snapshot.left + $X
    $screenY = [int]$Snapshot.top + $Y
    if ([ProteusKeilDesktop]::OwnerAt($screenX, $screenY) -ne $Snapshot.processId) {
        throw "Point ($X, $Y) is covered by another window or off screen. Capture the target again."
    }
    [ProteusKeilDesktop]::Move($screenX, $screenY)
}

function Get-KeyCodes {
    param([string[]]$KeyNames)

    if (-not $KeyNames.Count) { throw 'A keys action needs at least one key.' }
    foreach ($name in $KeyNames) {
        switch -Regex ($name) {
            '^[0-9]$' { $name = "D$name"; break }
            '^ctrl$' { $name = 'ControlKey'; break }
            '^alt$' { $name = 'Menu'; break }
            '^shift$' { $name = 'ShiftKey'; break }
            '^esc$' { $name = 'Escape'; break }
        }
        if (-not ($name -match '^[A-Za-z][A-Za-z0-9]*$') -or
            [Enum]::GetNames([System.Windows.Forms.Keys]) -notcontains $name) {
            throw "Unknown key '$name'. Use a named virtual key such as Enter or F7."
        }
        $code = [int][Enum]::Parse([System.Windows.Forms.Keys], $name, $true)
        if ($code -lt 1 -or $code -gt 254) { throw "Use a single virtual key name instead of '$name'." }
        [ushort]$code
    }
}

if ($Mode -eq 'List') {
    $foreground = [ProteusKeilDesktop]::GetForegroundWindow()
    $session = (Get-Process -Id $PID).SessionId
    $windows = @(Get-Process | Where-Object {
        $_.SessionId -eq $session -and $_.MainWindowHandle -ne [IntPtr]::Zero -and
        (-not $ProcessId -or $_.Id -eq $ProcessId)
    } | Select-Object @{n='processId';e={$_.Id}}, @{n='name';e={$_.ProcessName}},
        @{n='handle';e={$_.MainWindowHandle.ToInt64()}}, @{n='title';e={$_.MainWindowTitle}},
        @{n='foreground';e={$_.Id -eq [ProteusKeilDesktop]::Owner($foreground)}})
    ConvertTo-Json -InputObject $windows
    return
}

Add-Type -AssemblyName System.Drawing
$oldDpi = [ProteusKeilDesktop]::SetThreadDpiAwarenessContext([IntPtr](-4))
if ($oldDpi -eq [IntPtr]::Zero) { throw 'Cannot set per-monitor DPI awareness.' }

try {
    if ($Mode -eq 'Capture') {
        if (-not $ProcessId -or -not $OutputPath) { throw 'Capture requires -ProcessId and -OutputPath.' }
        $target = Get-Process -Id $ProcessId
        if ($target.SessionId -ne (Get-Process -Id $PID).SessionId -or $target.MainWindowHandle -eq [IntPtr]::Zero) {
            throw 'The process has no available window in this desktop session.'
        }
        $window = Get-TargetForeground $ProcessId
        if ($window -eq [IntPtr]::Zero) {
            if ([ProteusKeilDesktop]::IsIconic($target.MainWindowHandle)) {
                [void][ProteusKeilDesktop]::ShowWindowAsync($target.MainWindowHandle, 9)
            }
            $popup = [ProteusKeilDesktop]::GetLastActivePopup($target.MainWindowHandle)
            if (-not [ProteusKeilDesktop]::IsDrawable($popup)) { $popup = $target.MainWindowHandle }
            [void][ProteusKeilDesktop]::SetForegroundWindow($popup)
            Start-Sleep -Milliseconds 150
            $window = Get-TargetForeground $ProcessId
            if ($window -eq [IntPtr]::Zero) {
                try {
                    $shell = New-Object -ComObject WScript.Shell
                    try { [void]$shell.AppActivate($ProcessId) }
                    finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell) }
                }
                catch { Write-Verbose "AppActivate unavailable: $($_.Exception.Message)" }
                Start-Sleep -Milliseconds 150
                $window = Get-TargetForeground $ProcessId
            }
            if ($window -eq [IntPtr]::Zero) {
                [ProteusKeilDesktop]::ActivateFromForegroundQueue($popup)
                Start-Sleep -Milliseconds 150
                $window = Get-TargetForeground $ProcessId
            }
            if ($window -eq [IntPtr]::Zero) {
                [void][ProteusKeilDesktop]::SetForegroundWindow($target.MainWindowHandle)
                Start-Sleep -Milliseconds 150
                $window = Get-TargetForeground $ProcessId
            }
        }
        if ($window -eq [IntPtr]::Zero) {
            throw 'Windows did not activate the selected app. Bring it to the foreground and retry Capture.'
        }

        $snapshot = Get-WindowSnapshot $window
        $png = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
        if (-not $SnapshotPath) { $SnapshotPath = "$OutputPath.json" }
        $json = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SnapshotPath)
        if ($png -eq $json) { throw 'The PNG and JSON sidecar must have distinct paths.' }
        $bitmap = New-Object System.Drawing.Bitmap($snapshot.width, $snapshot.height)
        try {
            $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
            try { $graphics.CopyFromScreen($snapshot.left, $snapshot.top, 0, 0, $bitmap.Size) }
            finally { $graphics.Dispose() }
            Assert-SameWindow $snapshot
            $bitmap.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
        }
        finally { $bitmap.Dispose() }
        $snapshot | Add-Member -NotePropertyName image -NotePropertyValue $png
        $snapshot | Add-Member -NotePropertyName snapshot -NotePropertyValue $json
        $encoded = $snapshot | ConvertTo-Json
        [IO.File]::WriteAllText($json, $encoded, [Text.UTF8Encoding]::new($false))
        $encoded
        return
    }

    if (-not $SnapshotPath -or -not $ActionsPath) { throw 'Run requires -SnapshotPath and -ActionsPath.' }
    $snapshot = Get-Content -LiteralPath $SnapshotPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($ProcessId -and $ProcessId -ne $snapshot.processId) { throw 'The snapshot belongs to a different process.' }
    $actionsJson = (Get-Content -LiteralPath $ActionsPath -Raw -Encoding UTF8).TrimStart()
    if (-not $actionsJson.StartsWith('[')) { throw 'Actions must be a JSON array.' }
    $actions = @($actionsJson | ConvertFrom-Json)
    if (-not $actions.Count) { throw 'Provide at least one action.' }
    if ($null -in $actions) { throw 'Actions cannot contain null.' }
    $mouseActions = 'click', 'doubleClick', 'move', 'drag', 'scroll'
    foreach ($action in $actions) {
        if ($action.type -in $mouseActions) {
            $points = @(@{ x = $action.x; y = $action.y })
            if ($action.type -eq 'drag') { $points += @{ x = $action.toX; y = $action.toY } }
            foreach ($point in $points) {
                if (($point.x -isnot [int] -and $point.x -isnot [long]) -or
                    ($point.y -isnot [int] -and $point.y -isnot [long]) -or
                    $point.x -lt 0 -or $point.x -ge $snapshot.width -or
                    $point.y -lt 0 -or $point.y -ge $snapshot.height) { throw 'A point is outside the captured image or is not an integer.' }
            }
            if ($action.PSObject.Properties['button'] -and $action.button -notin 'left', 'right', 'middle') {
                throw "Unknown mouse button '$($action.button)'."
            }
            if ($action.type -eq 'scroll' -and $action.delta -isnot [int] -and $action.delta -isnot [long]) {
                throw 'Scroll delta must be an integer.'
            }
        }
        else {
            switch ($action.type) {
                'keys' { $null = Get-KeyCodes $action.keys }
                'text' { if ($action.text -isnot [string]) { throw 'Text must be a JSON string.' } }
                'wait' {
                    if (($action.ms -isnot [int] -and $action.ms -isnot [long]) -or $action.ms -lt 0 -or $action.ms -gt 10000) {
                        throw 'Wait must be an integer between 0 and 10000 milliseconds.'
                    }
                }
                default { throw "Unknown action '$($action.type)'." }
            }
        }
    }

    $buttons = @{ left = 2, 4; right = 8, 16; middle = 32, 64 }
    $completed = 0
    foreach ($action in $actions) {
        try {
            Assert-SameWindow $snapshot
            if ($action.type -in $mouseActions) { Move-WithinWindow $action.x $action.y $snapshot }
            $button = $buttons.left
            if ($action.PSObject.Properties['button']) { $button = $buttons[$action.button] }
            switch ($action.type) {
                'click' {
                    [ProteusKeilDesktop]::Mouse($button[0], 0)
                    [ProteusKeilDesktop]::Mouse($button[1], 0)
                }
                'doubleClick' {
                    for ($i = 0; $i -lt 2; $i++) {
                        Assert-SameWindow $snapshot
                        [ProteusKeilDesktop]::Mouse($button[0], 0)
                        [ProteusKeilDesktop]::Mouse($button[1], 0)
                        if ($i -eq 0) { Start-Sleep -Milliseconds 90 }
                    }
                }
                'drag' {
                    [ProteusKeilDesktop]::Mouse($button[0], 0)
                    try {
                        Start-Sleep -Milliseconds 80
                        Assert-SameWindow $snapshot
                        Move-WithinWindow $action.toX $action.toY $snapshot
                        Start-Sleep -Milliseconds 100
                    }
                    finally { [ProteusKeilDesktop]::Mouse($button[1], 0) }
                }
                'scroll' { [ProteusKeilDesktop]::Mouse(0x800, $action.delta) }
                'keys' { [ProteusKeilDesktop]::Chord([ushort[]]@(Get-KeyCodes $action.keys)) }
                'text' { [ProteusKeilDesktop]::TypeText($action.text) }
                'wait' { Start-Sleep -Milliseconds $action.ms }
            }
            $completed++
            Start-Sleep -Milliseconds 120
        }
        catch { throw "Action $($completed + 1) ($($action.type)) stopped after $completed completed actions. $($_.Exception.Message)" }
    }
    [pscustomobject]@{ processId = $snapshot.processId; completed = $completed } | ConvertTo-Json
}
finally { [void][ProteusKeilDesktop]::SetThreadDpiAwarenessContext($oldDpi) }
