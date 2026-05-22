param(
    [Parameter()][int]$port,
    [Parameter()][string]$pluginUUID,
    [Parameter()][string]$registerEvent,
    [Parameter()][string]$info
)

$ErrorActionPreference = 'Continue'
$script:LogFile = Join-Path $PSScriptRoot 'plugin.log'
$script:Debug   = $false

# --------------------------------------------------------------------------
# Logging
# --------------------------------------------------------------------------
function Write-Log {
    param([string]$Message, [switch]$Verbose)
    if ($Verbose -and -not $script:Debug) { return }
    $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff')
    try { Add-Content -Path $script:LogFile -Value "$ts  $Message" -Encoding utf8 } catch { }
}

try {
    if ((Test-Path $script:LogFile) -and ((Get-Item $script:LogFile).Length -gt 200000)) {
        Remove-Item $script:LogFile -Force
    }
} catch { }

Write-Log "=== Plugin starting (v3) ==="
Write-Log "Port=$port UUID=$pluginUUID Event=$registerEvent"

if (-not $port -or -not $pluginUUID -or -not $registerEvent) {
    Write-Log "ERROR: arguments manquants"
    exit 1
}

# --------------------------------------------------------------------------
# P/Invoke : SendInput + foreground window title
# --------------------------------------------------------------------------
$signature = @"
using System;
using System.Runtime.InteropServices;
using System.Text;

public class Win32 {
    [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT {
        public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo;
    }
    [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT {
        public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo;
    }
    [StructLayout(LayoutKind.Sequential)] public struct HARDWAREINPUT {
        public uint uMsg; public ushort wParamL; public ushort wParamH;
    }
    [StructLayout(LayoutKind.Explicit)] public struct INPUTUNION {
        [FieldOffset(0)] public MOUSEINPUT mi;
        [FieldOffset(0)] public KEYBDINPUT ki;
        [FieldOffset(0)] public HARDWAREINPUT hi;
    }
    [StructLayout(LayoutKind.Sequential)] public struct INPUT {
        public uint type; public INPUTUNION u;
    }

    [DllImport("user32.dll", SetLastError = true)]
    public static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);

    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);

    public const ushort VK_CONTROL = 0x11;
    public const ushort VK_MENU    = 0x12; // Alt
    public const ushort VK_SHIFT   = 0x10;
    public const uint INPUT_KEYBOARD        = 1;
    public const uint KEYEVENTF_KEYUP       = 0x0002;
    public const uint KEYEVENTF_EXTENDEDKEY = 0x0001;

    private static bool IsExtended(ushort vk) {
        // Flèches, PageUp/Dn, Home/End, Insert/Delete : flag EXTENDED requis.
        return (vk == 0x25 || vk == 0x26 || vk == 0x27 || vk == 0x28 ||
                vk == 0x21 || vk == 0x22 || vk == 0x23 || vk == 0x24 ||
                vk == 0x2D || vk == 0x2E);
    }

    private static INPUT MakeKey(ushort vk, bool up) {
        INPUT i = new INPUT();
        i.type = INPUT_KEYBOARD;
        i.u.ki.wVk = vk;
        uint flags = up ? KEYEVENTF_KEYUP : 0u;
        if (IsExtended(vk)) flags |= KEYEVENTF_EXTENDEDKEY;
        i.u.ki.dwFlags = flags;
        return i;
    }

    public static void TapKey(ushort vk, bool ctrl, bool alt, bool shift) {
        var list = new System.Collections.Generic.List<INPUT>();
        if (ctrl)  list.Add(MakeKey(VK_CONTROL, false));
        if (alt)   list.Add(MakeKey(VK_MENU,    false));
        if (shift) list.Add(MakeKey(VK_SHIFT,   false));
        list.Add(MakeKey(vk, false));
        list.Add(MakeKey(vk, true));
        if (shift) list.Add(MakeKey(VK_SHIFT,   true));
        if (alt)   list.Add(MakeKey(VK_MENU,    true));
        if (ctrl)  list.Add(MakeKey(VK_CONTROL, true));
        var arr = list.ToArray();
        SendInput((uint)arr.Length, arr, Marshal.SizeOf(typeof(INPUT)));
    }

    public static string GetForegroundTitle() {
        IntPtr h = GetForegroundWindow();
        if (h == IntPtr.Zero) return "";
        StringBuilder sb = new StringBuilder(512);
        GetWindowText(h, sb, sb.Capacity);
        return sb.ToString();
    }
}
"@

try {
    Add-Type -TypeDefinition $signature -ErrorAction Stop
    Write-Log "P/Invoke OK"
} catch {
    Write-Log "ERROR Add-Type: $_"
    exit 1
}

# --------------------------------------------------------------------------
# Modèle de réglages
# --------------------------------------------------------------------------
function New-DefaultSettings {
    return @{
        # Rotation
        keyCw       = 0x28   # ↓
        keyCcw      = 0x26   # ↑
        rotCtrl     = $false
        rotAlt      = $false
        rotShift    = $false
        curve       = 1.0   # exposant de la courbe puissance : appuis = ticks^curve
        delayMs     = 0
        maxPresses  = 30
        # Appui sur le cadran
        pushKey     = 0      # 0 = aucune
        pushCtrl    = $false
        pushAlt     = $false
        pushShift   = $false
        # Tap sur la zone tactile
        tapKey      = 0
        tapCtrl     = $false
        tapAlt      = $false
        tapShift    = $false
        # Affichage et filtre
        title       = ""
        appFilter   = ""
    }
}

function ConvertTo-Settings {
    param($payload)
    $s = New-DefaultSettings
    if ($null -eq $payload) { return $s }
    $intKeys  = 'keyCw','keyCcw','delayMs','maxPresses','pushKey','tapKey'
    $boolKeys = 'rotCtrl','rotAlt','rotShift','pushCtrl','pushAlt','pushShift','tapCtrl','tapAlt','tapShift'
    $strKeys  = 'title','appFilter'
    foreach ($k in $intKeys) {
        $v = $payload.$k
        if ($null -ne $v) { try { $s[$k] = [int]$v } catch { } }
    }
    foreach ($k in $boolKeys) {
        $v = $payload.$k
        if ($null -ne $v) { $s[$k] = [bool]$v }
    }
    foreach ($k in $strKeys) {
        $v = $payload.$k
        if ($null -ne $v) { $s[$k] = [string]$v }
    }
    if ($null -ne $payload.curve) { try { $s.curve = [double]$payload.curve } catch { } }
    return $s
}

$script:ContextSettings = @{}

function Get-ContextSettings {
    param([string]$Context)
    if (-not $Context -or -not $script:ContextSettings.ContainsKey($Context)) {
        return (New-DefaultSettings)
    }
    return $script:ContextSettings[$Context]
}

# --------------------------------------------------------------------------
# Émission de touches
# --------------------------------------------------------------------------
function Test-AppFilter {
    param([string]$Filter)
    if ([string]::IsNullOrWhiteSpace($Filter)) { return $true }
    $title = [Win32]::GetForegroundTitle()
    return $title -and ($title.IndexOf($Filter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
}

function Send-Keys {
    param(
        [uint16]$Vk,
        [int]$Count = 1,
        [bool]$Ctrl  = $false,
        [bool]$Alt   = $false,
        [bool]$Shift = $false,
        [int]$DelayMs = 0,
        [int]$MaxPresses = 15
    )
    if ($Vk -eq 0 -or $Count -le 0) { return }
    if ($Count -gt $MaxPresses) { $Count = $MaxPresses }
    for ($i = 0; $i -lt $Count; $i++) {
        [Win32]::TapKey($Vk, $Ctrl, $Alt, $Shift)
        if ($DelayMs -gt 0 -and $i -lt ($Count - 1)) {
            Start-Sleep -Milliseconds $DelayMs
        }
    }
}

# --------------------------------------------------------------------------
# WebSocket helpers
# --------------------------------------------------------------------------
function Send-Json {
    param(
        [System.Net.WebSockets.ClientWebSocket]$Socket,
        [hashtable]$Payload
    )
    $json    = $Payload | ConvertTo-Json -Compress -Depth 8
    $bytes   = [System.Text.Encoding]::UTF8.GetBytes($json)
    $segment = New-Object System.ArraySegment[byte] -ArgumentList @(,$bytes)
    $ct      = [System.Threading.CancellationToken]::None
    $Socket.SendAsync($segment, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $ct).GetAwaiter().GetResult()
}

function Receive-Message {
    param(
        [System.Net.WebSockets.ClientWebSocket]$Socket,
        [byte[]]$Buffer
    )
    $sb = New-Object System.Text.StringBuilder
    $ct = [System.Threading.CancellationToken]::None
    do {
        $segment = New-Object System.ArraySegment[byte] -ArgumentList @(,$Buffer)
        $result  = $Socket.ReceiveAsync($segment, $ct).GetAwaiter().GetResult()
        if ($result.MessageType -eq [System.Net.WebSockets.WebSocketMessageType]::Close) {
            return $null
        }
        [void]$sb.Append([System.Text.Encoding]::UTF8.GetString($Buffer, 0, $result.Count))
    } while (-not $result.EndOfMessage)
    return $sb.ToString()
}

function Send-Title {
    param(
        [System.Net.WebSockets.ClientWebSocket]$Socket,
        [string]$Context,
        [string]$Title
    )
    if (-not $Context) { return }
    try {
        Send-Json -Socket $Socket -Payload @{
            event   = 'setTitle'
            context = $Context
            payload = @{
                title  = if ($Title) { $Title } else { '' }
                target = 0
            }
        }
    } catch {
        Write-Log "ERROR setTitle : $_"
    }
}

# --------------------------------------------------------------------------
# Dispatch
# --------------------------------------------------------------------------
function Invoke-StreamDeckEvent {
    param($msg, $Socket)
    $evt     = $msg.event
    $context = $msg.context

    switch ($evt) {
        'dialRotate' {
            $ticks = [int]$msg.payload.ticks
            if ($ticks -eq 0) { return }
            $cfg = Get-ContextSettings -Context $context
            if (-not (Test-AppFilter -Filter $cfg.appFilter)) {
                Write-Log "Filtre app : ignoré (front='$([Win32]::GetForegroundTitle())')" -Verbose
                return
            }
            $absT    = [Math]::Abs($ticks)
            $presses = [int]([Math]::Max(1, [Math]::Round([Math]::Pow($absT, $cfg.curve))))
            if ($ticks -gt 0) {
                Send-Keys -Vk $cfg.keyCw -Count $presses -Ctrl $cfg.rotCtrl -Alt $cfg.rotAlt -Shift $cfg.rotShift -DelayMs $cfg.delayMs -MaxPresses $cfg.maxPresses
                Write-Log ("dialRotate +{0}  =>  {1} x CW  (VK 0x{2:X2}{3})" -f $ticks, $presses, $cfg.keyCw, (Mod-Tag $cfg.rotCtrl $cfg.rotAlt $cfg.rotShift))
            } else {
                Send-Keys -Vk $cfg.keyCcw -Count $presses -Ctrl $cfg.rotCtrl -Alt $cfg.rotAlt -Shift $cfg.rotShift -DelayMs $cfg.delayMs -MaxPresses $cfg.maxPresses
                Write-Log ("dialRotate {0}  =>  {1} x CCW (VK 0x{2:X2}{3})" -f $ticks, $presses, $cfg.keyCcw, (Mod-Tag $cfg.rotCtrl $cfg.rotAlt $cfg.rotShift))
            }
        }

        'dialDown' {
            $cfg = Get-ContextSettings -Context $context
            if ($cfg.pushKey -ne 0 -and (Test-AppFilter -Filter $cfg.appFilter)) {
                Send-Keys -Vk $cfg.pushKey -Count 1 -Ctrl $cfg.pushCtrl -Alt $cfg.pushAlt -Shift $cfg.pushShift
                Write-Log ("dialDown => VK 0x{0:X2}{1}" -f $cfg.pushKey, (Mod-Tag $cfg.pushCtrl $cfg.pushAlt $cfg.pushShift))
            }
        }

        'touchTap' {
            $cfg = Get-ContextSettings -Context $context
            if ($cfg.tapKey -ne 0 -and (Test-AppFilter -Filter $cfg.appFilter)) {
                Send-Keys -Vk $cfg.tapKey -Count 1 -Ctrl $cfg.tapCtrl -Alt $cfg.tapAlt -Shift $cfg.tapShift
                Write-Log ("touchTap => VK 0x{0:X2}{1}" -f $cfg.tapKey, (Mod-Tag $cfg.tapCtrl $cfg.tapAlt $cfg.tapShift))
            }
        }

        'willAppear' {
            $cfg = ConvertTo-Settings -payload $msg.payload.settings
            $script:ContextSettings[$context] = $cfg
            Send-Title -Socket $Socket -Context $context -Title $cfg.title
            Write-Log "willAppear $context"
        }

        'didReceiveSettings' {
            $cfg = ConvertTo-Settings -payload $msg.payload.settings
            $script:ContextSettings[$context] = $cfg
            Send-Title -Socket $Socket -Context $context -Title $cfg.title
            Write-Log "didReceiveSettings $context"
        }

        'willDisappear' {
            $script:ContextSettings.Remove($context) | Out-Null
            Write-Log "willDisappear $context"
        }

        'dialUp'          { }
        'systemDidWakeUp' { Write-Log "systemDidWakeUp" }
        default           { Write-Log "ignoré : $evt" -Verbose }
    }
}

function Mod-Tag {
    param([bool]$c, [bool]$a, [bool]$s)
    $parts = @()
    if ($c) { $parts += 'Ctrl' }
    if ($a) { $parts += 'Alt'  }
    if ($s) { $parts += 'Shift' }
    if ($parts.Count -eq 0) { return '' }
    return ' +' + ($parts -join '+')
}

# --------------------------------------------------------------------------
# Boucle principale (avec une re-tentative)
# --------------------------------------------------------------------------
function Start-PluginLoop {
    param([int]$Port, [string]$PluginUUID, [string]$RegisterEvent)

    $uri = New-Object System.Uri("ws://127.0.0.1:$Port")
    $ws  = New-Object System.Net.WebSockets.ClientWebSocket
    $ct  = [System.Threading.CancellationToken]::None

    try {
        $ws.ConnectAsync($uri, $ct).GetAwaiter().GetResult()
    } catch {
        Write-Log "ERROR connexion : $_"
        return $false
    }
    Write-Log "WebSocket connecté"

    try {
        Send-Json -Socket $ws -Payload @{ event = $RegisterEvent; uuid = $PluginUUID }
    } catch {
        Write-Log "ERROR register : $_"
        return $false
    }

    $buffer = New-Object byte[] 8192
    while ($ws.State -eq [System.Net.WebSockets.WebSocketState]::Open) {
        try {
            $raw = Receive-Message -Socket $ws -Buffer $buffer
        } catch {
            Write-Log "ERROR réception : $_"
            break
        }
        if ($null -eq $raw) { Write-Log "fermé par serveur"; break }
        if ($raw.Length -eq 0) { continue }

        try { $msg = $raw | ConvertFrom-Json }
        catch { Write-Log "JSON invalide : $raw"; continue }

        try { Invoke-StreamDeckEvent -msg $msg -Socket $ws }
        catch { Write-Log "ERROR dispatch : $_ (event=$($msg.event))" }
    }

    try {
        if ($ws.State -eq [System.Net.WebSockets.WebSocketState]::Open) {
            $ws.CloseAsync([System.Net.WebSockets.WebSocketCloseStatus]::NormalClosure, "", $ct).GetAwaiter().GetResult()
        }
    } catch { }
    return $true
}

$attempts = 0
while ($attempts -lt 2) {
    $attempts++
    Start-PluginLoop -Port $port -PluginUUID $pluginUUID -RegisterEvent $registerEvent | Out-Null
    if ($attempts -lt 2) {
        Write-Log "Re-tentative dans 1 s"
        Start-Sleep -Seconds 1
    }
}

Write-Log "=== Plugin exit ==="
