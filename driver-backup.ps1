<#
.SYNOPSIS
    CLI Driver Backup - Ferramenta unificada (Modo Local e Remoto via Git) com Interface Gráfica Nativa.

.DESCRIPTION
    Realiza backup completo ou personalizado de drivers do Windows (com nomes de pasta legíveis)
    e restauração validada por info-backup.txt, em um único arquivo .ps1 adaptável ao tema Claro/Escuro.

.NOTES
    Idioma: Português do Brasil (PT-BR)
    Requisitos: Windows 10/11 e privilégios de Administrador.
#>

# ==============================================================================
# CONFIGURAÇÕES GLOBAIS E ASSEMBLIES
# ==============================================================================
$script:ToolName = "CLI Master Win"
$script:ToolVersion = "2.0.2"
$script:ThemeChoiceIndex = 0
$script:InitialTabIndex = 1
$script:RestartGui = $false

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

try {
    if (-not ([System.Management.Automation.PSTypeName]'Win32Helper').Type) {
        Add-Type @"
using System;
using System.Runtime.InteropServices;

public class Win32Helper {
    [DllImport("kernel32.dll")]
    public static extern IntPtr GetConsoleWindow();

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    public const int SW_HIDE = 0;
    public const int SW_SHOW = 5;
    public const int SW_MINIMIZE = 6;
    public const int DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
}
"@
    }
}
catch {}

# ==============================================================================
# FUNÇÕES DE AMBIENTE, TEMA E PRIVILÉGIOS
# ==============================================================================

function Get-ExecutionMode {
    if (-not [string]::IsNullOrWhiteSpace($PSCommandPath)) {
        return "Local"
    }
    return "Remoto (Git / Shell)"
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]$identity
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-WindowsDarkMode {
    try {
        $reg = Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" -Name "AppsUseLightTheme" -ErrorAction Stop
        return ($reg.AppsUseLightTheme -eq 0)
    }
    catch {
        return $true
    }
}

function Request-AdminElevation {
    $mode = Get-ExecutionMode
    if ($mode -eq "Local" -and (Test-Path -LiteralPath $PSCommandPath)) {
        $res = [System.Windows.Forms.MessageBox]::Show(
            "Privil$([char]0x00E9)gios de Administrador s$([char]0x00E3)o obrigat$([char]0x00F3)rios para gerenciar drivers do sistema.`n`nDeseja reiniciar a ferramenta como Administrador agora?",
            "$($script:ToolName) - Eleva$([char]0x00E7)$([char]0x00E3)o Necess$([char]0x00E1)ria",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        )
        if ($res -eq [System.Windows.Forms.DialogResult]::Yes) {
            try {
                $argList = "-NoProfile -ExecutionPolicy Bypass -STA -File `"$PSCommandPath`""
                Start-Process -FilePath "powershell.exe" -ArgumentList $argList -Verb RunAs
                exit 0
            }
            catch {
                [System.Windows.Forms.MessageBox]::Show(
                    "N$([char]0x00E3)o foi poss$([char]0x00ED)vel elevar automaticamente: $($_.Exception.Message)",
                    "Erro de Eleva$([char]0x00E7)$([char]0x00E3)o",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Error
                ) | Out-Null
            }
        }
    }
    else {
        [System.Windows.Forms.MessageBox]::Show(
            "Voc$([char]0x00EA) est$([char]0x00E1) executando em modo Remoto (Git / Shell) sem privil$([char]0x00E9)gios de Administrador.`n`nFeche este terminal, abra o PowerShell como Administrador e execute o comando novamente.",
            "$($script:ToolName) - Administrador Necess$([char]0x00E1)rio",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        ) | Out-Null
    }
}

function Get-SystemMetadata {
    $osInfo = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
    $csInfo = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    $biosInfo = Get-CimInstance -ClassName Win32_BIOS -ErrorAction SilentlyContinue

    $osCaption = if ($osInfo) { $osInfo.Caption.Trim() } else { [System.Environment]::OSVersion.VersionString }
    $osBuild = if ($osInfo) { $osInfo.BuildNumber } else { [System.Environment]::OSVersion.Version.Build }
    $arch = if ($osInfo) { $osInfo.OSArchitecture } else { $env:PROCESSOR_ARCHITECTURE }
    $hostname = $env:COMPUTERNAME
    $manufacturer = if ($csInfo -and $csInfo.Manufacturer) { $csInfo.Manufacturer.Trim() } else { "Desconhecido" }
    $model = if ($csInfo -and $csInfo.Model) { $csInfo.Model.Trim() } else { "Generico" }
    $serial = if ($biosInfo -and $biosInfo.SerialNumber) { $biosInfo.SerialNumber.Trim() } else { "N/D" }

    return [PSCustomObject]@{
        OSCaption    = $osCaption
        OSBuild      = $osBuild
        Architecture = $arch
        Hostname     = $hostname
        Manufacturer = $manufacturer
        Model        = $model
        SerialNumber = $serial
    }
}

function ConvertTo-SafeFileName {
    param([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) { return "Desconhecido" }
    $invalidChars = [System.IO.Path]::GetInvalidFileNameChars()
    $safe = $Name
    foreach ($ch in $invalidChars) {
        $safe = $safe.Replace($ch, '_')
    }
    $safe = ($safe -replace '\s+', '_').Trim('_')
    if ([string]::IsNullOrWhiteSpace($safe)) { return "Desconhecido" }
    return $safe
}

function Get-AvailableDrives {
    $sysDrive = $env:SystemDrive.TrimEnd('\')
    $disks = Get-CimInstance -ClassName Win32_LogicalDisk -ErrorAction SilentlyContinue |
    Where-Object { $_.DriveType -in @(2, 3) }

    $list = @()
    foreach ($d in $disks) {
        $freeGB = [math]::Round(($d.FreeSpace / 1GB), 1)
        $tipo = switch ($d.DriveType) {
            2 { "Remov$([char]0x00ED)vel/Pendrive" }
            3 { if ($d.DeviceID -eq $sysDrive) { "Sistema" } else { "Disco Local" } }
            default { "Outro" }
        }
        $volName = if ($d.VolumeName) { " [$($d.VolumeName)]" } else { "" }
        $list += [PSCustomObject]@{
            DriveID = $d.DeviceID
            Label   = "$($d.DeviceID)\ ($tipo$volName - $freeGB GB livres)"
            IsSys   = ($d.DeviceID -eq $sysDrive)
        }
    }
    return $list
}

function Resolve-DriverCategory {
    param([string]$ClassName)

    $catVideo = "V$([char]0x00ED)deo"
    $catAudio = "$([char]0x00C1)udio"

    switch -Regex ($ClassName) {
        '^Display$' { return $catVideo }
        '^Net' { return "Rede" }
        '^(MEDIA|AudioEndpoint)$' { return $catAudio }
        '^Bluetooth$' { return "Bluetooth" }
        default { return "Outros" }
    }
}

function Get-ThirdPartyDrivers {
    <#
    .SYNOPSIS
        Lista os drivers de terceiros instalados no sistema com categoria amigável.
    #>
    $results = @()
    try {
        $drivers = Get-WindowsDriver -Online -ErrorAction Stop
        foreach ($drv in $drivers) {
            $cat = Resolve-DriverCategory -ClassName $drv.ClassName
            $infName = [System.IO.Path]::GetFileName($drv.OriginalFileName)
            $infBase = [System.IO.Path]::GetFileNameWithoutExtension($drv.OriginalFileName)
            $ver = if ($drv.Version) { $drv.Version.ToString() } else { "N/D" }
            $prov = if ($drv.ProviderName) { $drv.ProviderName.Trim() } else { "Desconhecido" }

            $results += [PSCustomObject]@{
                Category     = $cat
                ClassName    = $drv.ClassName
                Provider     = $prov
                InfName      = $infName
                InfBase      = $infBase
                OemInf       = $drv.Driver
                Version      = $ver
                OriginalPath = $drv.OriginalFileName
                DisplayLabel = "[$cat] $prov - $infName (v$ver)"
            }
        }
    }
    catch {}
    return ($results | Sort-Object Category, Provider, InfName)
}

function Get-BackupDriversFromFolder {
    <#
    .SYNOPSIS
        Valida se a pasta (ou subpasta única imediata) foi criada pelo CLI Driver Backup e lista os .inf.
    #>
    param([string]$FolderPath)

    $testValidBackup = {
        param([string]$Dir)
        $infoFile = Join-Path -Path $Dir -ChildPath "info-backup.txt"
        if (-not (Test-Path -LiteralPath $infoFile)) { return $false }
        $infoContent = Get-Content -LiteralPath $infoFile -Raw -ErrorAction SilentlyContinue
        return ($infoContent -match [regex]::Escape($script:ToolName))
    }

    $resolvedFolder = $FolderPath
    if (-not (& $testValidBackup -Dir $resolvedFolder)) {
        $subDirs = Get-ChildItem -LiteralPath $FolderPath -Directory -ErrorAction SilentlyContinue
        $validSubs = @()
        foreach ($sd in $subDirs) {
            if (& $testValidBackup -Dir $sd.FullName) {
                $validSubs += $sd.FullName
            }
        }

        if ($validSubs.Count -eq 1) {
            $resolvedFolder = $validSubs[0]
        }
        elseif ($validSubs.Count -gt 1) {
            return [PSCustomObject]@{
                Valid          = $false
                ResolvedFolder = $FolderPath
                Reason         = "Foram encontrados $($validSubs.Count) backups nesta pasta.`nSelecione diretamente a subpasta espec$([char]0x00ED)fica do computador desejado."
                Drivers        = @()
            }
        }
        else {
            return [PSCustomObject]@{
                Valid          = $false
                ResolvedFolder = $FolderPath
                Reason         = "Arquivo 'info-backup.txt' v$([char]0x00E1)lido do $($script:ToolName) n$([char]0x00E3)o encontrado nesta pasta."
                Drivers        = @()
            }
        }
    }

    $infFiles = Get-ChildItem -LiteralPath $resolvedFolder -Recurse -Filter "*.inf" -ErrorAction SilentlyContinue
    $drivers = @()
    foreach ($f in $infFiles) {
        $rawHead = (Get-Content -LiteralPath $f.FullName -TotalCount 40 -ErrorAction SilentlyContinue) -join "`n"
        $cls = if ($rawHead -match '(?im)^\s*Class\s*=\s*([^\r\n;]+)') { $matches[1].Trim() } else { "Outros" }
        $prov = if ($rawHead -match '(?im)^\s*Provider\s*=\s*([^\r\n;]+)') { $matches[1].Trim().Trim('"').Trim('%') } else { $f.Directory.Name }
        $cat = Resolve-DriverCategory -ClassName $cls

        $drivers += [PSCustomObject]@{
            Category     = $cat
            ClassName    = $cls
            Provider     = $prov
            InfName      = $f.Name
            FullPath     = $f.FullName
            DisplayLabel = "[$cat] $prov - $($f.Name)"
        }
    }

    return [PSCustomObject]@{
        Valid          = $true
        ResolvedFolder = $resolvedFolder
        Reason         = "OK"
        Drivers        = ($drivers | Sort-Object Category, Provider, InfName)
    }
}

# ==============================================================================
# COMPONENTE SELETOR CUSTOMIZADO (100% COMPATÍVEL COM TEMA CLARO E ESCURO)
# ==============================================================================

function New-StyledComboBox {
    param(
        [int]$X,
        [int]$Y,
        [int]$Width,
        [int]$Height = 26,
        [System.Drawing.Color]$BgInput,
        [System.Drawing.Color]$FgText,
        [System.Drawing.Color]$BorderColor,
        [System.Drawing.Color]$Accent
    )

    $container = New-Object System.Windows.Forms.Panel
    $container.Location = New-Object System.Drawing.Point($X, $Y)
    $container.Size = New-Object System.Drawing.Size($Width, $Height)
    $container.BackColor = $BorderColor

    $btn = New-Object System.Windows.Forms.Button
    $btn.Location = New-Object System.Drawing.Point(1, 1)
    $btn.Size = New-Object System.Drawing.Size(($Width - 2), ($Height - 2))
    $btn.BackColor = $BgInput
    $btn.ForeColor = $FgText
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 0
    $btn.FlatAppearance.MouseOverBackColor = $BgInput
    $btn.FlatAppearance.MouseDownBackColor = $BgInput
    $btn.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $btn.Padding = New-Object System.Windows.Forms.Padding(4, 0, 22, 0)
    $container.Controls.Add($btn)

    $lblArrow = New-Object System.Windows.Forms.Label
    $lblArrow.Text = [char]0x25BC
    $lblArrow.ForeColor = $FgText
    $lblArrow.BackColor = $BgInput
    $lblArrow.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblArrow.Location = New-Object System.Drawing.Point(($Width - 22), 1)
    $lblArrow.Size = New-Object System.Drawing.Size(20, ($Height - 2))
    $container.Controls.Add($lblArrow)
    $lblArrow.BringToFront()

    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $menu.ShowImageMargin = $false
    $menu.BackColor = $BgInput
    $menu.ForeColor = $FgText

    if (-not ([System.Management.Automation.PSTypeName]'StyledMenuRenderer').Type) {
        Add-Type -WarningAction SilentlyContinue -ReferencedAssemblies System.Windows.Forms, System.Drawing @"
using System.Drawing;
using System.Windows.Forms;

public class StyledMenuRenderer : ToolStripProfessionalRenderer {
    private Color _bg;
    private Color _hover;
    private Color _border;

    public StyledMenuRenderer(Color bg, Color hover, Color border) {
        _bg = bg;
        _hover = hover;
        _border = border;
    }

    protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e) {
        using (var b = new SolidBrush(_bg)) {
            e.Graphics.FillRectangle(b, e.AffectedBounds);
        }
    }

    protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e) {
        var rect = new Rectangle(0, 0, e.ToolStrip.Width - 1, e.ToolStrip.Height - 1);
        using (var p = new Pen(_border)) {
            e.Graphics.DrawRectangle(p, rect);
        }
    }

    protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e) {
        var rect = new Rectangle(1, 0, e.Item.Width - 2, e.Item.Height);
        Color fill = e.Item.Selected ? _hover : e.Item.BackColor;
        using (var b = new SolidBrush(fill)) {
            e.Graphics.FillRectangle(b, rect);
        }
    }

    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e) {
        e.TextColor = (e.Item.Selected || e.Item.BackColor == _hover) ? Color.White : e.Item.ForeColor;
        base.OnRenderItemText(e);
    }
}
"@
    }
    $hoverColor = [System.Drawing.Color]::FromArgb(
        [Math]::Min(255, [int]$Accent.R),
        [Math]::Min(255, [int]$Accent.G),
        [Math]::Min(255, [int]$Accent.B)
    )
    $menu.Renderer = New-Object StyledMenuRenderer($BgInput, $hoverColor, $BorderColor)

    $state = [PSCustomObject]@{
        Control       = $container
        Button        = $btn
        Arrow         = $lblArrow
        Menu          = $menu
        Items         = (New-Object System.Collections.ArrayList)
        SelectedIndex = -1
        SelectedItem  = $null
        OnChanged     = $null
    }
    if ($null -ne $script:AllStyledCombos) { [void]$script:AllStyledCombos.Add($state) }

    $state | Add-Member -MemberType ScriptMethod -Name "AddItems" -Value {
        param([array]$List)
        foreach ($item in $List) { [void]$this.Items.Add($item) }
    }
    $state | Add-Member -MemberType ScriptMethod -Name "SetIndex" -Value {
        param([int]$Idx)
        if ($Idx -ge 0 -and $Idx -lt $this.Items.Count) {
            $this.SelectedIndex = $Idx
            $this.SelectedItem = $this.Items[$Idx]
            $this.Button.Text = $this.Items[$Idx].ToString()
        }
    }
    $state | Add-Member -MemberType ScriptMethod -Name "SelectAndNotify" -Value {
        param([int]$Idx)
        $this.SetIndex($Idx)
        if ($this.OnChanged) { & $this.OnChanged }
    }
    $state | Add-Member -MemberType ScriptMethod -Name "OnSelect" -Value {
        param([scriptblock]$Callback)
        $this.OnChanged = $Callback
    }

    $openMenu = {
        $state.Menu.Items.Clear()
        $state.Menu.MinimumSize = New-Object System.Drawing.Size($Width, 0)
        for ($idx = 0; $idx -lt $state.Items.Count; $idx++) {
            $mi = New-Object System.Windows.Forms.ToolStripMenuItem
            $mi.Text = $state.Items[$idx].ToString()
            $mi.BackColor = if ($idx -eq $state.SelectedIndex) { $Accent } else { $BgInput }
            $mi.ForeColor = if ($idx -eq $state.SelectedIndex) { [System.Drawing.Color]::White } else { $FgText }
            $mi.Tag = [PSCustomObject]@{ State = $state; Idx = $idx }
            $mi.Add_Click({
                    param($s, $e)
                    $s.Tag.State.SelectAndNotify([int]$s.Tag.Idx)
                })
            $state.Menu.Items.Add($mi) | Out-Null
        }
        $pt = $state.Control.PointToScreen((New-Object System.Drawing.Point(0, $state.Control.Height)))
        $state.Menu.Show($pt)
    }.GetNewClosure()

    $btn.Add_Click($openMenu)
    $lblArrow.Add_Click($openMenu)

    return $state
}

# ==============================================================================
# CATALOGO DE OTIMIZACOES WINDOWS (WINSCRIPT + DOCS.WINSCRIPT.CC)
# ==============================================================================

function ConvertTo-FriendlyAppName {
    param([string]$Pattern)
    $raw = ($Pattern -replace '\*', '').Trim()
    if ([string]::IsNullOrWhiteSpace($raw)) { return $Pattern }

    $clean = $raw
    $clean = $clean -replace '^(?i)MicrosoftCorporationII\.', ''
    $clean = $clean -replace '^(?i)MicrosoftWindows\.', ''
    $clean = $clean -replace '^(?i)Microsoft\.Office\.', ''
    $clean = $clean -replace '^(?i)Microsoft\.', ''

    if ($clean -match '\.') {
        $parts = $clean -split '\.'
        if ($parts.Count -eq 2 -and $parts[0] -ieq $parts[1]) {
            $clean = $parts[1]
        }
        elseif ($parts[-1].Length -ge 3) {
            $clean = $parts[-1]
        }
    }

    $clean = $clean -replace '^(?i)Microsoft(?=[A-Z0-9])', ''
    $clean = $clean -replace '^(?i)Windows(?=[A-Z0-9])', ''
    $clean = $clean -replace '[-_]+', ' '
    $clean = [regex]::Replace($clean, '([a-z])([A-Z])', '$1 $2')
    $clean = [regex]::Replace($clean, '([A-Z]+)([A-Z][a-z])', '$1 $2')
    $clean = ($clean -replace '\s+', ' ').Trim()

    if ([string]::IsNullOrWhiteSpace($clean)) { return $raw }
    return $clean
}

function Parse-DebloatAppScript {
    param(
        [string]$Content,
        [string]$DefaultCommand = 'Remove-Packages -Packages $packages -IncludeProvisioned'
    )
    $items = @()
    $seen = @{}
    if (-not [string]::IsNullOrWhiteSpace($Content)) {
        $arrayMatch = [regex]::Match($Content, '(?is)\$(?:debloatIds|packages)\s*=\s*@\(([\s\S]*?)\)')
        $scanText = if ($arrayMatch.Success) { $arrayMatch.Groups[1].Value } else { $Content }

        $matches = [regex]::Matches($scanText, '["'']([^"'']+?)["'']')
        foreach ($m in $matches) {
            $val = $m.Groups[1].Value.Trim()
            if ([string]::IsNullOrWhiteSpace($val)) { continue }
            if (-not $arrayMatch.Success -and $val -notmatch '\*') { continue }

            $key = $val.ToLower()
            if (-not $seen.ContainsKey($key)) {
                $seen[$key] = $true
                $items += [PSCustomObject]@{
                    Pattern = $val
                    Label   = (ConvertTo-FriendlyAppName -Pattern $val)
                }
            }
        }
    }

    $execBody = $DefaultCommand
    if (-not [string]::IsNullOrWhiteSpace($Content) -and $Content -match 'TESTE DE SIMULACAO') {
        $stripped = [regex]::Replace($Content, '(?is)\$packages\s*=\s*@\([\s\S]*?\)', '')
        $lines = @($stripped -split "`r?`n" | Where-Object { $t = $_.Trim(); $t -ne "" -and -not $t.StartsWith("#") })
        if ($lines.Count -gt 0) { $execBody = ($lines -join "`r`n") }
    }

    return [PSCustomObject]@{
        Apps        = @($items)
        CommandBody = $execBody
    }
}

function Get-DebloatAppLists {
    $msContent = $null
    $tpContent = $null
    $sourceLabel = "Local (apps)"

    if ((Get-ExecutionMode) -eq "Local") {
        $baseDir = if ($PSScriptRoot) { $PSScriptRoot } elseif ($PSCommandPath) { Split-Path -Parent $PSCommandPath } else { (Get-Location).Path }
        $appsDir = Join-Path $baseDir "apps"
        $msFile = Join-Path $appsDir "microsoft-apps.ps1"
        $tpFile = Join-Path $appsDir "terceiros-apps.ps1"

        if (Test-Path -LiteralPath $msFile -PathType Leaf) {
            try { $msContent = [System.IO.File]::ReadAllText($msFile, [System.Text.Encoding]::UTF8) } catch {}
        }
        if (Test-Path -LiteralPath $tpFile -PathType Leaf) {
            try { $tpContent = [System.IO.File]::ReadAllText($tpFile, [System.Text.Encoding]::UTF8) } catch {}
        }
    }
    else {
        $sourceLabel = "Remoto (GitHub)"
        $baseRaw = ("https://" + "raw." + "githubusercontent.com" + "/marllonferreira/CLI-Master-Win/main/apps")
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $respMs = Invoke-WebRequest -Uri "$baseRaw/microsoft-apps.ps1" -Headers @{ "User-Agent" = "CLI-Master-Win" } -UseBasicParsing -TimeoutSec 15 -ErrorAction Stop
            $msContent = [System.Text.Encoding]::UTF8.GetString($respMs.RawContentStream.ToArray())
        }
        catch {}
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $respTp = Invoke-WebRequest -Uri "$baseRaw/terceiros-apps.ps1" -Headers @{ "User-Agent" = "CLI-Master-Win" } -UseBasicParsing -TimeoutSec 15 -ErrorAction Stop
            $tpContent = [System.Text.Encoding]::UTF8.GetString($respTp.RawContentStream.ToArray())
        }
        catch {}
    }

    $msParsed = Parse-DebloatAppScript -Content $msContent
    $tpParsed = Parse-DebloatAppScript -Content $tpContent

    return @{
        Source           = $sourceLabel
        Microsoft        = @($msParsed.Apps)
        MicrosoftScript  = $msParsed.CommandBody
        ThirdParty       = @($tpParsed.Apps)
        ThirdPartyScript = $tpParsed.CommandBody
    }
}



function Get-WinScriptHelpersCode {
    return @'
function Remove-Packages {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string[]]$Packages,
        [switch]$IncludeProvisioned
    )
    
    $provisioned = @()
    if ($IncludeProvisioned) {
        $provisioned = Get-AppxProvisionedPackage -Online
    }

    foreach ($package in $Packages) {
        if ($IncludeProvisioned) {
            $provisionedPackages = @($provisioned | Where-Object DisplayName -like $package)
            foreach ($prov in $provisionedPackages) {
                try {
                    $prov | Remove-AppxProvisionedPackage -Online -ErrorAction Stop | Out-Null
                    Write-Host "Removed AppxProvisionedPackage: '$($prov.DisplayName)'."
                } catch {
                    Write-Host "Failed to remove AppxProvisionedPackage '$($prov.DisplayName)': $($_.Exception.Message)."
                }
            }
        }
        $appxPackages = @(Get-AppxPackage -Name $package -AllUsers -ErrorAction SilentlyContinue)
        foreach ($appx in $appxPackages) {
            try {
                $appx | Remove-AppxPackage -AllUsers -ErrorAction Stop
                Write-Host "Removed AppxPackage: '$($appx.Name)'."
            } catch {
                Write-Host "Failed to remove AppxPackage '$($appx.Name)': $($_.Exception.Message)."
            }
        }
    }
}

function Set-AdapterDns {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Primary,
        [Parameter(Mandatory)][string]$Secondary
    )

    $dns = @($Primary, $Secondary)
    $adapters = @(Get-NetAdapter -Physical | Where-Object Status -eq 'Up')

    if (-not $adapters) {
        Write-Host 'No active network adapter found.'
        return
    }

    foreach ($adapter in $adapters) {
        $current = @((Get-DnsClientServerAddress -InterfaceAlias $adapter.Name -AddressFamily IPv4).ServerAddresses)
        if (($current -join ',') -eq ($dns -join ',')) {
            Write-Host "$($adapter.Name): $Name DNS is already set."
            continue
        }
        try {
            Set-DnsClientServerAddress -InterfaceAlias $adapter.Name -ServerAddresses $dns -ErrorAction Stop
            Write-Host "$($adapter.Name): DNS set to $Name."
        } catch {
            Write-Host "$($adapter.Name): failed to set DNS: $($_.Exception.Message)"
        }
    }
}

function Set-PowerPlan {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Guid
    )

    if ((powercfg -getactivescheme) -match $Guid) {
        Write-Host "The '$Name' power plan is already active."
        return
    }

    $pattern = '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}'
    $list = powercfg -list
    $byName = $list | Where-Object { $_ -match [regex]::Escape("($Name)") } | Select-Object -First 1

    if ($list -match $Guid) {
        $target = $Guid
    } elseif ($byName) {
        $target = [regex]::Match($byName, $pattern).Value
        Write-Host "Found existing '$Name' power plan."
    } else {
        $out = powercfg -duplicatescheme $Guid $Guid 2>&1
        if ($LASTEXITCODE -ne 0) { 
            $out = powercfg -duplicatescheme $Guid 2>&1 
        }
        if ($LASTEXITCODE -ne 0) {
            Write-Host "Failed to create the '$Name' power plan."
            return
        }
        $target = [regex]::Match("$out", $pattern).Value
        powercfg -changename $target $Name | Out-Null
        Write-Host "Created the '$Name' power plan."
    }

    powercfg -setactive $target
    if ($LASTEXITCODE -eq 0) { 
        Write-Host "Activated the '$Name' power plan." 
    } else { 
        Write-Host "Failed to activate the '$Name' power plan." 
    }
}

function Set-RegValue {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name,
        [AllowNull()][AllowEmptyString()]$Value,
        [ValidateSet('REG_SZ', 'REG_DWORD', 'REG_QWORD', 'REG_EXPAND_SZ', 'REG_MULTI_SZ', 'REG_BINARY')][string]$Type = 'REG_DWORD'
    )

    $Path = $Path -replace '^([A-Z]+):', '$1'
    $n = @(if ($Name -in '', '(Default)') { '/ve' } else { '/v', $Name })
    $out = reg add $Path @n /t $Type /d $(if ($null -eq $Value -or ($Value -is [string] -and $Value -eq '')) { if ($PSVersionTable.PSVersion.Major -ge 7) { '' } else { '""' } } else { $Value }) /f 2>&1

    if ($LASTEXITCODE -ne 0) {
        Write-Host "Failed to set '$Path\$Name' to '$Value': $out" -ForegroundColor Red
    } else {
        Write-Host "Set '$Path\$Name' to '$Value'."
    }
}

function Set-ServiceStartup {
    param(
        [Parameter(Mandatory)][string[]]$Name,
        [Parameter(Mandatory)][ValidateSet('Automatic', 'Manual', 'Disabled')][string]$Type,
        [switch]$Stop
    )

    $start = @{ Automatic = 2; Manual = 3; Disabled = 4 }[$Type]
    foreach ($n in $Name) {
        $services = @(Get-Service -Name $n -ErrorAction SilentlyContinue)
        if (-not $services) {
            Write-Host "Service '$n' not found."
            continue
        }

        foreach ($s in $services) {
            if ($Stop -and $s.Status -ne 'Stopped') {
                try {
                    Stop-Service -InputObject $s -Force -ErrorAction Stop
                    Write-Host "Stopped service '$($s.Name)'."
                } catch {
                    Write-Host "Failed to stop service '$($s.Name)': $($_.Exception.Message)"
                }
            }

            try {
                if ($s.StartType -ne $Type) {
                    Set-Service -Name $s.Name -StartupType $Type -ErrorAction Stop
                    Write-Host "Set service '$($s.Name)' startup type to $($Type.ToLower())."
                } 
            } catch {
                Set-RegValue -Path "HKLM\SYSTEM\CurrentControlSet\Services\$($s.Name)" -Name 'Start' -Value $start
            }
        }
    }
}

function Set-TaskState {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)] [string[]]$Name,
        [Parameter(Mandatory)] [ValidateSet('Enable', 'Disable', 'Remove')] [string]$Action
    )

    foreach ($n in $Name) {
        $tasks = @(
            if ($n.EndsWith('\')) {
                Get-ScheduledTask -TaskPath "$n*" -ErrorAction SilentlyContinue
            } elseif ($n.StartsWith('\')) {
                $i = $n.LastIndexOf('\')
                Get-ScheduledTask -TaskPath $n.Substring(0, $i + 1) -TaskName $n.Substring($i + 1) -ErrorAction SilentlyContinue
            } else {
                Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue
            }
        )

        if (-not $tasks) {
            continue
        }

        foreach ($t in $tasks) {
            $full = "$($t.TaskPath)$($t.TaskName)"
            try {
                switch ($Action) {
                    'Disable' {
                        if ($t.State -eq 'Disabled') {
                            Write-Host "Task '$full' is already disabled."
                        } else {
                            Disable-ScheduledTask -InputObject $t -ErrorAction Stop | Out-Null
                            Write-Host "Disabled task: '$full'."
                        }
                    }
                    'Enable' {
                        if ($t.State -ne 'Disabled') {
                            Write-Host "Task '$full' is already enabled."
                        } else {
                            Enable-ScheduledTask -InputObject $t -ErrorAction Stop | Out-Null
                            Write-Host "Enabled task: '$full'."
                        }
                    }
                    'Remove' {
                        Unregister-ScheduledTask -InputObject $t -Confirm:$false -ErrorAction Stop
                        Write-Host "Removed task: '$full'."
                    }
                }
            } catch {
                Write-Host "Failed to $($Action.ToLower()) task '$full': $($_.Exception.Message)"
            }
        }
    }
}
'@
}

function Get-OptimizationProfiles {
    $profiles = @()
    $script:OptimizationProfileLoadError = $null

    if ((Get-ExecutionMode) -eq "Local") {
        $baseDir = if ($PSScriptRoot) { $PSScriptRoot } elseif ($PSCommandPath) { Split-Path -Parent $PSCommandPath } else { (Get-Location).Path }
        $scriptsDir = Join-Path $baseDir "scripts"
        if (-not (Test-Path -LiteralPath $scriptsDir -PathType Container)) {
            $script:OptimizationProfileLoadError = "A pasta 'scripts' n$([char]0x00E3)o foi encontrada em: $scriptsDir"
            return @()
        }

        $files = @(Get-ChildItem -LiteralPath $scriptsDir -Filter "*.ps1" -File -ErrorAction SilentlyContinue | Sort-Object Name)
        foreach ($file in $files) {
            try {
                $content = [System.IO.File]::ReadAllText($file.FullName, [System.Text.Encoding]::UTF8)
                $head = @($content -split "`r?`n" | Select-Object -First 15)
                $titleLine = $head | Where-Object { $_ -match '^\s*#\s*T[ií]tulo\s*:' } | Select-Object -First 1
                $descLine = $head | Where-Object { $_ -match '^\s*#\s*Desc(?:ri[cç][aã]o)?\s*:' } | Select-Object -First 1
                $title = if ($titleLine) { ($titleLine -replace '^\s*#\s*T[ií]tulo\s*:\s*', '').Trim() } else { [System.IO.Path]::GetFileNameWithoutExtension($file.Name) }
                $desc = if ($descLine) { ($descLine -replace '^\s*#\s*Desc(?:ri[cç][aã]o)?\s*:\s*', '').Trim() } else { "Nenhuma descri$([char]0x00E7)$([char]0x00E3)o fornecida pelo script." }

                $profiles += [PSCustomObject]@{
                    Name        = $file.Name
                    Title       = $title
                    Description = $desc
                    Content     = $content
                    Path        = $file.FullName
                    DownloadUrl = $null
                    Source      = "Local (scripts)"
                }
            }
            catch {
                Write-Warning "Falha ao ler '$($file.Name)': $($_.Exception.Message)"
            }
        }
    }
    else {
        $apiUrl = ("https://" + "api." + "github.com" + "/repos/marllonferreira/CLI-Master-Win/contents/scripts")
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $headers = @{ "User-Agent" = "CLI-Master-Win"; "Accept" = "application/vnd.github+json" }
            $remoteFiles = @(Invoke-RestMethod -Uri $apiUrl -Headers $headers -TimeoutSec 15 -ErrorAction Stop)

            foreach ($rf in ($remoteFiles | Where-Object { $_.type -eq "file" -and $_.name -match '\.ps1$' } | Sort-Object name)) {
                try {
                    $resp = Invoke-WebRequest -Uri $rf.download_url -Headers @{ "User-Agent" = "CLI-Master-Win" } -UseBasicParsing -TimeoutSec 15 -ErrorAction Stop
                    $content = [System.Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray())
                    $head = @($content -split "`r?`n" | Select-Object -First 15)
                    $titleLine = $head | Where-Object { $_ -match '^\s*#\s*T[ií]tulo\s*:' } | Select-Object -First 1
                    $descLine = $head | Where-Object { $_ -match '^\s*#\s*Desc(?:ri[cç][aã]o)?\s*:' } | Select-Object -First 1
                    $title = if ($titleLine) { ($titleLine -replace '^\s*#\s*T[ií]tulo\s*:\s*', '').Trim() } else { [System.IO.Path]::GetFileNameWithoutExtension($rf.name) }
                    $desc = if ($descLine) { ($descLine -replace '^\s*#\s*Desc(?:ri[cç][aã]o)?\s*:\s*', '').Trim() } else { "Nenhuma descri$([char]0x00E7)$([char]0x00E3)o fornecida pelo script." }

                    $profiles += [PSCustomObject]@{
                        Name        = $rf.name
                        Title       = $title
                        Description = $desc
                        Content     = $content
                        Path        = $null
                        DownloadUrl = $rf.download_url
                        Source      = "Remoto (GitHub)"
                    }
                }
                catch {
                    Write-Warning "Falha ao baixar '$($rf.name)': $($_.Exception.Message)"
                }
            }
        }
        catch {
            $script:OptimizationProfileLoadError = "Falha ao consultar perfis no GitHub: $($_.Exception.Message)"
        }
    }

    return @($profiles)
}

function New-OptimizationScriptFile {
    param(
        [string]$ProfileContent = "",
        [string]$ProfileTitle = "Acoes selecionadas",
        [string[]]$SelectedMsApps = @(),
        [string]$MsCommandBody = 'Remove-Packages -Packages $packages -IncludeProvisioned',
        [string[]]$Selected3pApps = @(),
        [string]$TpCommandBody = 'Remove-Packages -Packages $packages -IncludeProvisioned',
        [bool]$RunMas = $false,
        [bool]$RestartExplorer = $true
    )

    $tempPath = Join-Path $env:TEMP "CLI-Master-Win-Otimizacao.ps1"
    $sb = New-Object System.Text.StringBuilder
    $safeTitle = ($ProfileTitle -replace "'", "''")

    [void]$sb.AppendLine('# Script temporario gerado pelo CLI Master Win')
    [void]$sb.AppendLine('$ProgressPreference = "SilentlyContinue"')
    [void]$sb.AppendLine('$ErrorActionPreference = "Continue"')
    [void]$sb.AppendLine('if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { Write-Host "Este script requer privilegios de Administrador." -ForegroundColor Red; Pause; exit }')
    [void]$sb.AppendLine('Clear-Host')
    [void]$sb.AppendLine('Write-Host "============================================================" -ForegroundColor Cyan')
    [void]$sb.AppendLine("Write-Host '  CLI Master Win - $safeTitle' -ForegroundColor Cyan")
    [void]$sb.AppendLine('Write-Host "============================================================" -ForegroundColor Cyan')
    [void]$sb.AppendLine('Write-Host ""')
    [void]$sb.AppendLine((Get-WinScriptHelpersCode))
    [void]$sb.AppendLine("")

    if (-not [string]::IsNullOrWhiteSpace($ProfileContent)) {
        [void]$sb.AppendLine("Write-Host '-- Executando perfil: $safeTitle' -ForegroundColor Magenta")
        [void]$sb.AppendLine($ProfileContent)
        [void]$sb.AppendLine("")
    }

    if (@($SelectedMsApps).Count -gt 0) {
        $arr = (@($SelectedMsApps | ForEach-Object { "'$($_ -replace "'","''")'" }) -join ",")
        [void]$sb.AppendLine("Write-Host '-- Executando Apps Nativos Microsoft ($(@($SelectedMsApps).Count) pacotes)' -ForegroundColor Magenta")
        [void]$sb.AppendLine("`$packages = @($arr)")
        [void]$sb.AppendLine($MsCommandBody)
        [void]$sb.AppendLine("")
    }

    if (@($Selected3pApps).Count -gt 0) {
        $arr = (@($Selected3pApps | ForEach-Object { "'$($_ -replace "'","''")'" }) -join ",")
        [void]$sb.AppendLine("Write-Host '-- Executando Apps de Terceiros / OEM ($(@($Selected3pApps).Count) pacotes)' -ForegroundColor Magenta")
        [void]$sb.AppendLine("`$packages = @($arr)")
        [void]$sb.AppendLine($TpCommandBody)
        [void]$sb.AppendLine("")
    }

    if ($RunMas) {
        [void]$sb.AppendLine('Write-Host "-- Executando MAS (Microsoft Activation Scripts)..." -ForegroundColor Magenta')
        [void]$sb.AppendLine('irm ("https://" + "get." + "activated.win") | iex')
        [void]$sb.AppendLine("")
    }

    if ($RestartExplorer) {
        [void]$sb.AppendLine('Write-Host "-- Reiniciando Windows Explorer..." -ForegroundColor Yellow')
        [void]$sb.AppendLine('Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue')
        [void]$sb.AppendLine('Start-Process explorer.exe')
    }

    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('Write-Host "============================================================" -ForegroundColor Green')
    [void]$sb.AppendLine('Write-Host "  Execucao finalizada! Revise o log acima." -ForegroundColor Green')
    [void]$sb.AppendLine('Write-Host "============================================================" -ForegroundColor Green')
    [void]$sb.AppendLine('Pause')

    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText($tempPath, $sb.ToString(), $utf8Bom)
    return $tempPath
}

function Show-DebloatAppsModal {
    param(
        [bool]$IsDark,
        $BgMain, $BgCard, $BgInput, $BgConsole, $FgText, $FgMuted, $BorderCol, $Accent,
        $FontSec, $FontNorm,
        $AllMsApps,
        $All3pApps,
        [hashtable]$SelectedMsMap,
        [hashtable]$Selected3pMap,
        [string]$InitialGroup = "MS"
    )

    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Escolher Apps para Remo$([char]0x00E7)$([char]0x00E3)o"
    $dlg.Size = New-Object System.Drawing.Size(640, 500)
    $dlg.StartPosition = "CenterParent"
    $dlg.FormBorderStyle = "FixedDialog"
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $BgMain; $dlg.ForeColor = $FgText; $dlg.Font = $FontNorm

    $dlg.Add_HandleCreated({
            if ($IsDark) {
                try {
                    $val = 1
                    [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null
                }
                catch {}
            }
        })

    $btnGrpMs = New-Object System.Windows.Forms.Button
    $btnGrpMs.Text = "Apps Nativos Microsoft ($($AllMsApps.Count))"
    $btnGrpMs.Location = New-Object System.Drawing.Point(16, 12); $btnGrpMs.Size = New-Object System.Drawing.Size(292, 32)
    $btnGrpMs.FlatStyle = "Flat"; $btnGrpMs.FlatAppearance.BorderSize = 0; $btnGrpMs.Font = $FontSec
    $dlg.Controls.Add($btnGrpMs)

    $btnGrp3p = New-Object System.Windows.Forms.Button
    $btnGrp3p.Text = "Apps de Terceiros / OEM ($($All3pApps.Count))"
    $btnGrp3p.Location = New-Object System.Drawing.Point(316, 12); $btnGrp3p.Size = New-Object System.Drawing.Size(292, 32)
    $btnGrp3p.FlatStyle = "Flat"; $btnGrp3p.FlatAppearance.BorderSize = 0; $btnGrp3p.Font = $FontSec
    $dlg.Controls.Add($btnGrp3p)

    $lblHintApps = New-Object System.Windows.Forms.Label
    $lblHintApps.Text = "Marque apenas os aplicativos que deseja DESINSTALAR do Windows:"
    $lblHintApps.ForeColor = $FgMuted
    $lblHintApps.Location = New-Object System.Drawing.Point(16, 50); $lblHintApps.AutoSize = $true
    $dlg.Controls.Add($lblHintApps)

    $chkApps = New-Object System.Windows.Forms.CheckedListBox
    $chkApps.Location = New-Object System.Drawing.Point(16, 72); $chkApps.Size = New-Object System.Drawing.Size(592, 320)
    $chkApps.BackColor = $BgConsole; $chkApps.ForeColor = $FgText
    $chkApps.BorderStyle = "FixedSingle"; $chkApps.CheckOnClick = $true
    $dlg.Controls.Add($chkApps)

    $btnAllApps = New-Object System.Windows.Forms.Button
    $btnAllApps.Text = "Marcar Todos"; $btnAllApps.BackColor = $BgInput; $btnAllApps.ForeColor = $FgText
    $btnAllApps.FlatStyle = "Flat"; $btnAllApps.FlatAppearance.BorderColor = $BorderCol
    $btnAllApps.Location = New-Object System.Drawing.Point(16, 404); $btnAllApps.Size = New-Object System.Drawing.Size(120, 34)
    $dlg.Controls.Add($btnAllApps)

    $btnNoneApps = New-Object System.Windows.Forms.Button
    $btnNoneApps.Text = "Desmarcar Todos"; $btnNoneApps.BackColor = $BgInput; $btnNoneApps.ForeColor = $FgText
    $btnNoneApps.FlatStyle = "Flat"; $btnNoneApps.FlatAppearance.BorderColor = $BorderCol
    $btnNoneApps.Location = New-Object System.Drawing.Point(144, 404); $btnNoneApps.Size = New-Object System.Drawing.Size(135, 34)
    $dlg.Controls.Add($btnNoneApps)

    $btnOkApps = New-Object System.Windows.Forms.Button
    $btnOkApps.Text = "Confirmar"; $btnOkApps.BackColor = $Accent; $btnOkApps.ForeColor = [System.Drawing.Color]::White
    $btnOkApps.Font = $FontSec; $btnOkApps.FlatStyle = "Flat"; $btnOkApps.FlatAppearance.BorderSize = 0
    $btnOkApps.Location = New-Object System.Drawing.Point(388, 404); $btnOkApps.Size = New-Object System.Drawing.Size(105, 34)
    $dlg.Controls.Add($btnOkApps)

    $btnCancelApps = New-Object System.Windows.Forms.Button
    $btnCancelApps.Text = "Cancelar"; $btnCancelApps.BackColor = $BgInput; $btnCancelApps.ForeColor = $FgText
    $btnCancelApps.FlatStyle = "Flat"; $btnCancelApps.FlatAppearance.BorderColor = $BorderCol
    $btnCancelApps.Location = New-Object System.Drawing.Point(503, 404); $btnCancelApps.Size = New-Object System.Drawing.Size(105, 34)
    $dlg.Controls.Add($btnCancelApps)

    $tempMs = @{}
    foreach ($a in $AllMsApps) { $tempMs[$a.Pattern] = [bool]$SelectedMsMap[$a.Pattern] }
    $temp3p = @{}
    foreach ($a in $All3pApps) { $temp3p[$a.Pattern] = [bool]$Selected3pMap[$a.Pattern] }

    $script:ModalGroup = $InitialGroup
    $script:ModalSync = $false

    $loadModalList = {
        param([string]$Grp)
        $script:ModalGroup = $Grp
        $btnGrpMs.BackColor = if ($Grp -eq "MS") { $Accent } else { $BgCard }
        $btnGrpMs.ForeColor = if ($Grp -eq "MS") { [System.Drawing.Color]::White } else { $FgText }
        $btnGrp3p.BackColor = if ($Grp -eq "3P") { $Accent } else { $BgCard }
        $btnGrp3p.ForeColor = if ($Grp -eq "3P") { [System.Drawing.Color]::White } else { $FgText }

        $script:ModalSync = $true
        $chkApps.Items.Clear()
        $list = if ($Grp -eq "MS") { $AllMsApps } else { $All3pApps }
        $map = if ($Grp -eq "MS") { $tempMs } else { $temp3p }
        foreach ($a in $list) {
            $idx = $chkApps.Items.Add("$($a.Label)   [$($a.Pattern.Trim('*'))]")
            $chkApps.SetItemChecked($idx, [bool]$map[$a.Pattern])
        }
        $script:ModalSync = $false
    }

    $chkApps.Add_ItemCheck({
            param($s, $e)
            if ($script:ModalSync) { return }
            $list = if ($script:ModalGroup -eq "MS") { $AllMsApps } else { $All3pApps }
            $map = if ($script:ModalGroup -eq "MS") { $tempMs } else { $temp3p }
            $key = $list[$e.Index].Pattern
            $map[$key] = ($e.NewValue -eq [System.Windows.Forms.CheckState]::Checked)
        })

    $btnGrpMs.Add_Click({ & $loadModalList -Grp "MS" })
    $btnGrp3p.Add_Click({ & $loadModalList -Grp "3P" })

    $btnAllApps.Add_Click({
            $list = if ($script:ModalGroup -eq "MS") { $AllMsApps } else { $All3pApps }
            $map = if ($script:ModalGroup -eq "MS") { $tempMs } else { $temp3p }
            foreach ($a in $list) { $map[$a.Pattern] = $true }
            & $loadModalList -Grp $script:ModalGroup
        })

    $btnNoneApps.Add_Click({
            $list = if ($script:ModalGroup -eq "MS") { $AllMsApps } else { $All3pApps }
            $map = if ($script:ModalGroup -eq "MS") { $tempMs } else { $temp3p }
            foreach ($a in $list) { $map[$a.Pattern] = $false }
            & $loadModalList -Grp $script:ModalGroup
        })

    $btnOkApps.Add_Click({ $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK; $dlg.Close() })
    $btnCancelApps.Add_Click({ $dlg.DialogResult = [System.Windows.Forms.DialogResult]::Cancel; $dlg.Close() })

    & $loadModalList -Grp $InitialGroup
    $res = $dlg.ShowDialog()
    if ($res -eq [System.Windows.Forms.DialogResult]::OK) {
        foreach ($a in $AllMsApps) { $SelectedMsMap[$a.Pattern] = $tempMs[$a.Pattern] }
        foreach ($a in $All3pApps) { $Selected3pMap[$a.Pattern] = $temp3p[$a.Pattern] }
        return $true
    }
    return $false
}

function Get-InterfaceTweaksCatalog {
    return @(
        [PSCustomObject]@{
            Id                      = "darkmode"
            Name                    = "Modo Escuro (Apps e Sistema)"
            Description             = "Alterna entre o tema escuro e o tema claro para aplicativos e barra de tarefas."
            ActiveLabel             = "Escuro"
            DefaultLabel            = "Claro"
            EnableText              = "Ativar Escuro"
            DisableText             = "Voltar p/ Claro"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" -Name "AppsUseLightTheme" -ErrorAction Stop).AppsUseLightTheme
                    return ($v -eq 0)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v "AppsUseLightTheme" /t REG_DWORD /d 0 /f | Out-Null
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v "SystemUsesLightTheme" /t REG_DWORD /d 0 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v "AppsUseLightTheme" /t REG_DWORD /d 1 /f | Out-Null
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v "SystemUsesLightTheme" /t REG_DWORD /d 1 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "classicmenu"
            Name                    = "Menu de Contexto Cl$([char]0x00E1)ssico (Windows 10)"
            Description             = "No Windows 11, alterna entre o menu completo cl$([char]0x00E1)ssico e o menu moderno reduzido."
            ActiveLabel             = "Cl$([char]0x00E1)ssico (Win10)"
            DefaultLabel            = "Padr$([char]0x00E3)o (Win11)"
            EnableText              = "Ativar Cl$([char]0x00E1)ssico"
            DisableText             = "Voltar p/ Win11"
            RequiresExplorerRestart = $true
            TestScript              = {
                return (Test-Path -LiteralPath "Registry::HKEY_CURRENT_USER\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32")
            }
            EnableScript            = {
                reg add "HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32" /f /ve | Out-Null
            }
            DisableScript           = {
                reg delete "HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}" /f 2>$null | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "photoviewer"
            Name                    = "Visualizador de Fotos Cl$([char]0x00E1)ssico"
            Description             = "Habilita o Visualizador de Fotos cl$([char]0x00E1)ssico do Windows na lista 'Abrir com' (via PhotoViewer.dll)."
            ActiveLabel             = "Ativo"
            DefaultLabel            = "Padr$([char]0x00E3)o"
            EnableText              = "Ativar"
            DisableText             = "Remover"
            RequiresExplorerRestart = $false
            TestScript              = {
                return (Test-Path -LiteralPath "Registry::HKEY_CLASSES_ROOT\Applications\photoviewer.dll\shell\open\command")
            }
            EnableScript            = {
                reg add "HKCR\Applications\photoviewer.dll\shell\open" /v "MuiVerb" /t REG_SZ /d "@photoviewer.dll,-3043" /f | Out-Null
                reg add "HKCR\Applications\photoviewer.dll\shell\open\command" /ve /t REG_EXPAND_SZ /d "%SystemRoot%\System32\rundll32.exe `"%ProgramFiles%\Windows Photo Viewer\PhotoViewer.dll`", ImageView_Fullscreen %1" /f | Out-Null
                reg add "HKCR\Applications\photoviewer.dll\shell\open\DropTarget" /v "Clsid" /t REG_SZ /d "{FFE2A43C-56B9-4bf5-9A79-CC6D4285608A}" /f | Out-Null
                reg add "HKCR\Applications\photoviewer.dll\shell\print\command" /ve /t REG_EXPAND_SZ /d "%SystemRoot%\System32\rundll32.exe `"%ProgramFiles%\Windows Photo Viewer\PhotoViewer.dll`", ImageView_Fullscreen %1" /f | Out-Null
                reg add "HKCR\Applications\photoviewer.dll\shell\print\DropTarget" /v "Clsid" /t REG_SZ /d "{60fd46de-f830-4894-a628-6fa81bc0190d}" /f | Out-Null
            }
            DisableScript           = {
                reg delete "HKCR\Applications\photoviewer.dll" /f 2>$null | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "filextensions"
            Name                    = "Mostrar Extens$([char]0x00F5)es de Arquivos"
            Description             = "Exibe extens$([char]0x00F5)es conhecidas (.exe, .pdf, .jpg, .txt) no Explorador de Arquivos."
            ActiveLabel             = "Vis$([char]0x00ED)veis"
            DefaultLabel            = "Ocultas"
            EnableText              = "Mostrar"
            DisableText             = "Ocultar"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "HideFileExt" -ErrorAction Stop).HideFileExt
                    return ($v -eq 0)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "HideFileExt" /t REG_DWORD /d 0 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "HideFileExt" /t REG_DWORD /d 1 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "endtask"
            Name                    = "Bot$([char]0x00E3)o 'Finalizar Tarefa' na Barra"
            Description             = "Adiciona 'Finalizar Tarefa' ao clicar com o bot$([char]0x00E3)o direito em apps na barra de tarefas."
            ActiveLabel             = "Ativo"
            DefaultLabel            = "Padr$([char]0x00E3)o"
            EnableText              = "Ativar"
            DisableText             = "Desativar"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings" -Name "TaskbarEndTask" -ErrorAction Stop).TaskbarEndTask
                    return ($v -eq 1)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings" /v "TaskbarEndTask" /t REG_DWORD /d 1 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings" /v "TaskbarEndTask" /t REG_DWORD /d 0 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "hiddenfiles"
            Name                    = "Mostrar Arquivos e Pastas Ocultas"
            Description             = "Exibe arquivos e pastas ocultas (como AppData e ProgramData) no Explorer."
            ActiveLabel             = "Vis$([char]0x00ED)veis"
            DefaultLabel            = "Ocultos"
            EnableText              = "Mostrar"
            DisableText             = "Ocultar"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "Hidden" -ErrorAction Stop).Hidden
                    return ($v -eq 1)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "Hidden" /t REG_DWORD /d 1 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "Hidden" /t REG_DWORD /d 2 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "taskbarleft"
            Name                    = "Barra de Tarefas $([char]0x00E0) Esquerda (Win11)"
            Description             = "Alinha os $([char]0x00ED)cones da barra de tarefas $([char]0x00E0) esquerda (estilo Windows 10) ou ao centro."
            ActiveLabel             = "Esquerda"
            DefaultLabel            = "Centro"
            EnableText              = "Mover p/ Esq."
            DisableText             = "Centralizar"
            RequiresExplorerRestart = $false
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "TaskbarAl" -ErrorAction Stop).TaskbarAl
                    return ($v -eq 0)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "TaskbarAl" /t REG_DWORD /d 0 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "TaskbarAl" /t REG_DWORD /d 1 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "recentapps"
            Name                    = "Ocultar Apps Recentes no Iniciar"
            Description             = "Remove a se$([char]0x00E7)$([char]0x00E3)o 'Adicionados recentemente' no Menu Iniciar."
            ActiveLabel             = "Ocultos"
            DefaultLabel            = "Vis$([char]0x00ED)veis"
            EnableText              = "Ocultar"
            DisableText             = "Mostrar"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Start" -Name "ShowRecentList" -ErrorAction Stop).ShowRecentList
                    return ($v -eq 0)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Start" /v "ShowRecentList" /t REG_DWORD /d 0 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Start" /v "ShowRecentList" /t REG_DWORD /d 1 /f | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "settingshome"
            Name                    = "Ocultar P$([char]0x00E1)gina Inicial das Configura$([char]0x00E7)$([char]0x00F5)es"
            Description             = "Remove a aba 'In$([char]0x00ED)cio' (com recomenda$([char]0x00E7)$([char]0x00F5)es) das Configura$([char]0x00E7)$([char]0x00F5)es do Windows 11."
            ActiveLabel             = "Oculta"
            DefaultLabel            = "Vis$([char]0x00ED)vel"
            EnableText              = "Ocultar"
            DisableText             = "Restaurar"
            RequiresExplorerRestart = $false
            TestScript              = {
                try {
                    $v = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "SettingsPageVisibility" -ErrorAction Stop).SettingsPageVisibility
                    return ($v -like "*hide:home*")
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "SettingsPageVisibility" /t REG_SZ /d "hide:home" /f | Out-Null
            }
            DisableScript           = {
                reg delete "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v "SettingsPageVisibility" /f 2>$null | Out-Null
            }
        },
        [PSCustomObject]@{
            Id                      = "homegallery"
            Name                    = "Remover In$([char]0x00ED)cio e Galeria do Explorer"
            Description             = "Oculta In$([char]0x00ED)cio e Galeria do painel esquerdo e abre direto em 'Este Computador'."
            ActiveLabel             = "Removidos"
            DefaultLabel            = "Padr$([char]0x00E3)o"
            EnableText              = "Remover"
            DisableText             = "Restaurar"
            RequiresExplorerRestart = $true
            TestScript              = {
                try {
                    $v1 = (Get-ItemProperty -Path "Registry::HKEY_CURRENT_USER\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}" -Name "System.IsPinnedToNameSpaceTree" -ErrorAction Stop).'System.IsPinnedToNameSpaceTree'
                    return ($v1 -eq 0)
                }
                catch { return $false }
            }
            EnableScript            = {
                reg add "HKCU\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}" /v "System.IsPinnedToNameSpaceTree" /t REG_DWORD /d 0 /f | Out-Null
                reg add "HKCU\Software\Classes\CLSID\{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}" /v "System.IsPinnedToNameSpaceTree" /t REG_DWORD /d 0 /f | Out-Null
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "LaunchTo" /t REG_DWORD /d 1 /f | Out-Null
            }
            DisableScript           = {
                reg add "HKCU\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}" /v "System.IsPinnedToNameSpaceTree" /t REG_DWORD /d 1 /f | Out-Null
                reg add "HKCU\Software\Classes\CLSID\{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}" /v "System.IsPinnedToNameSpaceTree" /t REG_DWORD /d 1 /f | Out-Null
                reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v "LaunchTo" /t REG_DWORD /d 2 /f | Out-Null
            }
        }
    )
}

# ==============================================================================
# MOTOR DE DIAGNOSTICO DE HARDWARE, SENSORES (DLL) E ESTRESSE DE CPU
# ==============================================================================

function Resolve-MemoryTypeName {
    param([int]$SmbiosType)
    switch ($SmbiosType) {
        20 { return "DDR" }
        21 { return "DDR2" }
        24 { return "DDR3" }
        26 { return "DDR4" }
        34 { return "DDR5" }
        default { return "RAM ($SmbiosType)" }
    }
}

function Get-HardwareInventory {
    $cpus = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue)
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    $board = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction SilentlyContinue
    $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction SilentlyContinue
    $mems = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    $gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue)
    $disks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction SilentlyContinue)

    $caches = @(Get-CimInstance -ClassName Win32_CacheMemory -ErrorAction SilentlyContinue)
    $l1KB = 0
    foreach ($c in $caches) { if ([int]$c.Level -eq 3 -and $c.InstalledSize) { $l1KB += [int]$c.InstalledSize } }

    $cpu = $cpus | Select-Object -First 1
    $cpuObj = [PSCustomObject]@{
        Name         = if ($cpu) { $cpu.Name.Trim() } else { "Desconhecido" }
        Manufacturer = if ($cpu) { $cpu.Manufacturer.Trim() } else { "-" }
        Socket       = if ($cpu -and $cpu.SocketDesignation) { $cpu.SocketDesignation.Trim() } else { "-" }
        Architecture = if ($env:PROCESSOR_ARCHITECTURE) { $env:PROCESSOR_ARCHITECTURE } else { "-" }
        Cores        = if ($cpu) { [int]$cpu.NumberOfCores } else { 0 }
        Threads      = if ($cpu) { [int]$cpu.NumberOfLogicalProcessors } else { [Environment]::ProcessorCount }
        MaxClockMHz  = if ($cpu) { [int]$cpu.MaxClockSpeed } else { 0 }
        CurClockMHz  = if ($cpu) { [int]$cpu.CurrentClockSpeed } else { 0 }
        L1CacheKB    = $l1KB
        L2CacheKB    = if ($cpu) { [int]$cpu.L2CacheSize } else { 0 }
        L3CacheKB    = if ($cpu) { [int]$cpu.L3CacheSize } else { 0 }
    }

    $biosDateStr = "-"
    if ($bios -and $bios.ReleaseDate) {
        try { $biosDateStr = ([datetime]$bios.ReleaseDate).ToString("dd/MM/yyyy") } catch { $biosDateStr = "$($bios.ReleaseDate)" }
    }
    $boardObj = [PSCustomObject]@{
        SystemModel  = if ($cs) { "$($cs.Manufacturer) $($cs.Model)".Trim() } else { "-" }
        Manufacturer = if ($board -and $board.Manufacturer) { $board.Manufacturer.Trim() } else { "-" }
        Product      = if ($board -and $board.Product) { $board.Product.Trim() } else { "-" }
        Serial       = if ($board -and $board.SerialNumber) { $board.SerialNumber.Trim() } else { "-" }
        BiosVendor   = if ($bios -and $bios.Manufacturer) { $bios.Manufacturer.Trim() } else { "-" }
        BiosVersion  = if ($bios -and $bios.SMBIOSBIOSVersion) { $bios.SMBIOSBIOSVersion.Trim() } else { "-" }
        BiosDate     = $biosDateStr
    }

    $slotList = @()
    $slotIdx = 0
    $totalMemBytes = 0
    foreach ($m in $mems) {
        $slotIdx++
        $capBytes = [int64]$m.Capacity
        $totalMemBytes += $capBytes
        $capGB = [math]::Round($capBytes / 1GB, 2)
        $loc = if ($m.DeviceLocator) { $m.DeviceLocator.Trim() } else { "Slot #$slotIdx" }
        $nomSpd = if ($m.Speed) { [int]$m.Speed } else { 0 }
        $cfgSpd = if ($m.ConfiguredClockSpeed) { [int]$m.ConfiguredClockSpeed } else { $nomSpd }
        $cfgVolt = if ($m.ConfiguredVoltage) { [math]::Round([double]$m.ConfiguredVoltage / 1000, 2) } else { $null }
        $mfg = if ($m.Manufacturer) { $m.Manufacturer.Trim() } else { "Desconhecido" }
        $pn = if ($m.PartNumber) { $m.PartNumber.Trim() } else { "-" }
        $sn = if ($m.SerialNumber) { $m.SerialNumber.Trim() } else { "-" }
        $typ = Resolve-MemoryTypeName -SmbiosType ([int]$m.SMBIOSMemoryType)
        $slotList += [PSCustomObject]@{
            Label           = "$loc ($capGB GB $typ @ $cfgSpd MHz)"
            Slot            = $loc
            CapacityGB      = $capGB
            SpeedMHz        = $cfgSpd
            NominalSpeedMHz = $nomSpd
            VoltageV        = $cfgVolt
            Type            = $typ
            Manufacturer    = $mfg
            PartNumber      = $pn
            Serial          = $sn
        }
    }
    $totalRamGB = if ($totalMemBytes -gt 0) { [math]::Round($totalMemBytes / 1GB, 2) } elseif ($cs) { [math]::Round($cs.TotalPhysicalMemory / 1GB, 2) } else { 0 }

    $gpuList = @()
    foreach ($g in $gpus) {
        $vramGB = if ($g.AdapterRAM) { [math]::Round([uint64]$g.AdapterRAM / 1GB, 2) } else { 0 }
        $drvDate = "-"
        if ($g.DriverDate) { try { $drvDate = ([datetime]$g.DriverDate).ToString("dd/MM/yyyy") } catch {} }
        $res = if ($g.CurrentHorizontalResolution -and $g.CurrentVerticalResolution) { "$($g.CurrentHorizontalResolution) x $($g.CurrentVerticalResolution)" } else { "-" }
        $hz = if ($g.CurrentRefreshRate) { "$($g.CurrentRefreshRate) Hz" } else { "-" }
        $gpuList += [PSCustomObject]@{
            Name          = if ($g.Name) { $g.Name.Trim() } else { "GPU" }
            VramGB        = $vramGB
            DriverVersion = if ($g.DriverVersion) { $g.DriverVersion } else { "-" }
            DriverDate    = $drvDate
            Resolution    = $res
            RefreshRate   = $hz
        }
    }

    $diskList = @()
    $physDisks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
    if ($physDisks.Count -gt 0) {
        foreach ($pd in $physDisks) {
            $szGB = if ($pd.Size) { [math]::Round([uint64]$pd.Size / 1GB, 1) } else { 0 }
            $diskList += [PSCustomObject]@{
                Model     = if ($pd.FriendlyName) { $pd.FriendlyName.Trim() } else { "Disco" }
                MediaType = if ($pd.MediaType) { "$($pd.MediaType)" } else { "-" }
                BusType   = if ($pd.BusType) { "$($pd.BusType)" } else { "-" }
                Firmware  = if ($pd.FirmwareVersion) { $pd.FirmwareVersion.Trim() } else { "-" }
                Serial    = if ($pd.SerialNumber) { $pd.SerialNumber.Trim() } else { "-" }
                SizeGB    = $szGB
                Health    = if ($pd.HealthStatus) { "$($pd.HealthStatus)" } else { "OK" }
                OpStatus  = if ($pd.OperationalStatus) { "$($pd.OperationalStatus)" } else { "OK" }
            }
        }
    }
    else {
        foreach ($dk in $disks) {
            $szGB = if ($dk.Size) { [math]::Round([uint64]$dk.Size / 1GB, 1) } else { 0 }
            $diskList += [PSCustomObject]@{
                Model     = if ($dk.Model) { $dk.Model.Trim() } else { "Disco" }
                MediaType = if ($dk.MediaType) { $dk.MediaType } else { "-" }
                BusType   = if ($dk.InterfaceType) { $dk.InterfaceType } else { "-" }
                Firmware  = if ($dk.FirmwareRevision) { $dk.FirmwareRevision } else { "-" }
                Serial    = if ($dk.SerialNumber) { $dk.SerialNumber.Trim() } else { "-" }
                SizeGB    = $szGB
                Health    = if ($dk.Status) { $dk.Status } else { "OK" }
                OpStatus  = if ($dk.Status) { $dk.Status } else { "OK" }
            }
        }
    }

    return [PSCustomObject]@{
        Cpu    = $cpuObj
        Board  = $boardObj
        Memory = [PSCustomObject]@{ TotalGB = $totalRamGB; Slots = $slotList }
        Gpus   = $gpuList
        Disks  = $diskList
    }
}

function Import-NugetDllInMemory {
    param(
        [string]$AssemblyName,
        [string]$LocalPath,
        [string]$NugetUrl,
        [string]$EntryPath
    )
    $existing = [System.AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq $AssemblyName } | Select-Object -First 1
    if ($existing) { return @{ Assembly = $existing; Mode = "Mem" } }

    if ($LocalPath -and (Test-Path -LiteralPath $LocalPath)) {
        $bytes = [System.IO.File]::ReadAllBytes($LocalPath)
        return @{ Assembly = [System.Reflection.Assembly]::Load($bytes); Mode = "Local" }
    }

    $tmpZip = Join-Path $env:TEMP ("cli-" + [guid]::NewGuid().ToString("N") + ".zip")
    $tmpDll = Join-Path $env:TEMP ("cli-" + [guid]::NewGuid().ToString("N") + ".dll")
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $NugetUrl -OutFile $tmpZip -UseBasicParsing -TimeoutSec 25
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [System.IO.Compression.ZipFile]::OpenRead($tmpZip)
        $entry = $zip.Entries | Where-Object { $_.FullName -eq $EntryPath } | Select-Object -First 1
        if (-not $entry) { $entry = $zip.Entries | Where-Object { $_.FullName -like "*$AssemblyName.dll" } | Select-Object -First 1 }
        if ($entry) {
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $tmpDll, $true)
            $zip.Dispose()
            $bytes = [System.IO.File]::ReadAllBytes($tmpDll)
            return @{ Assembly = [System.Reflection.Assembly]::Load($bytes); Mode = "Remoto" }
        }
        $zip.Dispose()
    }
    finally {
        Remove-Item -LiteralPath $tmpZip, $tmpDll -Force -ErrorAction SilentlyContinue
    }
    return $null
}

function Initialize-HardwareSensorEngine {
    $state = [PSCustomObject]@{
        Available = $false
        Computer  = $null
        Source    = "Indispon$([char]0x00ED)vel"
        Error     = ""
    }

    try {
        $libsDir = $null
        $cands = @()
        if ($PSScriptRoot) { $cands += (Join-Path $PSScriptRoot "libs") }
        if ($MyInvocation.MyCommand.Path) { $cands += (Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) "libs") }
        $cands += (Join-Path (Get-Location).Path "libs")
        foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath $c)) { $libsDir = $c; break } }

        $hidLocal = if ($libsDir) { Join-Path $libsDir "HidSharp.dll" } else { $null }
        $lhmLocal = if ($libsDir) { Join-Path $libsDir "LibreHardwareMonitorLib.dll" } else { $null }

        $hidRes = Import-NugetDllInMemory -AssemblyName "HidSharp" -LocalPath $hidLocal -NugetUrl "https://www.nuget.org/api/v2/package/HidSharp/2.1.0" -EntryPath "lib/net35/HidSharp.dll"
        if ($hidRes -and $hidRes.Assembly) {
            $script:HidSharpAsmRef = $hidRes.Assembly
            if (-not $script:HidResolveBound) {
                $script:HidResolveBound = $true
                [System.AppDomain]::CurrentDomain.add_AssemblyResolve({
                        param($sender, $args)
                        if ($args.Name -like "HidSharp*" -and $script:HidSharpAsmRef) { return $script:HidSharpAsmRef }
                        return $null
                    })
            }
        }

        $lhmRes = Import-NugetDllInMemory -AssemblyName "LibreHardwareMonitorLib" -LocalPath $lhmLocal -NugetUrl "https://www.nuget.org/api/v2/package/LibreHardwareMonitorLib/0.9.3" -EntryPath "lib/net472/LibreHardwareMonitorLib.dll"
        if ($lhmRes -and $lhmRes.Assembly) {
            $state.Source = if ($lhmRes.Mode -eq "Local") { "Local (libs)" } elseif ($lhmRes.Mode -eq "Remoto") { "Remoto (Mem$([char]0x00F3)ria / Limpo)" } else { "Em Mem$([char]0x00F3)ria" }
            $comp = $lhmRes.Assembly.CreateInstance("LibreHardwareMonitor.Hardware.Computer")
            if ($comp) {
                $comp.IsCpuEnabled = $true
                $comp.IsGpuEnabled = $true
                $comp.IsMotherboardEnabled = $true
                $comp.IsMemoryEnabled = $true
                $comp.IsStorageEnabled = $true
                $comp.IsControllerEnabled = $true
                $comp.Open()
                $state.Computer = $comp
                $state.Available = $true
            }
        }
    }
    catch {
        $state.Error = $_.Exception.Message
    }
    return $state
}

function Get-HardwareSensorsSnapshot {
    param(
        $Engine,
        [string]$Scope = "All"
    )

    if ($null -eq $script:WinCpuUtilCounter) {
        try {
            $script:WinCpuUtilCounter = New-Object System.Diagnostics.PerformanceCounter("Processor Information", "% Processor Utility", "_Total")
            [void]$script:WinCpuUtilCounter.NextValue()
        }
        catch {
            $script:WinCpuUtilCounter = $false
        }
    }
    $winCpuUtilVal = $null
    if ($script:WinCpuUtilCounter -and $script:WinCpuUtilCounter -ne $false) {
        try { $winCpuUtilVal = [math]::Round($script:WinCpuUtilCounter.NextValue(), 1) } catch {}
    }

    $snap = [PSCustomObject]@{
        CpuTemp      = $null
        CpuVoltage   = $null
        CpuPowerW    = $null
        CpuClockMHz  = $null
        CpuLoadPct   = $null
        CpuUtilPct   = $winCpuUtilVal
        MemUsedGB    = $null
        MemAvailGB   = $null
        MemLoadPct   = $null
        GpuName      = ""
        GpuTemp      = $null
        GpuLoadPct   = $null
        GpuClockMHz  = $null
        GpuMemMB     = $null
        DiskLoadPct  = $null
        DiskReadMBs  = $null
        DiskWriteMBs = $null
        DiskTemps    = @()
        FansRpm      = @()
    }


    if ($Scope -in @("All", "Disk")) {
        try {
            $dPerf = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'" -ErrorAction SilentlyContinue
            if ($dPerf) {
                $snap.DiskLoadPct = [math]::Min(100, [int]$dPerf.PercentDiskTime)
                $snap.DiskReadMBs = [math]::Round(([double]$dPerf.DiskReadBytesPersec / 1MB), 1)
                $snap.DiskWriteMBs = [math]::Round(([double]$dPerf.DiskWriteBytesPersec / 1MB), 1)
            }
        }
        catch {}
    }

    if (-not $Engine -or -not $Engine.Available -or -not $Engine.Computer) {
        if ($Scope -in @("All", "Memory")) {
            try {
                $osMem = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
                if ($osMem) {
                    $totKB = [double]$osMem.TotalVisibleMemorySize
                    $freeKB = [double]$osMem.FreePhysicalMemory
                    $usedKB = [math]::Max(0, $totKB - $freeKB)
                    $snap.MemUsedGB = [math]::Round($usedKB / 1MB, 2)
                    $snap.MemAvailGB = [math]::Round($freeKB / 1MB, 2)
                    if ($totKB -gt 0) { $snap.MemLoadPct = [math]::Round(($usedKB / $totKB) * 100, 1) }
                }
            }
            catch {}
        }
        return $snap
    }

    $cpuCoreTemps = @()
    $cpuClocks = @()

    $visitHw = {
        param($hw)
        $tName = "$($hw.HardwareType)"
        $needUpdate = ($Scope -eq "All") -or ($Scope -eq "Cpu" -and $tName -eq "Cpu") -or ($Scope -eq "Memory" -and $tName -eq "Memory") -or ($Scope -eq "Gpu" -and $tName -like "Gpu*") -or ($Scope -eq "Disk" -and $tName -eq "Storage")
        if (-not $needUpdate) { return }
        try { $hw.Update() } catch {}
        foreach ($s in $hw.Sensors) {
            if ($null -eq $s.Value) { continue }
            $val = [double]$s.Value
            $sType = "$($s.SensorType)"
            $sName = "$($s.Name)"

            if ($tName -eq "Cpu") {
                if ($sType -eq "Temperature") {
                    if ($sName -notmatch "Distance to TjMax") {
                        if ($sName -match "Package|Tctl|Tdie") {
                            $snap.CpuTemp = [math]::Round($val, 1)
                        }
                        elseif ($sName -eq "Core Max" -and $null -eq $snap.CpuTemp) {
                            $snap.CpuTemp = [math]::Round($val, 1)
                        }
                        elseif ($sName -match "^CPU Core #\d+$|^Core #\d+$") {
                            $cpuCoreTemps += $val
                        }
                    }
                }
                elseif ($sType -eq "Voltage" -and ($sName -match "Core|VID|CPU" -or $null -eq $snap.CpuVoltage)) {
                    $snap.CpuVoltage = [math]::Round($val, 3)
                }
                elseif ($sType -eq "Power" -and $sName -match "Package|CPU" -and $val -gt 0.1) {
                    $snap.CpuPowerW = [math]::Round($val, 1)
                }
                elseif ($sType -eq "Clock" -and $sName -match "Core" -and $val -gt 0) {
                    $cpuClocks += $val
                }
                elseif ($sType -eq "Load" -and $sName -eq "CPU Total") {
                    $snap.CpuLoadPct = [math]::Round($val, 1)
                }

            }
            elseif ($tName -eq "Memory") {
                if ($sType -eq "Data" -and $sName -eq "Memory Used") { $snap.MemUsedGB = [math]::Round($val, 2) }
                elseif ($sType -eq "Data" -and $sName -eq "Memory Available") { $snap.MemAvailGB = [math]::Round($val, 2) }
                elseif ($sType -eq "Load" -and $sName -eq "Memory") { $snap.MemLoadPct = [math]::Round($val, 1) }
            }
            elseif ($tName -like "Gpu*") {
                if (-not $snap.GpuName) { $snap.GpuName = $hw.Name }
                if ($sType -eq "Temperature" -and $null -eq $snap.GpuTemp) { $snap.GpuTemp = [math]::Round($val, 1) }
                if ($sType -eq "Load" -and $sName -match "Core|D3D 3D" -and $null -eq $snap.GpuLoadPct) { $snap.GpuLoadPct = [math]::Round($val, 1) }
                if ($sType -eq "Clock" -and $sName -match "Core" -and $val -gt 0 -and $null -eq $snap.GpuClockMHz) { $snap.GpuClockMHz = [math]::Round($val, 0) }
                if ($sType -eq "SmallData" -and $sName -match "D3D Dedicated Memory Used|GPU Memory Used|D3D Shared Memory Used" -and $null -eq $snap.GpuMemMB) { $snap.GpuMemMB = [math]::Round($val, 0) }
            }
            elseif ($tName -eq "Storage") {
                if ($sType -eq "Temperature" -and $sName -notmatch "Warning|Critical") {
                    $snap.DiskTemps += "$($hw.Name): $([math]::Round($val, 0))$([char]0x00B0)C"
                }
            }

            if ($sType -eq "Fan" -and $val -gt 0) {
                $snap.FansRpm += "$sName : $([math]::Round($val, 0)) RPM"
            }
        }
        foreach ($sub in $hw.SubHardware) { & $visitHw $sub }
    }

    foreach ($hw in $Engine.Computer.Hardware) { & $visitHw $hw }

    if ($Scope -in @("All", "Cpu")) {
        if ($null -eq $snap.CpuTemp -and $cpuCoreTemps.Count -gt 0) {
            $snap.CpuTemp = [math]::Round((($cpuCoreTemps | Measure-Object -Maximum).Maximum), 1)
        }
        if ($cpuClocks.Count -gt 0) {
            $snap.CpuClockMHz = [math]::Round((($cpuClocks | Measure-Object -Average).Average), 0)
        }
        else {
            try {
                $pPerf = Get-CimInstance -ClassName Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'" -ErrorAction SilentlyContinue
                if (-not $script:BaseCpuMHz) {
                    $script:BaseCpuMHz = [int](Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1).MaxClockSpeed
                }
                if ($pPerf -and $pPerf.PercentProcessorPerformance -gt 0 -and $script:BaseCpuMHz -gt 0) {
                    $snap.CpuClockMHz = [math]::Round(($script:BaseCpuMHz * ($pPerf.PercentProcessorPerformance / 100.0)), 0)
                }
            }
            catch {}
        }
    }
    return $snap
}

function Start-CpuStressWorkers {
    param([int]$ThreadCount = 1)
    $sync = [hashtable]::Synchronized(@{ Stop = $false })
    $workers = @()
    $n = [math]::Max(1, $ThreadCount)
    for ($i = 0; $i -lt $n; $i++) {
        $rs = [runspacefactory]::CreateRunspace()
        $rs.Open()
        $rs.SessionStateProxy.SetVariable("SyncFlag", $sync)
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        [void]$ps.AddScript({
                $x = 1.0001
                while (-not $SyncFlag.Stop) {
                    for ($k = 0; $k -lt 50000; $k++) {
                        $x = [Math]::Sqrt($x + 1.234567) * [Math]::Sin($x) + 1.5
                        if ($x -gt 10000) { $x = 1.0001 }
                    }
                }
            })
        $ar = $ps.BeginInvoke()
        $workers += [PSCustomObject]@{ Runspace = $rs; PS = $ps; Async = $ar }
    }
    return [PSCustomObject]@{ Sync = $sync; Workers = $workers; Threads = $n }
}

function Stop-CpuStressWorkers {
    param($StressHandle)
    if (-not $StressHandle) { return }
    try { $StressHandle.Sync.Stop = $true } catch {}
    foreach ($w in $StressHandle.Workers) {
        try { $w.PS.Stop() } catch {}
        try { $w.PS.Dispose() } catch {}
        try { $w.Runspace.Close() } catch {}
        try { $w.Runspace.Dispose() } catch {}
    }
}

# ==============================================================================
# INTERFACE GRÁFICA MODERNA (2 ABAS: BACKUP | RESTAURAR DRIVERS)
# ==============================================================================

function Show-DriverBackupGUI {
    $isAdmin = Test-IsAdministrator
    $sysMeta = Get-SystemMetadata

    if (-not $isAdmin) {
        Request-AdminElevation
        return
    }

    try {
        Clear-Host
        Write-Host "============================================================" -ForegroundColor Cyan
        Write-Host "  $($script:ToolName) v$($script:ToolVersion) - Interface Gr$([char]0x00E1)fica Ativa" -ForegroundColor Cyan
        Write-Host "============================================================" -ForegroundColor Cyan
        Write-Host ""
        Write-Host "  Esta janela do PowerShell mant$([char]0x00E9)m a interface do sistema em execu$([char]0x00E7)$([char]0x00E3)o." -ForegroundColor Gray
        Write-Host "  Mantenha-a aberta caso esteja vis$([char]0x00ED)vel; ela ser$([char]0x00E1) fechada automaticamente" -ForegroundColor Gray
        Write-Host "  assim que voc$([char]0x00EA) fechar a janela do $($script:ToolName)." -ForegroundColor Gray
        Write-Host ""
        $consolePtr = [Win32Helper]::GetConsoleWindow()
        if ($consolePtr -ne [IntPtr]::Zero) {
            [Win32Helper]::ShowWindow($consolePtr, [Win32Helper]::SW_HIDE) | Out-Null
        }
    }
    catch {}

    $script:AllStyledCombos = New-Object System.Collections.ArrayList
    $script:CurrentTabIndex = $script:InitialTabIndex
    $script:CurrentHwSubTab = 1
    $script:IsDarkMode = switch ($script:ThemeChoiceIndex) {
        1 { $true }
        2 { $false }
        default { Test-WindowsDarkMode }
    }

    $getPalette = {
        param([bool]$Dark)
        if ($Dark) {
            return @{
                Main    = [System.Drawing.Color]::FromArgb(24, 24, 28)
                Card    = [System.Drawing.Color]::FromArgb(36, 36, 42)
                Input   = [System.Drawing.Color]::FromArgb(48, 48, 56)
                Console = [System.Drawing.Color]::FromArgb(16, 16, 20)
                Text    = [System.Drawing.Color]::FromArgb(242, 242, 247)
                Muted   = [System.Drawing.Color]::FromArgb(175, 175, 190)
                Border  = [System.Drawing.Color]::FromArgb(75, 75, 88)
                Accent  = [System.Drawing.Color]::FromArgb(0, 120, 215)
                Ok      = [System.Drawing.Color]::FromArgb(52, 199, 122)
            }
        }
        else {
            return @{
                Main    = [System.Drawing.Color]::FromArgb(243, 243, 247)
                Card    = [System.Drawing.Color]::FromArgb(255, 255, 255)
                Input   = [System.Drawing.Color]::FromArgb(248, 248, 252)
                Console = [System.Drawing.Color]::FromArgb(250, 250, 252)
                Text    = [System.Drawing.Color]::FromArgb(24, 24, 28)
                Muted   = [System.Drawing.Color]::FromArgb(95, 95, 108)
                Border  = [System.Drawing.Color]::FromArgb(200, 200, 212)
                Accent  = [System.Drawing.Color]::FromArgb(0, 103, 192)
                Ok      = [System.Drawing.Color]::FromArgb(16, 137, 62)
            }
        }
    }

    $isDark = $script:IsDarkMode
    $pal = & $getPalette -Dark $isDark
    $bgMain = $pal.Main; $bgCard = $pal.Card; $bgInput = $pal.Input; $bgConsole = $pal.Console
    $fgText = $pal.Text; $fgMuted = $pal.Muted; $borderCol = $pal.Border; $accent = $pal.Accent; $accentOk = $pal.Ok

    $fontTitle = New-Object System.Drawing.Font("Segoe UI", 13, [System.Drawing.FontStyle]::Bold)
    $fontSec = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $fontNorm = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Regular)
    $fontMono = New-Object System.Drawing.Font("Consolas", 9, [System.Drawing.FontStyle]::Regular)

    # Janela Principal
    $form = New-Object System.Windows.Forms.Form
    $form.Text = "$($script:ToolName) v$($script:ToolVersion)"
    $form.Size = New-Object System.Drawing.Size(920, 744)
    $form.StartPosition = "CenterScreen"
    $form.FormBorderStyle = "FixedSingle"
    $form.MaximizeBox = $false
    $form.BackColor = $bgMain
    $form.ForeColor = $fgText
    $form.Font = $fontNorm

    $form.Add_HandleCreated({
            if ($isDark) {
                try {
                    $val = 1
                    [Win32Helper]::DwmSetWindowAttribute($form.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null
                }
                catch {}
            }
        })
	
    $form.Add_Paint({
            param($sender, $e)
            $pen = New-Object System.Drawing.Pen($borderCol, 1)
            $e.Graphics.DrawRectangle($pen, 0, 0, ($sender.ClientSize.Width - 1), ($sender.ClientSize.Height - 1))
            $pen.Dispose()
        })

    # --- CABEÇALHO GLOBAL ---
    $pnlHeader = New-Object System.Windows.Forms.Panel
    $pnlHeader.Location = New-Object System.Drawing.Point(16, 12)
    $pnlHeader.Size = New-Object System.Drawing.Size(872, 70)
    $pnlHeader.BackColor = $bgCard
    $form.Controls.Add($pnlHeader)

    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Text = "$($script:ToolName)  v$($script:ToolVersion)"
    $lblTitle.Font = $fontTitle
    $lblTitle.ForeColor = $fgText
    $lblTitle.Location = New-Object System.Drawing.Point(14, 8)
    $lblTitle.AutoSize = $true
    $pnlHeader.Controls.Add($lblTitle)

    $cmbTheme = New-StyledComboBox -X 516 -Y 10 -Width 172 -Height 24 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbTheme.AddItems(@("Tema: Autom$([char]0x00E1)tico", "Tema: Escuro", "Tema: Claro"))
    $cmbTheme.SetIndex($script:ThemeChoiceIndex)
    $pnlHeader.Controls.Add($cmbTheme.Control)

    $lblBadge = New-Object System.Windows.Forms.Label
    $lblBadge.Text = "Administrador [OK]"
    $lblBadge.ForeColor = $accentOk
    $lblBadge.Font = $fontSec
    $lblBadge.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblBadge.Location = New-Object System.Drawing.Point(698, 12)
    $lblBadge.Size = New-Object System.Drawing.Size(160, 22)
    $pnlHeader.Controls.Add($lblBadge)

    $lblSysInfo = New-Object System.Windows.Forms.Label
    $lblSysInfo.Text = "$($sysMeta.OSCaption) (Build $($sysMeta.OSBuild) | $($sysMeta.Architecture))  |  $($sysMeta.Manufacturer) $($sysMeta.Model)"
    $lblSysInfo.ForeColor = $fgMuted
    $lblSysInfo.Location = New-Object System.Drawing.Point(14, 40)
    $lblSysInfo.Size = New-Object System.Drawing.Size(844, 20)
    $pnlHeader.Controls.Add($lblSysInfo)

    # --- BARRA DE NAVEGAÇÃO (2 ABAS) ---
    $btnTab1 = New-Object System.Windows.Forms.Button
    $btnTab1.Text = "Backup"
    $btnTab1.Location = New-Object System.Drawing.Point(16, 90)
    $btnTab1.Size = New-Object System.Drawing.Size(139, 32)
    $btnTab1.FlatStyle = "Flat"; $btnTab1.FlatAppearance.BorderSize = 0; $btnTab1.Font = $fontSec
    $form.Controls.Add($btnTab1)

    $btnTab2 = New-Object System.Windows.Forms.Button
    $btnTab2.Text = "Restaurar"
    $btnTab2.Location = New-Object System.Drawing.Point(163, 90)
    $btnTab2.Size = New-Object System.Drawing.Size(139, 32)
    $btnTab2.FlatStyle = "Flat"; $btnTab2.FlatAppearance.BorderSize = 0; $btnTab2.Font = $fontSec
    $form.Controls.Add($btnTab2)

    $btnTab3 = New-Object System.Windows.Forms.Button
    $btnTab3.Text = "Otimiza$([char]0x00E7)$([char]0x00E3)o"
    $btnTab3.Location = New-Object System.Drawing.Point(310, 90)
    $btnTab3.Size = New-Object System.Drawing.Size(139, 32)
    $btnTab3.FlatStyle = "Flat"; $btnTab3.FlatAppearance.BorderSize = 0; $btnTab3.Font = $fontSec
    $form.Controls.Add($btnTab3)

    $btnTab4 = New-Object System.Windows.Forms.Button
    $btnTab4.Text = "Interface"
    $btnTab4.Location = New-Object System.Drawing.Point(457, 90)
    $btnTab4.Size = New-Object System.Drawing.Size(139, 32)
    $btnTab4.FlatStyle = "Flat"; $btnTab4.FlatAppearance.BorderSize = 0; $btnTab4.Font = $fontSec
    $form.Controls.Add($btnTab4)

    $btnTab5 = New-Object System.Windows.Forms.Button
    $btnTab5.Text = "Sistema"
    $btnTab5.Location = New-Object System.Drawing.Point(604, 90)
    $btnTab5.Size = New-Object System.Drawing.Size(139, 32)
    $btnTab5.FlatStyle = "Flat"; $btnTab5.FlatAppearance.BorderSize = 0; $btnTab5.Font = $fontSec
    $form.Controls.Add($btnTab5)

    $btnTab6 = New-Object System.Windows.Forms.Button
    $btnTab6.Text = "Hardware"
    $btnTab6.Location = New-Object System.Drawing.Point(751, 90)
    $btnTab6.Size = New-Object System.Drawing.Size(137, 32)
    $btnTab6.FlatStyle = "Flat"; $btnTab6.FlatAppearance.BorderSize = 0; $btnTab6.Font = $fontSec
    $form.Controls.Add($btnTab6)

    $tabPanel1 = New-Object System.Windows.Forms.Panel
    $tabPanel1.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel1.Size = New-Object System.Drawing.Size(872, 554)
    $tabPanel1.BackColor = $bgMain
    $form.Controls.Add($tabPanel1)

    $tabPanel2 = New-Object System.Windows.Forms.Panel
    $tabPanel2.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel2.Size = New-Object System.Drawing.Size(872, 554)
    $tabPanel2.BackColor = $bgMain
    $tabPanel2.Visible = $false
    $form.Controls.Add($tabPanel2)

    $tabPanel3 = New-Object System.Windows.Forms.Panel
    $tabPanel3.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel3.Size = New-Object System.Drawing.Size(872, 554)
    $tabPanel3.BackColor = $bgMain
    $tabPanel3.Visible = $false
    $form.Controls.Add($tabPanel3)

    $tabPanel4 = New-Object System.Windows.Forms.Panel
    $tabPanel4.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel4.Size = New-Object System.Drawing.Size(872, 554)
    $tabPanel4.BackColor = $bgMain
    $tabPanel4.Visible = $false
    $form.Controls.Add($tabPanel4)

    $tabPanel5 = New-Object System.Windows.Forms.Panel
    $tabPanel5.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel5.Size = New-Object System.Drawing.Size(872, 554)
    $tabPanel5.BackColor = $bgMain
    $tabPanel5.Visible = $false
    $form.Controls.Add($tabPanel5)

    $tabPanel6 = New-Object System.Windows.Forms.Panel
    $tabPanel6.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel6.Size = New-Object System.Drawing.Size(872, 554)
    $tabPanel6.BackColor = $bgMain
    $tabPanel6.Visible = $false
    $form.Controls.Add($tabPanel6)

    # Metadados compartilhados
    $autoTag = if ($sysMeta.OSCaption -match "Windows 11") { "win-11" }
    elseif ($sysMeta.OSCaption -match "Windows 10") { "win-10" }
    else { ConvertTo-SafeFileName -Name $sysMeta.OSCaption }
    $safeBrand = ConvertTo-SafeFileName -Name $sysMeta.Manufacturer
    $safeModel = ConvertTo-SafeFileName -Name $sysMeta.Model
    $drives = Get-AvailableDrives
    $driveLabels = @($drives | ForEach-Object { $_.Label })
    $defaultIdx = 0
    for ($i = 0; $i -lt $drives.Count; $i++) {
        if (-not $drives[$i].IsSys -and $defaultIdx -eq 0) { $defaultIdx = $i }
    }
    $sysDrive = $env:SystemDrive.TrimEnd('\')

    # ==========================================================================
    # ABA 1: BACKUP (COMPLETO OU PERSONALIZADO + NOMES LEGÍVEIS)
    # ==========================================================================
    $pnlTop1 = New-Object System.Windows.Forms.Panel
    $pnlTop1.Location = New-Object System.Drawing.Point(0, 0)
    $pnlTop1.Size = New-Object System.Drawing.Size(872, 132)
    $pnlTop1.BackColor = $bgCard
    $tabPanel1.Controls.Add($pnlTop1)

    $lblDest1 = New-Object System.Windows.Forms.Label
    $lblDest1.Text = "1. Perfil / Sistema Alvo e Destino"
    $lblDest1.Font = $fontSec; $lblDest1.ForeColor = $fgText
    $lblDest1.Location = New-Object System.Drawing.Point(14, 10); $lblDest1.AutoSize = $true
    $pnlTop1.Controls.Add($lblDest1)

    $cmbProfile1 = New-StyledComboBox -X 14 -Y 36 -Width 228 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbProfile1.AddItems(@("Detectar automaticamente", "Windows 11", "Windows 10", "Personalizado..."))
    $cmbProfile1.SetIndex(0)
    $pnlTop1.Controls.Add($cmbProfile1.Control)

    $txtCustom1 = New-Object System.Windows.Forms.TextBox
    $txtCustom1.BackColor = $bgInput; $txtCustom1.ForeColor = $fgText; $txtCustom1.BorderStyle = "FixedSingle"
    $txtCustom1.Location = New-Object System.Drawing.Point(248, 37); $txtCustom1.Size = New-Object System.Drawing.Size(102, 26)
    $txtCustom1.Visible = $false
    $pnlTop1.Controls.Add($txtCustom1)

    $cmbDrive1 = New-StyledComboBox -X 356 -Y 36 -Width 384 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbDrive1.AddItems($driveLabels)
    if ($cmbDrive1.Items.Count -gt 0) { $cmbDrive1.SetIndex($defaultIdx) }
    $pnlTop1.Controls.Add($cmbDrive1.Control)

    $btnBrowse1 = New-Object System.Windows.Forms.Button
    $btnBrowse1.Text = "Procurar..."; $btnBrowse1.BackColor = $bgInput; $btnBrowse1.ForeColor = $fgText
    $btnBrowse1.FlatStyle = "Flat"; $btnBrowse1.FlatAppearance.BorderColor = $borderCol
    $btnBrowse1.Location = New-Object System.Drawing.Point(750, 35); $btnBrowse1.Size = New-Object System.Drawing.Size(108, 28)
    $pnlTop1.Controls.Add($btnBrowse1)

    $lblFinalPath1 = New-Object System.Windows.Forms.Label
    $lblFinalPath1.ForeColor = $accent; $lblFinalPath1.Location = New-Object System.Drawing.Point(14, 68); $lblFinalPath1.Size = New-Object System.Drawing.Size(844, 20)
    $pnlTop1.Controls.Add($lblFinalPath1)

    $lblCat1 = New-Object System.Windows.Forms.Label
    $lblCat1.Text = "Categoria:"; $lblCat1.ForeColor = $fgMuted; $lblCat1.Location = New-Object System.Drawing.Point(14, 98); $lblCat1.AutoSize = $true
    $pnlTop1.Controls.Add($lblCat1)

    $cmbCat1 = New-StyledComboBox -X 94 -Y 94 -Width 148 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbCat1.AddItems(@("Todos", "V$([char]0x00ED)deo", "Rede", "$([char]0x00C1)udio", "Bluetooth", "Outros"))
    $cmbCat1.SetIndex(0)
    $pnlTop1.Controls.Add($cmbCat1.Control)

    $btnMarkAll1 = New-Object System.Windows.Forms.Button
    $btnMarkAll1.Text = "Marcar Todos"; $btnMarkAll1.BackColor = $bgInput; $btnMarkAll1.ForeColor = $fgText
    $btnMarkAll1.FlatStyle = "Flat"; $btnMarkAll1.FlatAppearance.BorderColor = $borderCol
    $btnMarkAll1.Location = New-Object System.Drawing.Point(254, 93); $btnMarkAll1.Size = New-Object System.Drawing.Size(112, 28)
    $pnlTop1.Controls.Add($btnMarkAll1)

    $btnUnmarkAll1 = New-Object System.Windows.Forms.Button
    $btnUnmarkAll1.Text = "Desmarcar Todos"; $btnUnmarkAll1.BackColor = $bgInput; $btnUnmarkAll1.ForeColor = $fgText
    $btnUnmarkAll1.FlatStyle = "Flat"; $btnUnmarkAll1.FlatAppearance.BorderColor = $borderCol
    $btnUnmarkAll1.Location = New-Object System.Drawing.Point(374, 93); $btnUnmarkAll1.Size = New-Object System.Drawing.Size(142, 28)
    $pnlTop1.Controls.Add($btnUnmarkAll1)

    $lblCount1 = New-Object System.Windows.Forms.Label
    $lblCount1.Text = "Selecionados: 0"; $lblCount1.ForeColor = $accentOk; $lblCount1.Font = $fontSec
    $lblCount1.Location = New-Object System.Drawing.Point(528, 98); $lblCount1.AutoSize = $true
    $pnlTop1.Controls.Add($lblCount1)

    $chkList1 = New-Object System.Windows.Forms.CheckedListBox
    $chkList1.Location = New-Object System.Drawing.Point(0, 140)
    $chkList1.Size = New-Object System.Drawing.Size(872, 186)
    $chkList1.BackColor = $bgConsole; $chkList1.ForeColor = $fgText
    $chkList1.BorderStyle = "FixedSingle"; $chkList1.CheckOnClick = $true
    $tabPanel1.Controls.Add($chkList1)

    $lblLoading1 = New-Object System.Windows.Forms.Label
    $lblLoading1.Text = "Carregando drivers do sistema... Aguarde..."
    $lblLoading1.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
    $lblLoading1.ForeColor = $accent
    $lblLoading1.BackColor = $bgConsole
    $lblLoading1.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblLoading1.Location = New-Object System.Drawing.Point(10, 195)
    $lblLoading1.Size = New-Object System.Drawing.Size(852, 60)
    $lblLoading1.Visible = $false
    $tabPanel1.Controls.Add($lblLoading1)
    $lblLoading1.BringToFront()

    $btnLoadDrivers1 = New-Object System.Windows.Forms.Button
    $btnLoadDrivers1.Text = "Carregar Lista de Drivers"
    $btnLoadDrivers1.BackColor = $accent
    $btnLoadDrivers1.ForeColor = [System.Drawing.Color]::White
    $btnLoadDrivers1.Font = $fontSec
    $btnLoadDrivers1.FlatStyle = "Flat"
    $btnLoadDrivers1.FlatAppearance.BorderSize = 0
    $btnLoadDrivers1.Location = New-Object System.Drawing.Point(306, 213)
    $btnLoadDrivers1.Size = New-Object System.Drawing.Size(260, 40)
    $tabPanel1.Controls.Add($btnLoadDrivers1)
    $btnLoadDrivers1.BringToFront()

    $pnlOpts1 = New-Object System.Windows.Forms.Panel
    $pnlOpts1.Location = New-Object System.Drawing.Point(0, 334)
    $pnlOpts1.Size = New-Object System.Drawing.Size(872, 62)
    $pnlOpts1.BackColor = $bgCard
    $tabPanel1.Controls.Add($pnlOpts1)

    $chkOpen1 = New-Object System.Windows.Forms.CheckBox
    $chkOpen1.Text = "Abrir pasta automaticamente ao concluir"
    $chkOpen1.ForeColor = $fgText; $chkOpen1.Location = New-Object System.Drawing.Point(14, 10); $chkOpen1.AutoSize = $true
    $pnlOpts1.Controls.Add($chkOpen1)

    $chkWarn1 = New-Object System.Windows.Forms.CheckBox
    $chkWarn1.Text = "Alertar se o destino estiver na unidade do sistema ($($env:SystemDrive))"
    $chkWarn1.ForeColor = $fgText; $chkWarn1.Checked = $true; $chkWarn1.Location = New-Object System.Drawing.Point(14, 34); $chkWarn1.AutoSize = $true
    $pnlOpts1.Controls.Add($chkWarn1)

    $btnStart1 = New-Object System.Windows.Forms.Button
    $btnStart1.Text = "Iniciar Backup"; $btnStart1.BackColor = $accent; $btnStart1.ForeColor = [System.Drawing.Color]::White
    $btnStart1.Font = $fontSec; $btnStart1.FlatStyle = "Flat"; $btnStart1.FlatAppearance.BorderSize = 0
    $btnStart1.Location = New-Object System.Drawing.Point(0, 404); $btnStart1.Size = New-Object System.Drawing.Size(200, 36)
    $tabPanel1.Controls.Add($btnStart1)

    $btnOpen1 = New-Object System.Windows.Forms.Button
    $btnOpen1.Text = "Abrir Pasta"; $btnOpen1.BackColor = $bgInput; $btnOpen1.ForeColor = $fgText
    $btnOpen1.FlatStyle = "Flat"; $btnOpen1.FlatAppearance.BorderColor = $borderCol
    $btnOpen1.Location = New-Object System.Drawing.Point(212, 404); $btnOpen1.Size = New-Object System.Drawing.Size(120, 36); $btnOpen1.Visible = $false
    $tabPanel1.Controls.Add($btnOpen1)

    $btnInfo1 = New-Object System.Windows.Forms.Button
    $btnInfo1.Text = "Ver Informa$([char]0x00E7)$([char]0x00F5)es"; $btnInfo1.BackColor = $bgInput; $btnInfo1.ForeColor = $fgText
    $btnInfo1.FlatStyle = "Flat"; $btnInfo1.FlatAppearance.BorderColor = $borderCol
    $btnInfo1.Location = New-Object System.Drawing.Point(344, 404); $btnInfo1.Size = New-Object System.Drawing.Size(155, 36); $btnInfo1.Visible = $false
    $tabPanel1.Controls.Add($btnInfo1)

    $progBg1 = New-Object System.Windows.Forms.Panel
    $progBg1.Location = New-Object System.Drawing.Point(0, 448); $progBg1.Size = New-Object System.Drawing.Size(872, 8); $progBg1.BackColor = $bgInput
    $tabPanel1.Controls.Add($progBg1)

    $progFill1 = New-Object System.Windows.Forms.Panel
    $progFill1.Location = New-Object System.Drawing.Point(0, 0); $progFill1.Size = New-Object System.Drawing.Size(0, 8); $progFill1.BackColor = $accent
    $progBg1.Controls.Add($progFill1)

    $txtOut1 = New-Object System.Windows.Forms.TextBox
    $txtOut1.Multiline = $true; $txtOut1.ReadOnly = $true; $txtOut1.ScrollBars = "None"
    $txtOut1.BackColor = $bgConsole; $txtOut1.ForeColor = $fgText; $txtOut1.Font = $fontMono; $txtOut1.BorderStyle = "FixedSingle"
    $txtOut1.Location = New-Object System.Drawing.Point(0, 462); $txtOut1.Size = New-Object System.Drawing.Size(872, 88)
    $txtOut1.Text = "Carregando drivers do sistema..."
    $txtOut1.Add_TextChanged({
            $lines = $txtOut1.Lines.Count
            $txtOut1.ScrollBars = if ($lines -gt 4) { "Vertical" } else { "None" }
        })
    $tabPanel1.Controls.Add($txtOut1)

    $script:CustomPath1 = $null; $script:AllDrivers1 = @(); $script:CheckedMap1 = @{}
    $script:LastDest1 = $null; $script:LastInfo1 = $null

    $getTag1 = {
        switch ($cmbProfile1.SelectedIndex) {
            0 { return $autoTag }; 1 { return "win-11" }; 2 { return "win-10" }; 3 { return (ConvertTo-SafeFileName -Name $txtCustom1.Text) }
        }
    }
    $getFinalPath1 = {
        $folderName = "$(& $getTag1)_${safeBrand}_${safeModel}"
        if (-not [string]::IsNullOrWhiteSpace($script:CustomPath1)) { return (Join-Path -Path $script:CustomPath1 -ChildPath $folderName) }
        if ($cmbDrive1.SelectedIndex -ge 0 -and $drives.Count -gt 0) { return "$($drives[$cmbDrive1.SelectedIndex].DriveID)\Backup_Drivers\$folderName" }
        return "D:\Backup_Drivers\$folderName"
    }
    $updatePrev1 = { $lblFinalPath1.Text = "Destino final: $(& $getFinalPath1)" }
    $cmbProfile1.OnSelect({ $isC = ($cmbProfile1.SelectedIndex -eq 3); $txtCustom1.Visible = $isC; if ($isC) { $txtCustom1.Focus() }; & $updatePrev1 })
    $txtCustom1.Add_TextChanged({ & $updatePrev1 })
    $cmbDrive1.OnSelect({ $script:CustomPath1 = $null; & $updatePrev1 })
    $btnBrowse1.Add_Click({
            $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
            $fbd.Description = "Selecione a pasta onde o backup de drivers ser$([char]0x00E1) salvo"
            if ($fbd.ShowDialog() -eq "OK") { $script:CustomPath1 = $fbd.SelectedPath; & $updatePrev1 }
        })
    & $updatePrev1

    $refreshList1 = {
        $chkList1.Items.Clear()
        $catFilter = $cmbCat1.SelectedItem.ToString()
        foreach ($d in $script:AllDrivers1) {
            if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) {
                $isChk = [bool]($script:CheckedMap1[$d.OriginalPath])
                $chkList1.Items.Add($d.DisplayLabel, $isChk) | Out-Null
            }
        }
        $selTotal = ($script:CheckedMap1.Values | Where-Object { $_ -eq $true }).Count
        $lblCount1.Text = "Selecionados: $selTotal"
    }

    $chkList1.Add_ItemCheck({
            param($s, $e)
            $label = $chkList1.Items[$e.Index].ToString()
            $drvObj = $script:AllDrivers1 | Where-Object { $_.DisplayLabel -eq $label } | Select-Object -First 1
            if ($drvObj) { $script:CheckedMap1[$drvObj.OriginalPath] = ($e.NewValue -eq [System.Windows.Forms.CheckState]::Checked) }
            $selTotal = ($script:CheckedMap1.Values | Where-Object { $_ -eq $true }).Count
            $lblCount1.Text = "Selecionados: $selTotal"
        })
    $cmbCat1.OnSelect({ & $refreshList1 })
    $btnMarkAll1.Add_Click({
            $catFilter = $cmbCat1.SelectedItem.ToString()
            foreach ($d in $script:AllDrivers1) { if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) { $script:CheckedMap1[$d.OriginalPath] = $true } }
            & $refreshList1
        })
    $btnUnmarkAll1.Add_Click({
            $catFilter = $cmbCat1.SelectedItem.ToString()
            foreach ($d in $script:AllDrivers1) { if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) { $script:CheckedMap1[$d.OriginalPath] = $false } }
            & $refreshList1
        })

    $btnOpen1.Add_Click({ if ($script:LastDest1 -and (Test-Path -LiteralPath $script:LastDest1)) { Start-Process "explorer.exe" "`"$($script:LastDest1)`"" } })
    $btnInfo1.Add_Click({ if ($script:LastInfo1 -and (Test-Path -LiteralPath $script:LastInfo1)) { Start-Process "notepad.exe" "`"$($script:LastInfo1)`"" } })

    $btnStart1.Add_Click({
            $selectedDrivers = $script:AllDrivers1 | Where-Object { $script:CheckedMap1[$_.OriginalPath] -eq $true }
            if (-not $selectedDrivers -or @($selectedDrivers).Count -eq 0) {
                [System.Windows.Forms.MessageBox]::Show("Marque pelo menos um driver para exportar.", "Aviso", "OK", "Information") | Out-Null; return
            }

            $destPath = & $getFinalPath1
            $rootDrive = [System.IO.Path]::GetPathRoot($destPath).TrimEnd('\')
            if ($chkWarn1.Checked -and ($rootDrive -ieq $sysDrive)) {
                $c = [System.Windows.Forms.MessageBox]::Show("O destino '$destPath' est$([char]0x00E1) na unidade do sistema ($sysDrive\). Continuar mesmo assim?", "Aviso Pr$([char]0x00E9)-Formata$([char]0x00E7)$([char]0x00E3)o", "YesNo", "Warning")
                if ($c -ne "Yes") { return }
            }

            if (Test-Path -LiteralPath $destPath) {
                $msgExist = "J$([char]0x00E1) existe um backup nesta pasta:`n$destPath`n`n[SIM] = Atualizar/Sobrescrever nesta pasta`n[N$([char]0x00C3)O] = Criar nova pasta numerada (ex.: _2)`n[CANCELAR] = Voltar"
                $ans = [System.Windows.Forms.MessageBox]::Show($msgExist, "Pasta de Backup J$([char]0x00E1) Existe", "YesNoCancel", "Question")
                if ($ans -eq [System.Windows.Forms.DialogResult]::Cancel) { return }
                if ($ans -eq [System.Windows.Forms.DialogResult]::No) {
                    $baseDest = $destPath
                    $n = 2
                    while (Test-Path -LiteralPath "${baseDest}_${n}") { $n++ }
                    $destPath = "${baseDest}_${n}"
                }
            }

            try { if (-not (Test-Path -LiteralPath $destPath)) { New-Item -ItemType Directory -Path $destPath -Force | Out-Null } }
            catch { [System.Windows.Forms.MessageBox]::Show("Erro ao criar pasta: $($_.Exception.Message)", "Erro", "OK", "Error") | Out-Null; return }

            $startTime = Get-Date
            $copied = 0
            $totalSel = @($selectedDrivers).Count
            $exportedNames = @()
            $usedNames = @{}

            $progFill1.Width = 0
            $btnStart1.Enabled = $false; $btnBrowse1.Enabled = $false; $btnOpen1.Visible = $false; $btnInfo1.Visible = $false
            $txtOut1.Text = "Exportando $totalSel pacote(s) de driver... Aguarde..."
            [System.Windows.Forms.Application]::DoEvents()

            foreach ($d in $selectedDrivers) {
                $srcFolder = Split-Path -Path $d.OriginalPath -Parent
                if (Test-Path -LiteralPath $srcFolder) {
                    $catSafe = ConvertTo-SafeFileName -Name $d.Category
                    $provSafe = ConvertTo-SafeFileName -Name $d.Provider
                    $infSafe = ConvertTo-SafeFileName -Name $d.InfBase
                    $baseFolder = "${catSafe}_${provSafe}_${infSafe}"
                    if ($baseFolder.Length -gt 65) { $baseFolder = $baseFolder.Substring(0, 65).TrimEnd('_') }

                    $finalPkgName = $baseFolder
                    $suffix = 2
                    while ($usedNames.ContainsKey($finalPkgName.ToLower())) {
                        $finalPkgName = "${baseFolder}_${suffix}"
                        $suffix++
                    }
                    $usedNames[$finalPkgName.ToLower()] = $true

                    $targetPkg = Join-Path -Path $destPath -ChildPath $finalPkgName
                    Copy-Item -LiteralPath $srcFolder -Destination $targetPkg -Recurse -Force -ErrorAction SilentlyContinue
                    $copied++
                    $exportedNames += "  - $($d.DisplayLabel)  ->  $finalPkgName"
                    $progFill1.Width = [int]($progBg1.Width * ($copied / [math]::Max($totalSel, 1)))
                    [System.Windows.Forms.Application]::DoEvents()
                }
            }

            $btnStart1.Enabled = $true; $btnBrowse1.Enabled = $true
            $duration = [math]::Round(((Get-Date) - $startTime).TotalSeconds, 1)
            $allFiles = Get-ChildItem -LiteralPath $destPath -Recurse -File -ErrorAction SilentlyContinue
            $totalBytes = if ($allFiles) { ($allFiles | Measure-Object -Property Length -Sum).Sum } else { 0 }
            $totalMB = [math]::Round(($totalBytes / 1MB), 2)

            $script:LastDest1 = $destPath
            $script:LastInfo1 = Join-Path -Path $destPath -ChildPath "info-backup.txt"

            $fullProfile1 = switch ($cmbProfile1.SelectedIndex) {
                0 { $sysMeta.OSCaption }
                1 { "Windows 11" }
                2 { "Windows 10" }
                3 { $txtCustom1.Text }
            }

            $logContent = @(
                "======================================================================"
                "  INFORMA$([char]0x00C7)$([char]0x00D5)ES DETALHADAS DO BACKUP DE DRIVERS"
                "======================================================================"
                "Ferramenta         : $($script:ToolName) v$($script:ToolVersion)"
                "Data e Hora        : $($startTime.ToString('dd/MM/yyyy HH:mm:ss'))"
                "Dura$([char]0x00E7)$([char]0x00E3)o            : $duration segundos"
                "Perfil Selecionado : $fullProfile1"
                ""
                "--- INFORMA$([char]0x00C7)$([char]0x00D5)ES DO SISTEMA E M$([char]0x00C1)QUINA ---"
                "Sistema Operacional: $($sysMeta.OSCaption)"
                "Build / Arquitetura: Build $($sysMeta.OSBuild) | $($sysMeta.Architecture)"
                "Marca              : $($sysMeta.Manufacturer)"
                "Modelo             : $($sysMeta.Model)"
                "N$([char]0x00FA)mero de S$([char]0x00E9)rie    : $($sysMeta.SerialNumber)"
                "Nome do Computador : $($sysMeta.Hostname)"
                ""
                "--- RESULTADO DO BACKUP ---"
                "Pasta de Destino   : $destPath"
                "Drivers Exportados : $copied pacote(s)"
                "Tamanho Total      : $totalMB MB"
                ""
                "--- LISTA DE DRIVERS EXPORTADOS ---"
            ) + $exportedNames

            try { $logContent | Out-File -LiteralPath $script:LastInfo1 -Encoding UTF8 -Force; $btnInfo1.Visible = $true } catch {}
            $btnOpen1.Visible = $true
            $txtOut1.Text = "BACKUP CONCLU$([char]0x00CD)DO! $copied pacote(s) ($totalMB MB) em ${duration}s.`r`nDestino: $destPath"

            if ($chkOpen1.Checked -and (Test-Path -LiteralPath $destPath)) {
                Start-Process "explorer.exe" "`"$destPath`""
            }
        })

    # ==========================================================================
    # ABA 2: RESTAURAR DRIVERS (VALIDADO POR info-backup.txt)
    # ==========================================================================
    $pnlTop2 = New-Object System.Windows.Forms.Panel
    $pnlTop2.Location = New-Object System.Drawing.Point(0, 0)
    $pnlTop2.Size = New-Object System.Drawing.Size(872, 102)
    $pnlTop2.BackColor = $bgCard
    $tabPanel2.Controls.Add($pnlTop2)

    $lblSrc2 = New-Object System.Windows.Forms.Label
    $lblSrc2.Text = "1. Selecionar Pasta de Backup (gerada pelo $($script:ToolName))"
    $lblSrc2.Font = $fontSec; $lblSrc2.ForeColor = $fgText
    $lblSrc2.Location = New-Object System.Drawing.Point(14, 10); $lblSrc2.AutoSize = $true
    $pnlTop2.Controls.Add($lblSrc2)

    $txtSrc2 = New-Object System.Windows.Forms.TextBox
    $txtSrc2.BackColor = $bgInput; $txtSrc2.ForeColor = $fgText; $txtSrc2.BorderStyle = "FixedSingle"
    $txtSrc2.ReadOnly = $true
    $txtSrc2.Location = New-Object System.Drawing.Point(14, 36); $txtSrc2.Size = New-Object System.Drawing.Size(696, 26)
    $pnlTop2.Controls.Add($txtSrc2)

    $btnBrowse2 = New-Object System.Windows.Forms.Button
    $btnBrowse2.Text = "Procurar Pasta..."; $btnBrowse2.BackColor = $bgInput; $btnBrowse2.ForeColor = $fgText
    $btnBrowse2.FlatStyle = "Flat"; $btnBrowse2.FlatAppearance.BorderColor = $borderCol
    $btnBrowse2.Location = New-Object System.Drawing.Point(718, 35); $btnBrowse2.Size = New-Object System.Drawing.Size(140, 28)
    $pnlTop2.Controls.Add($btnBrowse2)

    $lblCat2 = New-Object System.Windows.Forms.Label
    $lblCat2.Text = "Categoria:"; $lblCat2.ForeColor = $fgMuted; $lblCat2.Location = New-Object System.Drawing.Point(14, 72); $lblCat2.AutoSize = $true
    $pnlTop2.Controls.Add($lblCat2)

    $cmbCat2 = New-StyledComboBox -X 94 -Y 68 -Width 148 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbCat2.AddItems(@("Todos", "V$([char]0x00ED)deo", "Rede", "$([char]0x00C1)udio", "Bluetooth", "Outros"))
    $cmbCat2.SetIndex(0)
    $pnlTop2.Controls.Add($cmbCat2.Control)

    $btnMarkAll2 = New-Object System.Windows.Forms.Button
    $btnMarkAll2.Text = "Marcar Todos"; $btnMarkAll2.BackColor = $bgInput; $btnMarkAll2.ForeColor = $fgText
    $btnMarkAll2.FlatStyle = "Flat"; $btnMarkAll2.FlatAppearance.BorderColor = $borderCol
    $btnMarkAll2.Location = New-Object System.Drawing.Point(254, 67); $btnMarkAll2.Size = New-Object System.Drawing.Size(112, 28)
    $pnlTop2.Controls.Add($btnMarkAll2)

    $btnUnmarkAll2 = New-Object System.Windows.Forms.Button
    $btnUnmarkAll2.Text = "Desmarcar Todos"; $btnUnmarkAll2.BackColor = $bgInput; $btnUnmarkAll2.ForeColor = $fgText
    $btnUnmarkAll2.FlatStyle = "Flat"; $btnUnmarkAll2.FlatAppearance.BorderColor = $borderCol
    $btnUnmarkAll2.Location = New-Object System.Drawing.Point(374, 67); $btnUnmarkAll2.Size = New-Object System.Drawing.Size(142, 28)
    $pnlTop2.Controls.Add($btnUnmarkAll2)

    $lblCount2 = New-Object System.Windows.Forms.Label
    $lblCount2.Text = "Selecionados: 0"; $lblCount2.ForeColor = $accentOk; $lblCount2.Font = $fontSec
    $lblCount2.Location = New-Object System.Drawing.Point(528, 72); $lblCount2.AutoSize = $true
    $pnlTop2.Controls.Add($lblCount2)

    $chkList2 = New-Object System.Windows.Forms.CheckedListBox
    $chkList2.Location = New-Object System.Drawing.Point(0, 110)
    $chkList2.Size = New-Object System.Drawing.Size(872, 260)
    $chkList2.BackColor = $bgConsole; $chkList2.ForeColor = $fgText
    $chkList2.BorderStyle = "FixedSingle"; $chkList2.CheckOnClick = $true
    $tabPanel2.Controls.Add($chkList2)

    $btnRestoreAll = New-Object System.Windows.Forms.Button
    $btnRestoreAll.Text = "Restaurar Tudo"; $btnRestoreAll.BackColor = $accent; $btnRestoreAll.ForeColor = [System.Drawing.Color]::White
    $btnRestoreAll.Font = $fontSec; $btnRestoreAll.FlatStyle = "Flat"; $btnRestoreAll.FlatAppearance.BorderSize = 0
    $btnRestoreAll.Location = New-Object System.Drawing.Point(0, 380); $btnRestoreAll.Size = New-Object System.Drawing.Size(190, 36)
    $btnRestoreAll.Enabled = $false
    $tabPanel2.Controls.Add($btnRestoreAll)

    $btnRestoreSel = New-Object System.Windows.Forms.Button
    $btnRestoreSel.Text = "Restaurar Selecionados"; $btnRestoreSel.BackColor = $bgInput; $btnRestoreSel.ForeColor = $fgText
    $btnRestoreSel.Font = $fontSec; $btnRestoreSel.FlatStyle = "Flat"; $btnRestoreSel.FlatAppearance.BorderColor = $borderCol
    $btnRestoreSel.Location = New-Object System.Drawing.Point(202, 380); $btnRestoreSel.Size = New-Object System.Drawing.Size(210, 36)
    $btnRestoreSel.Enabled = $false
    $tabPanel2.Controls.Add($btnRestoreSel)

    $progBg2 = New-Object System.Windows.Forms.Panel
    $progBg2.Location = New-Object System.Drawing.Point(0, 424); $progBg2.Size = New-Object System.Drawing.Size(872, 8); $progBg2.BackColor = $bgInput
    $tabPanel2.Controls.Add($progBg2)

    $progFill2 = New-Object System.Windows.Forms.Panel
    $progFill2.Location = New-Object System.Drawing.Point(0, 0); $progFill2.Size = New-Object System.Drawing.Size(0, 8); $progFill2.BackColor = $accent
    $progBg2.Controls.Add($progFill2)

    $txtOut2 = New-Object System.Windows.Forms.TextBox
    $txtOut2.Multiline = $true; $txtOut2.ReadOnly = $true; $txtOut2.ScrollBars = "None"
    $txtOut2.BackColor = $bgConsole; $txtOut2.ForeColor = $fgText; $txtOut2.Font = $fontMono; $txtOut2.BorderStyle = "FixedSingle"
    $txtOut2.Location = New-Object System.Drawing.Point(0, 438); $txtOut2.Size = New-Object System.Drawing.Size(872, 112)
    $txtOut2.Text = "Selecione uma pasta de backup v$([char]0x00E1)lida (com info-backup.txt) para restaurar."
    $txtOut2.Add_TextChanged({
            $lines = $txtOut2.Lines.Count
            $txtOut2.ScrollBars = if ($lines -gt 5) { "Vertical" } else { "None" }
        })
    $tabPanel2.Controls.Add($txtOut2)

    $script:RestoreDrivers2 = @(); $script:CheckedMap2 = @{}
    $refreshList2 = {
        $chkList2.Items.Clear()
        $catFilter = $cmbCat2.SelectedItem.ToString()
        foreach ($d in $script:RestoreDrivers2) {
            if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) {
                $isChk = [bool]($script:CheckedMap2[$d.FullPath])
                $chkList2.Items.Add($d.DisplayLabel, $isChk) | Out-Null
            }
        }
        $selTotal = ($script:CheckedMap2.Values | Where-Object { $_ -eq $true }).Count
        $lblCount2.Text = "Selecionados: $selTotal"
    }

    $chkList2.Add_ItemCheck({
            param($s, $e)
            $label = $chkList2.Items[$e.Index].ToString()
            $drvObj = $script:RestoreDrivers2 | Where-Object { $_.DisplayLabel -eq $label } | Select-Object -First 1
            if ($drvObj) { $script:CheckedMap2[$drvObj.FullPath] = ($e.NewValue -eq [System.Windows.Forms.CheckState]::Checked) }
            $selTotal = ($script:CheckedMap2.Values | Where-Object { $_ -eq $true }).Count
            $lblCount2.Text = "Selecionados: $selTotal"
        })
    $cmbCat2.OnSelect({ & $refreshList2 })
    $btnMarkAll2.Add_Click({
            $catFilter = $cmbCat2.SelectedItem.ToString()
            foreach ($d in $script:RestoreDrivers2) { if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) { $script:CheckedMap2[$d.FullPath] = $true } }
            & $refreshList2
        })
    $btnUnmarkAll2.Add_Click({
            $catFilter = $cmbCat2.SelectedItem.ToString()
            foreach ($d in $script:RestoreDrivers2) { if ($catFilter -eq "Todos" -or $d.Category -eq $catFilter) { $script:CheckedMap2[$d.FullPath] = $false } }
            & $refreshList2
        })

    $btnBrowse2.Add_Click({
            $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
            $fbd.Description = "Selecione a pasta de backup criada pelo $($script:ToolName)"
            if ($fbd.ShowDialog() -eq "OK") {
                $res = Get-BackupDriversFromFolder -FolderPath $fbd.SelectedPath
                if (-not $res.Valid) {
                    [System.Windows.Forms.MessageBox]::Show($res.Reason, "Backup Inv$([char]0x00E1)lido", "OK", "Warning") | Out-Null
                    return
                }
                $txtSrc2.Text = $res.ResolvedFolder
                $script:RestoreDrivers2 = $res.Drivers
                $script:CheckedMap2 = @{}
                & $refreshList2
                $btnRestoreAll.Enabled = ($script:RestoreDrivers2.Count -gt 0)
                $btnRestoreSel.Enabled = ($script:RestoreDrivers2.Count -gt 0)
                $txtOut2.Text = "Backup validado! $($script:RestoreDrivers2.Count) pacote(s) encontrado(s) em $($res.ResolvedFolder)."
            }
        })

    $timer2 = New-Object System.Windows.Forms.Timer; $timer2.Interval = 300
    $script:Proc2 = $null; $script:TmpOut2 = $null; $script:TmpErr2 = $null; $script:TmpBat2 = $null

    $startRestore = {
        param([string]$Mode, [string[]]$InfPaths)
        $c = [System.Windows.Forms.MessageBox]::Show("Confirma a instala$([char]0x00E7)$([char]0x00E3)o dos drivers no sistema atual?", "Confirmar Restaura$([char]0x00E7)$([char]0x00E3)o", "YesNo", "Question")
        if ($c -ne "Yes") { return }

        $script:TmpOut2 = [System.IO.Path]::GetTempFileName()
        $script:TmpErr2 = [System.IO.Path]::GetTempFileName()
        $btnRestoreAll.Enabled = $false; $btnRestoreSel.Enabled = $false; $btnBrowse2.Enabled = $false
        $progFill2.Width = 40
        $txtOut2.Text = "Restaurando drivers via pnputil.exe... Aguarde..."

        if ($Mode -eq "ALL") {
            $folder = $txtSrc2.Text
            $script:Proc2 = Start-Process -FilePath "pnputil.exe" -ArgumentList "/add-driver `"$folder\*.inf`" /subdirs /install" -RedirectStandardOutput $script:TmpOut2 -RedirectStandardError $script:TmpErr2 -NoNewWindow -PassThru
        }
        else {
            $script:TmpBat2 = [System.IO.Path]::ChangeExtension([System.IO.Path]::GetTempFileName(), ".cmd")
            $cmds = @("@echo off") + ($InfPaths | ForEach-Object { "pnputil.exe /add-driver `"$_`" /install" })
            [System.IO.File]::WriteAllLines($script:TmpBat2, $cmds, [System.Text.Encoding]::GetEncoding(850))
            $script:Proc2 = Start-Process -FilePath "cmd.exe" -ArgumentList "/c `"$($script:TmpBat2)`"" -RedirectStandardOutput $script:TmpOut2 -RedirectStandardError $script:TmpErr2 -NoNewWindow -PassThru
        }
        $timer2.Start()
    }

    $btnRestoreAll.Add_Click({ & $startRestore -Mode "ALL" -InfPaths @() })
    $btnRestoreSel.Add_Click({
            $sel = ($script:RestoreDrivers2 | Where-Object { $script:CheckedMap2[$_.FullPath] -eq $true }).FullPath
            if (-not $sel -or $sel.Count -eq 0) {
                [System.Windows.Forms.MessageBox]::Show("Marque pelo menos um driver para restaurar.", "Aviso", "OK", "Information") | Out-Null; return
            }
            & $startRestore -Mode "SEL" -InfPaths $sel
        })

    $timer2.Add_Tick({
            if ($script:Proc2 -and (-not $script:Proc2.HasExited)) {
                $progFill2.Width = if ($progFill2.Width -lt ($progBg2.Width - 32)) { $progFill2.Width + 14 } else { 60 }
            }
            if ($script:Proc2 -and $script:Proc2.HasExited) {
                $timer2.Stop()
                $exitCode = $script:Proc2.ExitCode
                $oemEnc = [System.Text.Encoding]::GetEncoding(850)
                $out = if (Test-Path -LiteralPath $script:TmpOut2) { [System.IO.File]::ReadAllText($script:TmpOut2, $oemEnc) } else { "" }
                $err = if (Test-Path -LiteralPath $script:TmpErr2) { [System.IO.File]::ReadAllText($script:TmpErr2, $oemEnc) } else { "" }
                Remove-Item -LiteralPath $script:TmpOut2, $script:TmpErr2, $script:TmpBat2 -Force -ErrorAction SilentlyContinue
                $progFill2.Width = 872
                $btnRestoreAll.Enabled = $true; $btnRestoreSel.Enabled = $true; $btnBrowse2.Enabled = $true
                $txtOut2.Text = "Restaura$([char]0x00E7)$([char]0x00E3)o finalizada (C$([char]0x00F3)digo: $exitCode).`r`n" + (($out + "`r`n" + $err).Trim())
            }
        })

    # ==========================================================================
    # ABA 3: OTIMIZACAO WINDOWS (PERFIS MODULARES .PS1 + BUSCA + DEBLOAT)
    # ==========================================================================
    function Show-ScriptCodeModal3 {
        param([string]$ScriptTitle, [string]$ScriptFileName, [string]$ScriptCode)
        $dlg = New-Object System.Windows.Forms.Form
        $dlg.Text = "C$([char]0x00F3)digo do Script - $ScriptTitle"
        $dlg.Size = New-Object System.Drawing.Size(960, 660)
        $dlg.MinimumSize = New-Object System.Drawing.Size(620, 420)
        $dlg.StartPosition = "CenterParent"; $dlg.FormBorderStyle = "Sizable"
        $dlg.MaximizeBox = $true; $dlg.MinimizeBox = $false
        $dlg.BackColor = $bgMain; $dlg.ForeColor = $fgText; $dlg.Font = $fontNorm
        $dlg.Add_HandleCreated({
                if ($isDark) {
                    try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($dlg.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
                }
            })
        $lblHdr = New-Object System.Windows.Forms.Label
        $lblHdr.Text = "$ScriptTitle ($ScriptFileName)"; $lblHdr.Font = $fontSec; $lblHdr.ForeColor = $fgText
        $lblHdr.Location = New-Object System.Drawing.Point(16, 12); $lblHdr.Size = New-Object System.Drawing.Size(910, 22); $lblHdr.Anchor = "Top, Left, Right"
        $dlg.Controls.Add($lblHdr)
        $txtCode = New-Object System.Windows.Forms.TextBox
        $txtCode.Multiline = $true; $txtCode.ReadOnly = $true; $txtCode.ScrollBars = "Both"; $txtCode.WordWrap = $false
        $txtCode.BackColor = $bgConsole; $txtCode.ForeColor = $fgText; $txtCode.BorderStyle = "FixedSingle"; $txtCode.Font = $fontMono
        $txtCode.Location = New-Object System.Drawing.Point(16, 42); $txtCode.Size = New-Object System.Drawing.Size(910, 522); $txtCode.Anchor = "Top, Bottom, Left, Right"
        $txtCode.Text = $ScriptCode; $txtCode.SelectionStart = 0; $txtCode.SelectionLength = 0
        $dlg.Controls.Add($txtCode)
        $btnCopy = New-Object System.Windows.Forms.Button
        $btnCopy.Text = "Copiar C$([char]0x00F3)digo"; $btnCopy.BackColor = $bgInput; $btnCopy.ForeColor = $fgText
        $btnCopy.FlatStyle = "Flat"; $btnCopy.FlatAppearance.BorderColor = $borderCol
        $btnCopy.Location = New-Object System.Drawing.Point(16, 576); $btnCopy.Size = New-Object System.Drawing.Size(150, 32); $btnCopy.Anchor = "Bottom, Left"
        $btnCopy.Add_Click({ try { [System.Windows.Forms.Clipboard]::SetText($ScriptCode); $btnCopy.Text = "Copiado!" } catch {} })
        $dlg.Controls.Add($btnCopy)
        $btnClose = New-Object System.Windows.Forms.Button
        $btnClose.Text = "Fechar"; $btnClose.BackColor = $accent; $btnClose.ForeColor = [System.Drawing.Color]::White
        $btnClose.Font = $fontSec; $btnClose.FlatStyle = "Flat"; $btnClose.FlatAppearance.BorderSize = 0
        $btnClose.Location = New-Object System.Drawing.Point(806, 576); $btnClose.Size = New-Object System.Drawing.Size(120, 32); $btnClose.Anchor = "Bottom, Right"
        $btnClose.Add_Click({ $dlg.Close() })
        $dlg.Controls.Add($btnClose)
        [void]$dlg.ShowDialog(); $dlg.Dispose()
    }

    $drawPanelBorder3 = {
        param($sender, $e)
        $pen = New-Object System.Drawing.Pen($borderCol, 1)
        $e.Graphics.DrawRectangle($pen, 0, 0, ($sender.Width - 1), ($sender.Height - 1))
        $pen.Dispose()
    }
    $pnlTop3 = New-Object System.Windows.Forms.Panel
    $pnlTop3.Location = New-Object System.Drawing.Point(0, 0); $pnlTop3.Size = New-Object System.Drawing.Size(872, 48); $pnlTop3.BackColor = $bgCard
    $pnlTop3.Add_Paint($drawPanelBorder3); $tabPanel3.Controls.Add($pnlTop3)
    $lblSearch3 = New-Object System.Windows.Forms.Label
    $lblSearch3.Text = "Buscar:"; $lblSearch3.Font = $fontSec; $lblSearch3.ForeColor = $fgText; $lblSearch3.Location = New-Object System.Drawing.Point(14, 15); $lblSearch3.AutoSize = $true
    $pnlTop3.Controls.Add($lblSearch3)
    $txtSearch3 = New-Object System.Windows.Forms.TextBox
    $txtSearch3.BackColor = $bgInput; $txtSearch3.ForeColor = $fgText; $txtSearch3.BorderStyle = "FixedSingle"; $txtSearch3.Font = $fontNorm
    $txtSearch3.Location = New-Object System.Drawing.Point(74, 11); $txtSearch3.Size = New-Object System.Drawing.Size(344, 25)
    $pnlTop3.Controls.Add($txtSearch3)
    $btnClearSel3 = New-Object System.Windows.Forms.Button
    $btnClearSel3.Text = "Limpar Sele$([char]0x00E7)$([char]0x00E3)o"; $btnClearSel3.BackColor = $bgInput; $btnClearSel3.ForeColor = $fgText
    $btnClearSel3.FlatStyle = "Flat"; $btnClearSel3.FlatAppearance.BorderColor = $borderCol; $btnClearSel3.Location = New-Object System.Drawing.Point(426, 10); $btnClearSel3.Size = New-Object System.Drawing.Size(126, 27)
    $pnlTop3.Controls.Add($btnClearSel3)
    $btnRefreshProfiles3 = New-Object System.Windows.Forms.Button
    $btnRefreshProfiles3.Text = "Atualizar Lista"; $btnRefreshProfiles3.BackColor = $bgInput; $btnRefreshProfiles3.ForeColor = $fgText
    $btnRefreshProfiles3.FlatStyle = "Flat"; $btnRefreshProfiles3.FlatAppearance.BorderColor = $borderCol; $btnRefreshProfiles3.Location = New-Object System.Drawing.Point(560, 10); $btnRefreshProfiles3.Size = New-Object System.Drawing.Size(122, 27)
    $pnlTop3.Controls.Add($btnRefreshProfiles3)
    $lblSource3 = New-Object System.Windows.Forms.Label
    $lblSource3.Text = if ((Get-ExecutionMode) -eq "Local") { "Local (scripts)" } else { "Remoto (GitHub)" }
    $lblSource3.ForeColor = $accentOk; $lblSource3.Font = $fontSec; $lblSource3.TextAlign = "MiddleRight"; $lblSource3.Location = New-Object System.Drawing.Point(690, 14); $lblSource3.Size = New-Object System.Drawing.Size(168, 20)
    $pnlTop3.Controls.Add($lblSource3)
    $pnlList3 = New-Object System.Windows.Forms.Panel
    $pnlList3.Location = New-Object System.Drawing.Point(0, 56); $pnlList3.Size = New-Object System.Drawing.Size(872, 260); $pnlList3.BackColor = $bgCard
    $pnlList3.Add_Paint($drawPanelBorder3); $tabPanel3.Controls.Add($pnlList3)
    $pageSize3 = 6; $rowPanels3 = @(); $rowTitles3 = @()
    for ($i = 0; $i -lt $pageSize3; $i++) {
        $rp = New-Object System.Windows.Forms.Panel; $rp.Location = New-Object System.Drawing.Point(10, (10 + ($i * 35))); $rp.Size = New-Object System.Drawing.Size(852, 31); $rp.BackColor = $bgInput; $rp.Cursor = [System.Windows.Forms.Cursors]::Hand
        $rt = New-Object System.Windows.Forms.Label; $rt.Location = New-Object System.Drawing.Point(14, 6); $rt.Size = New-Object System.Drawing.Size(824, 19); $rt.Font = $fontNorm; $rt.ForeColor = $fgText
        $rp.Controls.Add($rt); $pnlList3.Controls.Add($rp); $rowPanels3 += $rp; $rowTitles3 += $rt
    }
    $lblPageInfo3 = New-Object System.Windows.Forms.Label; $lblPageInfo3.Text = "Carregando perfis..."; $lblPageInfo3.ForeColor = $fgMuted; $lblPageInfo3.Font = $fontSmall; $lblPageInfo3.Location = New-Object System.Drawing.Point(12, 230); $lblPageInfo3.Size = New-Object System.Drawing.Size(420, 20); $pnlList3.Controls.Add($lblPageInfo3)
    $btnPrevPage3 = New-Object System.Windows.Forms.Button; $btnPrevPage3.Text = "< Anterior"; $btnPrevPage3.BackColor = $bgInput; $btnPrevPage3.ForeColor = $fgText; $btnPrevPage3.FlatStyle = "Flat"; $btnPrevPage3.FlatAppearance.BorderColor = $borderCol; $btnPrevPage3.Font = $fontSmall; $btnPrevPage3.Location = New-Object System.Drawing.Point(578, 226); $btnPrevPage3.Size = New-Object System.Drawing.Size(92, 25); $pnlList3.Controls.Add($btnPrevPage3)
    $lblPageNum3 = New-Object System.Windows.Forms.Label; $lblPageNum3.Text = "P$([char]0x00E1)g. 1/1"; $lblPageNum3.ForeColor = $fgText; $lblPageNum3.Font = $fontSmall; $lblPageNum3.TextAlign = "MiddleCenter"; $lblPageNum3.Location = New-Object System.Drawing.Point(674, 230); $lblPageNum3.Size = New-Object System.Drawing.Size(90, 18); $pnlList3.Controls.Add($lblPageNum3)
    $btnNextPage3 = New-Object System.Windows.Forms.Button; $btnNextPage3.Text = "Pr$([char]0x00F3)xima >"; $btnNextPage3.BackColor = $bgInput; $btnNextPage3.ForeColor = $fgText; $btnNextPage3.FlatStyle = "Flat"; $btnNextPage3.FlatAppearance.BorderColor = $borderCol; $btnNextPage3.Font = $fontSmall; $btnNextPage3.Location = New-Object System.Drawing.Point(768, 226); $btnNextPage3.Size = New-Object System.Drawing.Size(92, 25); $pnlList3.Controls.Add($btnNextPage3)
    $pnlDetails3 = New-Object System.Windows.Forms.Panel; $pnlDetails3.Location = New-Object System.Drawing.Point(0, 324); $pnlDetails3.Size = New-Object System.Drawing.Size(872, 92); $pnlDetails3.BackColor = $bgCard; $pnlDetails3.Add_Paint($drawPanelBorder3); $tabPanel3.Controls.Add($pnlDetails3)
    $lblProfileTitle3 = New-Object System.Windows.Forms.Label; $lblProfileTitle3.Text = "Nenhum perfil selecionado"; $lblProfileTitle3.Font = $fontSec; $lblProfileTitle3.ForeColor = $fgText; $lblProfileTitle3.Location = New-Object System.Drawing.Point(14, 10); $lblProfileTitle3.Size = New-Object System.Drawing.Size(636, 20); $pnlDetails3.Controls.Add($lblProfileTitle3)
    $lblProfileDesc3 = New-Object System.Windows.Forms.Label; $lblProfileDesc3.Text = "Clique em um perfil na lista acima ou use a busca para filtrar. Para executar apenas apps ou MAS, mantenha sem sele$([char]0x00E7)$([char]0x00E3)o."; $lblProfileDesc3.ForeColor = $fgMuted; $lblProfileDesc3.Location = New-Object System.Drawing.Point(14, 34); $lblProfileDesc3.Size = New-Object System.Drawing.Size(636, 48); $pnlDetails3.Controls.Add($lblProfileDesc3)
    $btnViewCode3 = New-Object System.Windows.Forms.Button; $btnViewCode3.Text = "Ver C$([char]0x00F3)digo do Script..."; $btnViewCode3.BackColor = $bgInput; $btnViewCode3.ForeColor = $fgText; $btnViewCode3.Font = $fontSec; $btnViewCode3.FlatStyle = "Flat"; $btnViewCode3.FlatAppearance.BorderColor = $borderCol; $btnViewCode3.Location = New-Object System.Drawing.Point(662, 29); $btnViewCode3.Size = New-Object System.Drawing.Size(196, 34); $btnViewCode3.Visible = $false; $pnlDetails3.Controls.Add($btnViewCode3)
    $splashApps3 = $null
    if ((Get-ExecutionMode) -ne "Local") {
        $splashApps3 = New-Object System.Windows.Forms.Form
        $splashApps3.Text = "$($script:ToolName)"
        $splashApps3.Size = New-Object System.Drawing.Size(420, 125)
        $splashApps3.FormBorderStyle = "FixedDialog"
        $splashApps3.ControlBox = $false
        $splashApps3.StartPosition = "CenterScreen"
        $splashApps3.BackColor = $bgCard
        $splashApps3.TopMost = $true
        $splashApps3.Add_HandleCreated({
            if ($isDark) {
                try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($splashApps3.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
            }
        })
		
        $lblSp3 = New-Object System.Windows.Forms.Label
        $lblSp3.Text = "Aguarde, carregando listas do reposit$([char]0x00F3)rio..."
        $lblSp3.Font = $fontSec; $lblSp3.ForeColor = $fgText
        $lblSp3.Location = New-Object System.Drawing.Point(20, 18); $lblSp3.Size = New-Object System.Drawing.Size(370, 24)
        $splashApps3.Controls.Add($lblSp3)
        $pbSp3 = New-Object System.Windows.Forms.ProgressBar
        $pbSp3.Style = "Marquee"; $pbSp3.MarqueeAnimationSpeed = 25
        $pbSp3.Location = New-Object System.Drawing.Point(20, 50); $pbSp3.Size = New-Object System.Drawing.Size(365, 18)
        $splashApps3.Controls.Add($pbSp3)
        $splashApps3.Show()
        [System.Windows.Forms.Application]::DoEvents()
    }
    $appLists3 = Get-DebloatAppLists; $allMsApps3 = @($appLists3.Microsoft); $all3pApps3 = @($appLists3.ThirdParty)
    if ($splashApps3) { try { $splashApps3.Close(); $splashApps3.Dispose() } catch {} }
    $pnlOpts3 = New-Object System.Windows.Forms.Panel; $pnlOpts3.Location = New-Object System.Drawing.Point(0, 424); $pnlOpts3.Size = New-Object System.Drawing.Size(872, 74); $pnlOpts3.BackColor = $bgCard; $pnlOpts3.Add_Paint($drawPanelBorder3); $tabPanel3.Controls.Add($pnlOpts3)
    $chkMsApps3 = New-Object System.Windows.Forms.CheckBox; $chkMsApps3.Text = "Remover Apps Nativos Microsoft (0/$($allMsApps3.Count))"; $chkMsApps3.ForeColor = $fgText; $chkMsApps3.Checked = $false; $chkMsApps3.Location = New-Object System.Drawing.Point(14, 11); $chkMsApps3.Size = New-Object System.Drawing.Size(344, 24); $pnlOpts3.Controls.Add($chkMsApps3)
    $btnMsApps3 = New-Object System.Windows.Forms.Button; $btnMsApps3.Text = "Escolher Apps..."; $btnMsApps3.BackColor = $bgInput; $btnMsApps3.ForeColor = $fgText; $btnMsApps3.FlatStyle = "Flat"; $btnMsApps3.FlatAppearance.BorderColor = $borderCol; $btnMsApps3.Location = New-Object System.Drawing.Point(366, 9); $btnMsApps3.Size = New-Object System.Drawing.Size(148, 26); $btnMsApps3.Visible = $false; $pnlOpts3.Controls.Add($btnMsApps3)
    $chk3pApps3 = New-Object System.Windows.Forms.CheckBox; $chk3pApps3.Text = "Remover Apps de Terceiros / OEM (0/$($all3pApps3.Count))"; $chk3pApps3.ForeColor = $fgText; $chk3pApps3.Checked = $false; $chk3pApps3.Location = New-Object System.Drawing.Point(14, 41); $chk3pApps3.Size = New-Object System.Drawing.Size(344, 24); $pnlOpts3.Controls.Add($chk3pApps3)
    $btn3pApps3 = New-Object System.Windows.Forms.Button; $btn3pApps3.Text = "Escolher Apps..."; $btn3pApps3.BackColor = $bgInput; $btn3pApps3.ForeColor = $fgText; $btn3pApps3.FlatStyle = "Flat"; $btn3pApps3.FlatAppearance.BorderColor = $borderCol; $btn3pApps3.Location = New-Object System.Drawing.Point(366, 39); $btn3pApps3.Size = New-Object System.Drawing.Size(148, 26); $btn3pApps3.Visible = $false; $pnlOpts3.Controls.Add($btn3pApps3)
    $chkMas3 = New-Object System.Windows.Forms.CheckBox; $chkMas3.Text = "Executar MAS (Ativa$([char]0x00E7)$([char]0x00E3)o Win/Office)"; $chkMas3.ForeColor = $fgText; $chkMas3.Checked = $false; $chkMas3.Location = New-Object System.Drawing.Point(536, 12); $chkMas3.AutoSize = $true; $pnlOpts3.Controls.Add($chkMas3)
    $chkRestartExp3 = New-Object System.Windows.Forms.CheckBox; $chkRestartExp3.Text = "Reiniciar Windows Explorer ao finalizar"; $chkRestartExp3.ForeColor = $fgText; $chkRestartExp3.Checked = $false; $chkRestartExp3.Location = New-Object System.Drawing.Point(536, 40); $chkRestartExp3.AutoSize = $true; $pnlOpts3.Controls.Add($chkRestartExp3)
    $btnRunOpt3 = New-Object System.Windows.Forms.Button; $btnRunOpt3.Text = "Executar no PowerShell"; $btnRunOpt3.BackColor = $accent; $btnRunOpt3.ForeColor = [System.Drawing.Color]::White; $btnRunOpt3.Font = $fontSec; $btnRunOpt3.FlatStyle = "Flat"; $btnRunOpt3.FlatAppearance.BorderSize = 0; $btnRunOpt3.Location = New-Object System.Drawing.Point(0, 510); $btnRunOpt3.Size = New-Object System.Drawing.Size(230, 38); $tabPanel3.Controls.Add($btnRunOpt3)
    $lblStatus3 = New-Object System.Windows.Forms.Label; $lblStatus3.Text = "Pronto. Selecione um perfil ou marque as op$([char]0x00E7)$([char]0x00F5)es inferiores."; $lblStatus3.ForeColor = $fgMuted; $lblStatus3.Location = New-Object System.Drawing.Point(244, 519); $lblStatus3.Size = New-Object System.Drawing.Size(628, 22); $tabPanel3.Controls.Add($lblStatus3)
    $script:SelectedMsMap3 = @{}; $script:Selected3pMap3 = @{}; $script:OptimizationProfiles3 = @(); $script:FilteredProfiles3 = @(); $script:SelectedProfile3 = $null; $script:CurrentPage3 = 0; $script:ProfilesInitialized3 = $false; $script:SyncingList3 = $false
    foreach ($a in $allMsApps3) { $script:SelectedMsMap3[$a.Pattern] = $false }
    foreach ($a in $all3pApps3) { $script:Selected3pMap3[$a.Pattern] = $false }
    $updateAppsUi3 = {
        $msSelCnt = 0; foreach ($a in $allMsApps3) { if ($script:SelectedMsMap3[$a.Pattern]) { $msSelCnt++ } }
        $tpSelCnt = 0; foreach ($a in $all3pApps3) { if ($script:Selected3pMap3[$a.Pattern]) { $tpSelCnt++ } }
        $chkMsApps3.Text = "Remover Apps Nativos Microsoft ($msSelCnt/$($allMsApps3.Count))"; $chk3pApps3.Text = "Remover Apps de Terceiros / OEM ($tpSelCnt/$($all3pApps3.Count))"
        $btnMsApps3.Visible = $chkMsApps3.Checked; $btn3pApps3.Visible = $chk3pApps3.Checked
    }
    $updateDetails3 = {
        if ($null -eq $script:SelectedProfile3) { $lblProfileTitle3.Text = "Nenhum perfil selecionado"; $lblProfileDesc3.Text = "Clique em um perfil na lista acima ou use a busca para filtrar. Para executar apenas apps ou MAS, mantenha sem sele$([char]0x00E7)$([char]0x00E3)o."; $btnViewCode3.Visible = $false }
        else { $p = $script:SelectedProfile3; $lblProfileTitle3.Text = "$($p.Title)   [$($p.Name)]"; $lblProfileDesc3.Text = $p.Description; $btnViewCode3.Visible = $true }
    }
    $renderList3 = {
        $total = $script:FilteredProfiles3.Count; $totalPages = [Math]::Max(1, [Math]::Ceiling($total / $pageSize3))
        if ($script:CurrentPage3 -ge $totalPages) { $script:CurrentPage3 = $totalPages - 1 }
        if ($script:CurrentPage3 -lt 0) { $script:CurrentPage3 = 0 }
        $start = $script:CurrentPage3 * $pageSize3
        for ($i = 0; $i -lt $pageSize3; $i++) {
            $idx = $start + $i; $rp = $rowPanels3[$i]; $rt = $rowTitles3[$i]
            if ($idx -lt $total) {
                $item = $script:FilteredProfiles3[$idx]; $rp.Visible = $true; $rp.Tag = $item; $rt.Text = $item.Title
                $isSel = ($null -ne $script:SelectedProfile3 -and $script:SelectedProfile3.Name -eq $item.Name)
                $rp.BackColor = if ($isSel) { $accent } else { $bgInput }; $rt.ForeColor = if ($isSel) { [System.Drawing.Color]::White } else { $fgText }
            }
            else { $rp.Visible = $false; $rp.Tag = $null }
        }
        $lblPageInfo3.Text = "$total perfil(is) encontrado(s)"; $lblPageNum3.Text = "P$([char]0x00E1)g. $($script:CurrentPage3 + 1)/$totalPages"; $btnPrevPage3.Enabled = ($script:CurrentPage3 -gt 0); $btnNextPage3.Enabled = (($script:CurrentPage3 + 1) -lt $totalPages)
    }
    $applyFilter3 = {
        $q = $txtSearch3.Text.Trim().ToLower()
        if ([string]::IsNullOrWhiteSpace($q)) { $script:FilteredProfiles3 = @($script:OptimizationProfiles3) }
        else { $res = @(); foreach ($p in $script:OptimizationProfiles3) { if ($p.Title.ToLower().Contains($q) -or $p.Name.ToLower().Contains($q) -or $p.Description.ToLower().Contains($q)) { $res += $p } }; $script:FilteredProfiles3 = @($res) }
        $script:CurrentPage3 = 0; & $renderList3
    }
    for ($i = 0; $i -lt $pageSize3; $i++) {
        $onRowClick3 = { param($sender, $e); $panel = if ($sender -is [System.Windows.Forms.Panel]) { $sender } else { $sender.Parent }; $item = $panel.Tag; if ($null -eq $item) { return }; $script:SelectedProfile3 = $item; & $updateDetails3; & $renderList3; $lblStatus3.Text = "Perfil selecionado: $($item.Title) [$($item.Name)]" }
        $rowPanels3[$i].Add_Click($onRowClick3); $rowTitles3[$i].Add_Click($onRowClick3)
    }
    $lblLoadingProfiles3 = New-Object System.Windows.Forms.Label
    $lblLoadingProfiles3.Text = "Aguarde, carregando perfis de otimiza$([char]0x00E7)$([char]0x00E3)o..."
    $lblLoadingProfiles3.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
    $lblLoadingProfiles3.ForeColor = $accent
    $lblLoadingProfiles3.BackColor = $bgCard
    $lblLoadingProfiles3.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblLoadingProfiles3.Location = New-Object System.Drawing.Point(12, 65)
    $lblLoadingProfiles3.Size = New-Object System.Drawing.Size(848, 120)
    $lblLoadingProfiles3.Visible = $false
    $pnlList3.Controls.Add($lblLoadingProfiles3)

    $refreshProfiles3 = {
        $btnRefreshProfiles3.Enabled = $false
        $lblLoadingProfiles3.Visible = $true
        $lblLoadingProfiles3.BringToFront()
        $lblStatus3.Text = "Aguarde, carregando perfis .ps1..."
        $lblPageInfo3.Text = "Buscando perfis dispon$([char]0x00ED)veis..."
        [System.Windows.Forms.Application]::DoEvents()
        try {
            $script:OptimizationProfiles3 = @(Get-OptimizationProfiles); $script:SelectedProfile3 = $null; & $updateDetails3; & $applyFilter3
            if ($script:OptimizationProfiles3.Count -gt 0) { $lblSource3.Text = "$($script:OptimizationProfiles3[0].Source) ($($script:OptimizationProfiles3.Count))"; $lblStatus3.Text = "Perfis carregados. Selecione um item na lista ou use as op$([char]0x00E7)$([char]0x00F5)es inferiores." }
            else { $lblProfileDesc3.Text = if ($script:OptimizationProfileLoadError) { $script:OptimizationProfileLoadError } else { "Nenhum arquivo .ps1 encontrado na pasta 'scripts'." }; $lblStatus3.Text = "Nenhum perfil encontrado." }
            $script:ProfilesInitialized3 = $true
        } catch { $lblStatus3.Text = "Erro ao carregar perfis: $($_.Exception.Message)" } finally { $lblLoadingProfiles3.Visible = $false; $btnRefreshProfiles3.Enabled = $true }
    }

    $txtSearch3.Add_TextChanged({ & $applyFilter3 })
    $btnClearSel3.Add_Click({ $script:SelectedProfile3 = $null; if ($txtSearch3.Text -ne "") { $txtSearch3.Text = "" }; & $updateDetails3; & $renderList3; $lblStatus3.Text = "Sele$([char]0x00E7)$([char]0x00E3)o limpa." })
    $btnRefreshProfiles3.Add_Click({ & $refreshProfiles3 }); $btnPrevPage3.Add_Click({ $script:CurrentPage3--; & $renderList3 }); $btnNextPage3.Add_Click({ $script:CurrentPage3++; & $renderList3 })
    $btnViewCode3.Add_Click({ if ($script:SelectedProfile3) { Show-ScriptCodeModal3 -ScriptTitle $script:SelectedProfile3.Title -ScriptFileName $script:SelectedProfile3.Name -ScriptCode $script:SelectedProfile3.Content } })
    $chkMsApps3.Add_CheckedChanged({ if ($script:SyncingList3) { return }; if ($chkMsApps3.Checked) { $any = $false; foreach ($a in $allMsApps3) { if ($script:SelectedMsMap3[$a.Pattern]) { $any = $true; break } }; if (-not $any) { foreach ($a in $allMsApps3) { $script:SelectedMsMap3[$a.Pattern] = $true } } } else { foreach ($a in $allMsApps3) { $script:SelectedMsMap3[$a.Pattern] = $false } }; & $updateAppsUi3 })
    $chk3pApps3.Add_CheckedChanged({ if ($script:SyncingList3) { return }; if ($chk3pApps3.Checked) { $any = $false; foreach ($a in $all3pApps3) { if ($script:Selected3pMap3[$a.Pattern]) { $any = $true; break } }; if (-not $any) { foreach ($a in $all3pApps3) { $script:Selected3pMap3[$a.Pattern] = $true } } } else { foreach ($a in $all3pApps3) { $script:Selected3pMap3[$a.Pattern] = $false } }; & $updateAppsUi3 })
    $openAppsModal3 = { param([string]$InitGrp); $changed = Show-DebloatAppsModal -IsDark $isDark -BgMain $bgMain -BgCard $bgCard -BgInput $bgInput -BgConsole $bgConsole -FgText $fgText -FgMuted $fgMuted -BorderCol $borderCol -Accent $accent -FontSec $fontSec -FontNorm $fontNorm -AllMsApps $allMsApps3 -All3pApps $all3pApps3 -SelectedMsMap $script:SelectedMsMap3 -Selected3pMap $script:Selected3pMap3 -InitialGroup $InitGrp; if ($changed) { $msCnt = 0; foreach ($a in $allMsApps3) { if ($script:SelectedMsMap3[$a.Pattern]) { $msCnt++ } }; $tpCnt = 0; foreach ($a in $all3pApps3) { if ($script:Selected3pMap3[$a.Pattern]) { $tpCnt++ } }; $script:SyncingList3 = $true; $chkMsApps3.Checked = ($msCnt -gt 0); $chk3pApps3.Checked = ($tpCnt -gt 0); $script:SyncingList3 = $false; & $updateAppsUi3; $lblStatus3.Text = "Sele$([char]0x00E7)$([char]0x00E3)o de apps atualizada ($msCnt Microsoft, $tpCnt Terceiros)." } }
    $btnMsApps3.Add_Click({ & $openAppsModal3 -InitGrp "MS" }); $btn3pApps3.Add_Click({ & $openAppsModal3 -InitGrp "3P" })
    $btnRunOpt3.Add_Click({
            $selProf = $script:SelectedProfile3; $profContent = if ($selProf) { [string]$selProf.Content } else { "" }; $profTitle = if ($selProf) { [string]$selProf.Title } else { "Otimizacoes Selecionadas" }
            $selMs = @(); if ($chkMsApps3.Checked) { foreach ($a in $allMsApps3) { if ($script:SelectedMsMap3[$a.Pattern]) { $selMs += $a.Pattern } } }
            $sel3p = @(); if ($chk3pApps3.Checked) { foreach ($a in $all3pApps3) { if ($script:Selected3pMap3[$a.Pattern]) { $sel3p += $a.Pattern } } }
            if (-not $selProf -and $selMs.Count -eq 0 -and $sel3p.Count -eq 0 -and -not $chkMas3.Checked) { [System.Windows.Forms.MessageBox]::Show("Selecione um perfil ou marque alguma op$([char]0x00E7)$([char]0x00E3)o inferior.", "Aviso", "OK", "Warning") | Out-Null; return }
            $resp = [System.Windows.Forms.MessageBox]::Show("O perfil selecionado e as op$([char]0x00E7)$([char]0x00F5)es marcadas ser$([char]0x00E3)o executados em uma nova janela do PowerShell.`r`n`r`nDeseja continuar?", "Confirmar Execu$([char]0x00E7)$([char]0x00E3)o", "YesNo", "Question"); if ($resp -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            try { $tempOpt = New-OptimizationScriptFile -ProfileContent $profContent -ProfileTitle $profTitle -SelectedMsApps $selMs -MsCommandBody $appLists3.MicrosoftScript -Selected3pApps $sel3p -TpCommandBody $appLists3.ThirdPartyScript -RunMas $chkMas3.Checked -RestartExplorer $chkRestartExp3.Checked; Start-Process powershell.exe -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $tempOpt); $lblStatus3.Text = "Nova janela do PowerShell iniciada!" } catch { [System.Windows.Forms.MessageBox]::Show("Erro ao iniciar execu$([char]0x00E7)$([char]0x00E3)o: $($_.Exception.Message)", "Erro", "OK", "Error") | Out-Null }  
        })
    & $updateAppsUi3

    # ==========================================================================
    # ABA 4: INTERFACE E PERSONALIZACAO (REVERSIVEL + STATUS EM TEMPO REAL)
    # ==========================================================================
    $pnlTop4 = New-Object System.Windows.Forms.Panel
    $pnlTop4.Location = New-Object System.Drawing.Point(0, 0)
    $pnlTop4.Size = New-Object System.Drawing.Size(872, 60)
    $pnlTop4.BackColor = $bgCard
    $tabPanel4.Controls.Add($pnlTop4)

    $lblTitle4 = New-Object System.Windows.Forms.Label
    $lblTitle4.Text = "Personaliza$([char]0x00E7)$([char]0x00E3)o e Interface do Windows"
    $lblTitle4.Font = $fontSec; $lblTitle4.ForeColor = $fgText
    $lblTitle4.Location = New-Object System.Drawing.Point(14, 10); $lblTitle4.AutoSize = $true
    $pnlTop4.Controls.Add($lblTitle4)

    $lblSub4 = New-Object System.Windows.Forms.Label
    $lblSub4.Text = "Alterne recursos visuais com 1 clique. Cada item l$([char]0x00EA) o estado atual do Registro e permite voltar ao padr$([char]0x00E3)o a qualquer momento."
    $lblSub4.ForeColor = $fgMuted
    $lblSub4.Location = New-Object System.Drawing.Point(14, 32); $lblSub4.Size = New-Object System.Drawing.Size(844, 20)
    $pnlTop4.Controls.Add($lblSub4)

    $pnlList4 = New-Object System.Windows.Forms.Panel
    $pnlList4.Location = New-Object System.Drawing.Point(0, 68)
    $pnlList4.Size = New-Object System.Drawing.Size(872, 434)
    $pnlList4.BackColor = $bgMain
    $pnlList4.AutoScroll = $true
    $tabPanel4.Controls.Add($pnlList4)

    $btnRestartExp4 = New-Object System.Windows.Forms.Button
    $btnRestartExp4.Text = "Reiniciar Explorer"; $btnRestartExp4.BackColor = $accent; $btnRestartExp4.ForeColor = [System.Drawing.Color]::White
    $btnRestartExp4.Font = $fontSec; $btnRestartExp4.FlatStyle = "Flat"; $btnRestartExp4.FlatAppearance.BorderSize = 0
    $btnRestartExp4.Location = New-Object System.Drawing.Point(0, 512); $btnRestartExp4.Size = New-Object System.Drawing.Size(190, 36)
    $tabPanel4.Controls.Add($btnRestartExp4)

    $btnRefresh4 = New-Object System.Windows.Forms.Button
    $btnRefresh4.Text = "Atualizar Status"; $btnRefresh4.BackColor = $bgInput; $btnRefresh4.ForeColor = $fgText
    $btnRefresh4.FlatStyle = "Flat"; $btnRefresh4.FlatAppearance.BorderColor = $borderCol
    $btnRefresh4.Location = New-Object System.Drawing.Point(202, 512); $btnRefresh4.Size = New-Object System.Drawing.Size(150, 36)
    $tabPanel4.Controls.Add($btnRefresh4)

    $lblStatus4 = New-Object System.Windows.Forms.Label
    $lblStatus4.Text = "Pronto. Clique em qualquer bot$([char]0x00E3)o acima para alternar."
    $lblStatus4.ForeColor = $fgMuted
    $lblStatus4.Location = New-Object System.Drawing.Point(366, 520); $lblStatus4.Size = New-Object System.Drawing.Size(506, 22)
    $tabPanel4.Controls.Add($lblStatus4)

    $uiTweaks4 = @(Get-InterfaceTweaksCatalog)
    $script:UiRows4 = @()

    $updateUiRow4 = {
        param($Row)
        $isActive = $false
        try { $isActive = [bool](& $Row.Tweak.TestScript) } catch {}
        $Row.IsActive = $isActive
        if ($isActive) {
            $Row.Badge.Text = $Row.Tweak.ActiveLabel
            $Row.Badge.ForeColor = $accentOk
            $Row.Button.Text = $Row.Tweak.DisableText
            $Row.Button.BackColor = $bgInput
            $Row.Button.ForeColor = $fgText
            $Row.Button.FlatAppearance.BorderSize = 1
            $Row.Button.FlatAppearance.BorderColor = $borderCol
        }
        else {
            $Row.Badge.Text = $Row.Tweak.DefaultLabel
            $Row.Badge.ForeColor = $fgMuted
            $Row.Button.Text = $Row.Tweak.EnableText
            $Row.Button.BackColor = $accent
            $Row.Button.ForeColor = [System.Drawing.Color]::White
            $Row.Button.FlatAppearance.BorderSize = 0
        }
    }

    $refreshAllUi4 = {
        foreach ($r in $script:UiRows4) { & $updateUiRow4 -Row $r }
    }

    $rowY = 0
    foreach ($tw in $uiTweaks4) {
        $card = New-Object System.Windows.Forms.Panel
        $card.Location = New-Object System.Drawing.Point(0, $rowY)
        $card.Size = New-Object System.Drawing.Size(848, 52)
        $card.BackColor = $bgCard
        $pnlList4.Controls.Add($card)

        $lblN = New-Object System.Windows.Forms.Label
        $lblN.Text = $tw.Name
        $lblN.Font = $fontSec; $lblN.ForeColor = $fgText
        $lblN.Location = New-Object System.Drawing.Point(14, 7); $lblN.Size = New-Object System.Drawing.Size(520, 20)
        $card.Controls.Add($lblN)

        $lblD = New-Object System.Windows.Forms.Label
        $lblD.Text = $tw.Description
        $lblD.ForeColor = $fgMuted
        $lblD.Location = New-Object System.Drawing.Point(14, 27); $lblD.Size = New-Object System.Drawing.Size(520, 18)
        $card.Controls.Add($lblD)

        $lblB = New-Object System.Windows.Forms.Label
        $lblB.Font = $fontSec
        $lblB.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
        $lblB.Location = New-Object System.Drawing.Point(542, 15); $lblB.Size = New-Object System.Drawing.Size(140, 22)
        $card.Controls.Add($lblB)

        $btnA = New-Object System.Windows.Forms.Button
        $btnA.Font = $fontSec; $btnA.FlatStyle = "Flat"
        $btnA.Location = New-Object System.Drawing.Point(692, 10); $btnA.Size = New-Object System.Drawing.Size(142, 32)
        $card.Controls.Add($btnA)

        $rowObj = [PSCustomObject]@{
            Tweak    = $tw
            Badge    = $lblB
            Button   = $btnA
            IsActive = $false
        }
        $btnA.Tag = $rowObj
        $btnA.Add_Click({
                param($s, $e)
                $r = $s.Tag
                try {
                    if ($r.IsActive) {
                        & $r.Tweak.DisableScript
                        $acao = "restaurado para o padr$([char]0x00E3)o"
                    }
                    else {
                        & $r.Tweak.EnableScript
                        $acao = "ativado"
                    }
                    & $updateUiRow4 -Row $r
                    $extra = if ($r.Tweak.RequiresExplorerRestart) { " (clique em 'Reiniciar Explorer' para aplicar)." } else { "." }
                    $lblStatus4.Text = "$($r.Tweak.Name): $acao$extra"
                }
                catch {
                    $lblStatus4.Text = "Erro ao alterar '$($r.Tweak.Name)': $($_.Exception.Message)"
                }
            })

        $script:UiRows4 += $rowObj
        $rowY += 58
    }

    $btnRestartExp4.Add_Click({
            $lblStatus4.Text = "Reiniciando Windows Explorer..."
            Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 300
            Start-Process explorer.exe
            $lblStatus4.Text = "Windows Explorer reiniciado! Altera$([char]0x00E7)$([char]0x00F5)es aplicadas."
        })

    $btnRefresh4.Add_Click({
            & $refreshAllUi4
            $lblStatus4.Text = "Status atualizado a partir do Registro do Windows."
        })

    & $refreshAllUi4

    # ==========================================================================
    # ABA 5: SISTEMA (ENERGIA, WINDOWS UPDATE, DEFENDER, HIBERNACAO)
    # ==========================================================================
    # Card 1: Plano de Energia
    $pnlPower5 = New-Object System.Windows.Forms.Panel
    $pnlPower5.Location = New-Object System.Drawing.Point(0, 0)
    $pnlPower5.Size = New-Object System.Drawing.Size(872, 102)
    $pnlPower5.BackColor = $bgCard
    $tabPanel5.Controls.Add($pnlPower5)

    $lblPowerTitle5 = New-Object System.Windows.Forms.Label
    $lblPowerTitle5.Text = "1. Plano de Energia do Windows"
    $lblPowerTitle5.Font = $fontSec; $lblPowerTitle5.ForeColor = $fgText
    $lblPowerTitle5.Location = New-Object System.Drawing.Point(14, 10); $lblPowerTitle5.AutoSize = $true
    $pnlPower5.Controls.Add($lblPowerTitle5)

    $lblPowerState5 = New-Object System.Windows.Forms.Label
    $lblPowerState5.Text = "Atual: Detectando..."
    $lblPowerState5.Font = $fontSec; $lblPowerState5.ForeColor = $accentOk
    $lblPowerState5.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblPowerState5.Location = New-Object System.Drawing.Point(400, 10); $lblPowerState5.Size = New-Object System.Drawing.Size(458, 20)
    $pnlPower5.Controls.Add($lblPowerState5)

    $btnPowBal5 = New-Object System.Windows.Forms.Button
    $btnPowBal5.Text = "Equilibrado (Balanced)"; $btnPowBal5.Font = $fontSec; $btnPowBal5.FlatStyle = "Flat"
    $btnPowBal5.Location = New-Object System.Drawing.Point(14, 44); $btnPowBal5.Size = New-Object System.Drawing.Size(272, 40)
    $pnlPower5.Controls.Add($btnPowBal5)

    $btnPowHigh5 = New-Object System.Windows.Forms.Button
    $btnPowHigh5.Text = "Alto Desempenho"; $btnPowHigh5.Font = $fontSec; $btnPowHigh5.FlatStyle = "Flat"
    $btnPowHigh5.Location = New-Object System.Drawing.Point(300, 44); $btnPowHigh5.Size = New-Object System.Drawing.Size(272, 40)
    $pnlPower5.Controls.Add($btnPowHigh5)

    $btnPowUlt5 = New-Object System.Windows.Forms.Button
    $btnPowUlt5.Text = "Desempenho M$([char]0x00E1)ximo (Ultimate)"; $btnPowUlt5.Font = $fontSec; $btnPowUlt5.FlatStyle = "Flat"
    $btnPowUlt5.Location = New-Object System.Drawing.Point(586, 44); $btnPowUlt5.Size = New-Object System.Drawing.Size(272, 40)
    $pnlPower5.Controls.Add($btnPowUlt5)

    # Card 2: Windows Update
    $pnlUpd5 = New-Object System.Windows.Forms.Panel
    $pnlUpd5.Location = New-Object System.Drawing.Point(0, 110)
    $pnlUpd5.Size = New-Object System.Drawing.Size(872, 128)
    $pnlUpd5.BackColor = $bgCard
    $tabPanel5.Controls.Add($pnlUpd5)

    $lblUpdTitle5 = New-Object System.Windows.Forms.Label
    $lblUpdTitle5.Text = "2. Pol$([char]0x00ED)tica do Windows Update"
    $lblUpdTitle5.Font = $fontSec; $lblUpdTitle5.ForeColor = $fgText
    $lblUpdTitle5.Location = New-Object System.Drawing.Point(14, 10); $lblUpdTitle5.AutoSize = $true
    $pnlUpd5.Controls.Add($lblUpdTitle5)

    $lblUpdState5 = New-Object System.Windows.Forms.Label
    $lblUpdState5.Text = "Pol$([char]0x00ED)tica: Detectando..."
    $lblUpdState5.Font = $fontSec; $lblUpdState5.ForeColor = $accentOk
    $lblUpdState5.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblUpdState5.Location = New-Object System.Drawing.Point(400, 10); $lblUpdState5.Size = New-Object System.Drawing.Size(458, 20)
    $pnlUpd5.Controls.Add($lblUpdState5)

    $btnUpdDef5 = New-Object System.Windows.Forms.Button
    $btnUpdDef5.Text = "Padr$([char]0x00E3)o do Windows"; $btnUpdDef5.Font = $fontSec; $btnUpdDef5.FlatStyle = "Flat"
    $btnUpdDef5.Location = New-Object System.Drawing.Point(14, 40); $btnUpdDef5.Size = New-Object System.Drawing.Size(272, 36)
    $pnlUpd5.Controls.Add($btnUpdDef5)

    $btnUpdSec5 = New-Object System.Windows.Forms.Button
    $btnUpdSec5.Text = "Apenas Seguran$([char]0x00E7)a"; $btnUpdSec5.Font = $fontSec; $btnUpdSec5.FlatStyle = "Flat"
    $btnUpdSec5.Location = New-Object System.Drawing.Point(300, 40); $btnUpdSec5.Size = New-Object System.Drawing.Size(272, 36)
    $pnlUpd5.Controls.Add($btnUpdSec5)

    $btnUpdDis5 = New-Object System.Windows.Forms.Button
    $btnUpdDis5.Text = "Desativar Updates"; $btnUpdDis5.Font = $fontSec; $btnUpdDis5.FlatStyle = "Flat"
    $btnUpdDis5.Location = New-Object System.Drawing.Point(586, 40); $btnUpdDis5.Size = New-Object System.Drawing.Size(272, 36)
    $pnlUpd5.Controls.Add($btnUpdDis5)

    $btnUpdCheck5 = New-Object System.Windows.Forms.Button
    $btnUpdCheck5.Text = "Verificar Atualiza$([char]0x00E7)$([char]0x00F5)es"; $btnUpdCheck5.BackColor = $bgInput; $btnUpdCheck5.ForeColor = $fgText
    $btnUpdCheck5.FlatStyle = "Flat"; $btnUpdCheck5.FlatAppearance.BorderColor = $borderCol
    $btnUpdCheck5.Location = New-Object System.Drawing.Point(14, 86); $btnUpdCheck5.Size = New-Object System.Drawing.Size(210, 30)
    $pnlUpd5.Controls.Add($btnUpdCheck5)

    $btnUpdPause5 = New-Object System.Windows.Forms.Button
    $btnUpdPause5.Text = "Liberar Pausa de 20 Anos"; $btnUpdPause5.BackColor = $bgInput; $btnUpdPause5.ForeColor = $fgText
    $btnUpdPause5.FlatStyle = "Flat"; $btnUpdPause5.FlatAppearance.BorderColor = $borderCol
    $btnUpdPause5.Location = New-Object System.Drawing.Point(234, 86); $btnUpdPause5.Size = New-Object System.Drawing.Size(210, 30)
    $pnlUpd5.Controls.Add($btnUpdPause5)

    # Card 3: Windows Defender
    $pnlDef5 = New-Object System.Windows.Forms.Panel
    $pnlDef5.Location = New-Object System.Drawing.Point(0, 246)
    $pnlDef5.Size = New-Object System.Drawing.Size(872, 130)
    $pnlDef5.BackColor = $bgCard
    $tabPanel5.Controls.Add($pnlDef5)

    $lblDefTitle5 = New-Object System.Windows.Forms.Label
    $lblDefTitle5.Text = "3. Windows Defender (Antiv$([char]0x00ED)rus)"
    $lblDefTitle5.Font = $fontSec; $lblDefTitle5.ForeColor = $fgText
    $lblDefTitle5.Location = New-Object System.Drawing.Point(14, 10); $lblDefTitle5.AutoSize = $true
    $pnlDef5.Controls.Add($lblDefTitle5)

    $lblDefState5 = New-Object System.Windows.Forms.Label
    $lblDefState5.Text = "Status: Detectando..."
    $lblDefState5.Font = $fontSec; $lblDefState5.ForeColor = $accentOk
    $lblDefState5.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblDefState5.Location = New-Object System.Drawing.Point(340, 10); $lblDefState5.Size = New-Object System.Drawing.Size(518, 20)
    $pnlDef5.Controls.Add($lblDefState5)

    $btnDefToggle5 = New-Object System.Windows.Forms.Button
    $btnDefToggle5.Text = "Desativar Tempo Real"; $btnDefToggle5.BackColor = $bgInput; $btnDefToggle5.ForeColor = $fgText
    $btnDefToggle5.Font = $fontSec; $btnDefToggle5.FlatStyle = "Flat"; $btnDefToggle5.FlatAppearance.BorderColor = $borderCol
    $btnDefToggle5.Location = New-Object System.Drawing.Point(14, 42); $btnDefToggle5.Size = New-Object System.Drawing.Size(202, 36)
    $pnlDef5.Controls.Add($btnDefToggle5)

    $btnDefCpu5 = New-Object System.Windows.Forms.Button
    $btnDefCpu5.Text = "Limitar CPU (25%)"; $btnDefCpu5.BackColor = $bgInput; $btnDefCpu5.ForeColor = $fgText
    $btnDefCpu5.Font = $fontSec; $btnDefCpu5.FlatStyle = "Flat"; $btnDefCpu5.FlatAppearance.BorderColor = $borderCol
    $btnDefCpu5.Location = New-Object System.Drawing.Point(228, 42); $btnDefCpu5.Size = New-Object System.Drawing.Size(202, 36)
    $pnlDef5.Controls.Add($btnDefCpu5)

    $btnDefScan5 = New-Object System.Windows.Forms.Button
    $btnDefScan5.Text = "Varredura R$([char]0x00E1)pida"; $btnDefScan5.BackColor = $bgInput; $btnDefScan5.ForeColor = $fgText
    $btnDefScan5.Font = $fontSec; $btnDefScan5.FlatStyle = "Flat"; $btnDefScan5.FlatAppearance.BorderColor = $borderCol
    $btnDefScan5.Location = New-Object System.Drawing.Point(442, 42); $btnDefScan5.Size = New-Object System.Drawing.Size(202, 36)
    $pnlDef5.Controls.Add($btnDefScan5)

    $btnDefOpen5 = New-Object System.Windows.Forms.Button
    $btnDefOpen5.Text = "Abrir Seguran$([char]0x00E7)a do Win"; $btnDefOpen5.BackColor = $bgInput; $btnDefOpen5.ForeColor = $fgText
    $btnDefOpen5.Font = $fontSec; $btnDefOpen5.FlatStyle = "Flat"; $btnDefOpen5.FlatAppearance.BorderColor = $borderCol
    $btnDefOpen5.Location = New-Object System.Drawing.Point(656, 42); $btnDefOpen5.Size = New-Object System.Drawing.Size(202, 36)
    $pnlDef5.Controls.Add($btnDefOpen5)

    $lblDefHint5 = New-Object System.Windows.Forms.Label
    $lblDefHint5.Text = "Nota: Se a Prote$([char]0x00E7)$([char]0x00E3)o contra Adultera$([char]0x00E7)$([char]0x00E3)o (Tamper Protection) estiver ativa, desative-a em 'Abrir Seguran$([char]0x00E7)a do Win'."
    $lblDefHint5.ForeColor = $fgMuted
    $lblDefHint5.Location = New-Object System.Drawing.Point(14, 90); $lblDefHint5.Size = New-Object System.Drawing.Size(844, 24)
    $pnlDef5.Controls.Add($lblDefHint5)

    # Card 4: Hibernacao, Inicializacao Rapida e Ponto de Restauracao
    $pnlExtra5 = New-Object System.Windows.Forms.Panel
    $pnlExtra5.Location = New-Object System.Drawing.Point(0, 384)
    $pnlExtra5.Size = New-Object System.Drawing.Size(872, 108)
    $pnlExtra5.BackColor = $bgCard
    $tabPanel5.Controls.Add($pnlExtra5)

    $lblExtraTitle5 = New-Object System.Windows.Forms.Label
    $lblExtraTitle5.Text = "4. Hiberna$([char]0x00E7)$([char]0x00E3)o, Inicializa$([char]0x00E7)$([char]0x00E3)o R$([char]0x00E1)pida e Restaura$([char]0x00E7)$([char]0x00E3)o"
    $lblExtraTitle5.Font = $fontSec; $lblExtraTitle5.ForeColor = $fgText
    $lblExtraTitle5.Location = New-Object System.Drawing.Point(14, 10); $lblExtraTitle5.AutoSize = $true
    $pnlExtra5.Controls.Add($lblExtraTitle5)

    $lblExtraState5 = New-Object System.Windows.Forms.Label
    $lblExtraState5.Text = "Hiberna$([char]0x00E7)$([char]0x00E3)o: - | Inic. R$([char]0x00E1)pida: -"
    $lblExtraState5.Font = $fontSec; $lblExtraState5.ForeColor = $accentOk
    $lblExtraState5.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblExtraState5.Location = New-Object System.Drawing.Point(400, 10); $lblExtraState5.Size = New-Object System.Drawing.Size(458, 20)
    $pnlExtra5.Controls.Add($lblExtraState5)

    $btnHib5 = New-Object System.Windows.Forms.Button
    $btnHib5.Text = "Alternar Hiberna$([char]0x00E7)$([char]0x00E3)o"; $btnHib5.BackColor = $bgInput; $btnHib5.ForeColor = $fgText
    $btnHib5.Font = $fontSec; $btnHib5.FlatStyle = "Flat"; $btnHib5.FlatAppearance.BorderColor = $borderCol
    $btnHib5.Location = New-Object System.Drawing.Point(14, 46); $btnHib5.Size = New-Object System.Drawing.Size(272, 40)
    $pnlExtra5.Controls.Add($btnHib5)

    $btnFastBoot5 = New-Object System.Windows.Forms.Button
    $btnFastBoot5.Text = "Alternar Inic. R$([char]0x00E1)pida"; $btnFastBoot5.BackColor = $bgInput; $btnFastBoot5.ForeColor = $fgText
    $btnFastBoot5.Font = $fontSec; $btnFastBoot5.FlatStyle = "Flat"; $btnFastBoot5.FlatAppearance.BorderColor = $borderCol
    $btnFastBoot5.Location = New-Object System.Drawing.Point(300, 46); $btnFastBoot5.Size = New-Object System.Drawing.Size(272, 40)
    $pnlExtra5.Controls.Add($btnFastBoot5)

    $btnRestorePt5 = New-Object System.Windows.Forms.Button
    $btnRestorePt5.Text = "Criar Ponto de Restaura$([char]0x00E7)$([char]0x00E3)o"; $btnRestorePt5.BackColor = $bgInput; $btnRestorePt5.ForeColor = $fgText
    $btnRestorePt5.Font = $fontSec; $btnRestorePt5.FlatStyle = "Flat"; $btnRestorePt5.FlatAppearance.BorderColor = $borderCol
    $btnRestorePt5.Location = New-Object System.Drawing.Point(586, 46); $btnRestorePt5.Size = New-Object System.Drawing.Size(272, 40)
    $pnlExtra5.Controls.Add($btnRestorePt5)

    # Rodape Aba 5
    $btnRefresh5 = New-Object System.Windows.Forms.Button
    $btnRefresh5.Text = "Atualizar Status do Sistema"; $btnRefresh5.BackColor = $accent; $btnRefresh5.ForeColor = [System.Drawing.Color]::White
    $btnRefresh5.Font = $fontSec; $btnRefresh5.FlatStyle = "Flat"; $btnRefresh5.FlatAppearance.BorderSize = 0
    $btnRefresh5.Location = New-Object System.Drawing.Point(0, 504); $btnRefresh5.Size = New-Object System.Drawing.Size(220, 38)
    $tabPanel5.Controls.Add($btnRefresh5)

    $lblStatus5 = New-Object System.Windows.Forms.Label
    $lblStatus5.Text = "Pronto. Selecione qualquer controle acima."
    $lblStatus5.ForeColor = $fgMuted
    $lblStatus5.Location = New-Object System.Drawing.Point(234, 513); $lblStatus5.Size = New-Object System.Drawing.Size(638, 22)
    $tabPanel5.Controls.Add($lblStatus5)

    $setToggleStyle5 = {
        param($Btn, [bool]$IsSelected)
        if ($IsSelected) {
            $Btn.BackColor = $accent
            $Btn.ForeColor = [System.Drawing.Color]::White
            $Btn.FlatAppearance.BorderSize = 0
        }
        else {
            $Btn.BackColor = $bgInput
            $Btn.ForeColor = $fgText
            $Btn.FlatAppearance.BorderSize = 1
            $Btn.FlatAppearance.BorderColor = $borderCol
        }
    }

    $script:DefRealTimeDisabled5 = $false
    $script:DefCpuLimited5 = $false
    $script:HibEnabled5 = $false
    $script:FastBootEnabled5 = $false

    $refreshSystem5 = {
        # 1. Energia
        $activeScheme = ""
        try { $activeScheme = (powercfg -getactivescheme) -join " " } catch {}
        $isBal = ($activeScheme -match "381b4222-f694-41f0-9685-ff5bb260df2e")
        $isHigh = ($activeScheme -match "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c")
        $isUlt = ($activeScheme -match "e9a42b02-d5df-448d-aa00-03f14749eb61")
        & $setToggleStyle5 -Btn $btnPowBal5  -IsSelected $isBal
        & $setToggleStyle5 -Btn $btnPowHigh5 -IsSelected $isHigh
        & $setToggleStyle5 -Btn $btnPowUlt5  -IsSelected $isUlt
        $lblPowerState5.Text = if ($isUlt) { "Atual: Desempenho M$([char]0x00E1)ximo" }
        elseif ($isHigh) { "Atual: Alto Desempenho" }
        elseif ($isBal) { "Atual: Equilibrado" }
        else { "Atual: Personalizado" }

        # 2. Windows Update
        $noAuto = $null; $deferF = $null
        try { $noAuto = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" -Name "NoAutoUpdate" -ErrorAction SilentlyContinue).NoAutoUpdate } catch {}
        try { $deferF = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" -Name "DeferFeatureUpdatesPeriodInDays" -ErrorAction SilentlyContinue).DeferFeatureUpdatesPeriodInDays } catch {}
        $updMode = if ($noAuto -eq 1) { "Disable" } elseif ($deferF -ge 30) { "Security" } else { "Default" }
        & $setToggleStyle5 -Btn $btnUpdDef5 -IsSelected ($updMode -eq "Default")
        & $setToggleStyle5 -Btn $btnUpdSec5 -IsSelected ($updMode -eq "Security")
        & $setToggleStyle5 -Btn $btnUpdDis5 -IsSelected ($updMode -eq "Disable")
        $lblUpdState5.Text = switch ($updMode) {
            "Disable" { "Pol$([char]0x00ED)tica: Desativado" }
            "Security" { "Pol$([char]0x00ED)tica: Apenas Seguran$([char]0x00E7)a" }
            default { "Pol$([char]0x00ED)tica: Padr$([char]0x00E3)o do Windows" }
        }

        # 3. Defender
        $tamper = $false; $rtDisabled = $false; $cpuLim = 50
        try {
            $mp = Get-MpComputerStatus -ErrorAction Stop
            $tamper = [bool]$mp.IsTamperProtected
            $rtDisabled = (-not [bool]$mp.RealTimeProtectionEnabled)
        }
        catch {}
        try {
            $pref = Get-MpPreference -ErrorAction Stop
            $cpuLim = [int]$pref.ScanAvgCPULoadFactor
        }
        catch {}
        $script:DefRealTimeDisabled5 = $rtDisabled
        $script:DefCpuLimited5 = ($cpuLim -gt 0 -and $cpuLim -le 25)
        $rtTxt = if ($rtDisabled) { "Desativada" } else { "Ativa" }
        $tpTxt = if ($tamper) { "Ativa" } else { "Inativa" }
        $lblDefState5.Text = "Tempo Real: $rtTxt  |  Tamper: $tpTxt  |  CPU Scan: $cpuLim%"
        $btnDefToggle5.Text = if ($rtDisabled) { "Reativar Tempo Real" } else { "Desativar Tempo Real" }
        $btnDefCpu5.Text = if ($script:DefCpuLimited5) { "Restaurar CPU (50%)" } else { "Limitar CPU (25%)" }

        # 4. Hibernacao & Fast Startup
        $script:HibEnabled5 = (Test-Path -LiteralPath "$($env:SystemDrive)\hiberfil.sys")
        $hbVal = 0
        try { $hbVal = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power" -Name "HiberbootEnabled" -ErrorAction SilentlyContinue).HiberbootEnabled } catch {}
        $script:FastBootEnabled5 = ($hbVal -eq 1)
        $hibStr = if ($script:HibEnabled5) { "Ativa" } else { "Desativada" }
        $fbStr = if ($script:FastBootEnabled5) { "Ativa" } else { "Desativada" }
        $lblExtraState5.Text = "Hiberna$([char]0x00E7)$([char]0x00E3)o: $hibStr  |  Inic. R$([char]0x00E1)pida: $fbStr"
        $btnHib5.Text = if ($script:HibEnabled5) { "Desativar Hiberna$([char]0x00E7)$([char]0x00E3)o" } else { "Ativar Hiberna$([char]0x00E7)$([char]0x00E3)o" }
        $btnFastBoot5.Text = if ($script:FastBootEnabled5) { "Desativar Inicializa$([char]0x00E7)$([char]0x00E3)o R$([char]0x00E1)pida" } else { "Ativar Inicializa$([char]0x00E7)$([char]0x00E3)o R$([char]0x00E1)pida" }
    }

    $activatePowerPlan5 = {
        param([string]$PlanName, [string]$Guid)
        $list = powercfg -list
        if ($list -notmatch $Guid) {
            powercfg -duplicatescheme $Guid | Out-Null
        }
        powercfg -setactive $Guid | Out-Null
        & $refreshSystem5
        $lblStatus5.Text = "Plano de energia alterado para: $PlanName."
    }

    $btnPowBal5.Add_Click({ & $activatePowerPlan5 -PlanName "Equilibrado" -Guid "381b4222-f694-41f0-9685-ff5bb260df2e" })
    $btnPowHigh5.Add_Click({ & $activatePowerPlan5 -PlanName "Alto Desempenho" -Guid "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c" })
    $btnPowUlt5.Add_Click({ & $activatePowerPlan5 -PlanName "Desempenho M$([char]0x00E1)ximo" -Guid "e9a42b02-d5df-448d-aa00-03f14749eb61" })

    $btnUpdDef5.Add_Click({
            reg delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "NoAutoUpdate" /f 2>$null | Out-Null
            reg delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "AUOptions" /f 2>$null | Out-Null
            reg delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "DeferFeatureUpdatesPeriodInDays" /f 2>$null | Out-Null
            reg delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "DeferQualityUpdatesPeriodInDays" /f 2>$null | Out-Null
            Set-Service -Name "wuauserv" -StartupType Manual -ErrorAction SilentlyContinue
            Start-Service -Name "wuauserv" -ErrorAction SilentlyContinue
            & $refreshSystem5
            $lblStatus5.Text = "Windows Update restaurado para o padr$([char]0x00E3)o."
        })

    $btnUpdSec5.Add_Click({
            reg delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "NoAutoUpdate" /f 2>$null | Out-Null
            reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "DeferFeatureUpdates" /t REG_DWORD /d 1 /f | Out-Null
            reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "DeferFeatureUpdatesPeriodInDays" /t REG_DWORD /d 365 /f | Out-Null
            reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "DeferQualityUpdates" /t REG_DWORD /d 1 /f | Out-Null
            reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v "DeferQualityUpdatesPeriodInDays" /t REG_DWORD /d 4 /f | Out-Null
            & $refreshSystem5
            $lblStatus5.Text = "Windows Update configurado para Apenas Seguran$([char]0x00E7)a (adiamento de recursos)."
        })

    $btnUpdDis5.Add_Click({
            reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "NoAutoUpdate" /t REG_DWORD /d 1 /f | Out-Null
            reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "AUOptions" /t REG_DWORD /d 1 /f | Out-Null
            Stop-Service -Name "wuauserv" -Force -ErrorAction SilentlyContinue
            Set-Service -Name "wuauserv" -StartupType Disabled -ErrorAction SilentlyContinue
            & $refreshSystem5
            $lblStatus5.Text = "Windows Update desativado."
        })

    $btnUpdCheck5.Add_Click({
            Start-Process "ms-settings:windowsupdate-action"
            $lblStatus5.Text = "Tela do Windows Update aberta para verifica$([char]0x00E7)$([char]0x00E3)o."
        })

    $btnUpdPause5.Add_Click({
            reg add "HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings" /v "FlightSettingsMaxPauseDays" /t REG_DWORD /d 7300 /f | Out-Null
            $lblStatus5.Text = "Limite de pausa do Windows Update estendido para 20 anos (7300 dias)."
        })

    $btnDefToggle5.Add_Click({
            try {
                $newVal = (-not $script:DefRealTimeDisabled5)
                Set-MpPreference -DisableRealtimeMonitoring $newVal -ErrorAction Stop
                & $refreshSystem5
                $lblStatus5.Text = if ($newVal) { "Prote$([char]0x00E7)$([char]0x00E3)o em Tempo Real desativada." } else { "Prote$([char]0x00E7)$([char]0x00E3)o em Tempo Real reativada." }
            }
            catch {
                $lblStatus5.Text = "Bloqueado pelo Tamper Protection. Abra 'Seguran$([char]0x00E7)a do Win' para desativar."
            }
        })

    $btnDefCpu5.Add_Click({
            try {
                $target = if ($script:DefCpuLimited5) { 50 } else { 25 }
                Set-MpPreference -ScanAvgCPULoadFactor $target -ErrorAction Stop
                & $refreshSystem5
                $lblStatus5.Text = "Limite de CPU do Defender ajustado para $target%."
            }
            catch {
                $lblStatus5.Text = "Erro ao ajustar CPU do Defender: $($_.Exception.Message)"
            }
        })

    $btnDefScan5.Add_Click({
            try {
                Start-Process powershell.exe -ArgumentList @("-NoProfile", "-Command", "Write-Host 'Iniciando Varredura Rapida do Windows Defender...' -ForegroundColor Cyan; Start-MpScan -ScanType QuickScan; Write-Host 'Varredura concluida!' -ForegroundColor Green; Pause")
                $lblStatus5.Text = "Varredura r$([char]0x00E1)pida iniciada em nova janela do PowerShell."
            }
            catch {
                $lblStatus5.Text = "Erro ao iniciar varredura."
            }
        })

    $btnDefOpen5.Add_Click({
            Start-Process "windowsdefender:"
            $lblStatus5.Text = "Seguran$([char]0x00E7)a do Windows aberta."
        })

    $btnHib5.Add_Click({
            if ($script:HibEnabled5) { powercfg -h off | Out-Null } else { powercfg -h on | Out-Null }
            & $refreshSystem5
            $lblStatus5.Text = if ($script:HibEnabled5) { "Hiberna$([char]0x00E7)$([char]0x00E3)o ativada." } else { "Hiberna$([char]0x00E7)$([char]0x00E3)o desativada." }
        })

    $btnFastBoot5.Add_Click({
            $v = if ($script:FastBootEnabled5) { 0 } else { 1 }
            reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power" /v "HiberbootEnabled" /t REG_DWORD /d $v /f | Out-Null
            & $refreshSystem5
            $lblStatus5.Text = if ($v -eq 1) { "Inicializa$([char]0x00E7)$([char]0x00E3)o R$([char]0x00E1)pida ativada." } else { "Inicializa$([char]0x00E7)$([char]0x00E3)o R$([char]0x00E1)pida desativada." }
        })

    $btnRestorePt5.Add_Click({
            $lblStatus5.Text = "Criando Ponto de Restaura$([char]0x00E7)$([char]0x00E3)o... Aguarde..."
            $form.Refresh()
            try {
                Enable-ComputerRestore -Drive $env:SystemDrive -ErrorAction SilentlyContinue
                Checkpoint-Computer -Description "CLI-DriverBackup-Manual" -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
                $lblStatus5.Text = "Ponto de Restaura$([char]0x00E7)$([char]0x00E3)o criado com sucesso!"
            }
            catch {
                $lblStatus5.Text = "Aviso ao criar Ponto de Restaura$([char]0x00E7)$([char]0x00E3)o: $($_.Exception.Message)"
            }
        })

    $btnRefresh5.Add_Click({
            & $refreshSystem5
            $lblStatus5.Text = "Status do sistema atualizado."
        })

    & $refreshSystem5

    # ==========================================================================
    # ABA 6: HARDWARE (INVENTARIO, TEMPO REAL, SENSORES VIA DLL E ESTRESSE CPU)
    # ==========================================================================
    $btnHwCpu = New-Object System.Windows.Forms.Button
    $btnHwCpu.Text = "CPU"; $btnHwCpu.Font = $fontSec; $btnHwCpu.FlatStyle = "Flat"; $btnHwCpu.FlatAppearance.BorderSize = 0
    $btnHwCpu.Location = New-Object System.Drawing.Point(0, 0); $btnHwCpu.Size = New-Object System.Drawing.Size(139, 32)
    $tabPanel6.Controls.Add($btnHwCpu)

    $btnHwBoard = New-Object System.Windows.Forms.Button
    $btnHwBoard.Text = "Placa-M$([char]0x00E3)e"; $btnHwBoard.Font = $fontSec; $btnHwBoard.FlatStyle = "Flat"; $btnHwBoard.FlatAppearance.BorderSize = 0
    $btnHwBoard.Location = New-Object System.Drawing.Point(147, 0); $btnHwBoard.Size = New-Object System.Drawing.Size(139, 32)
    $tabPanel6.Controls.Add($btnHwBoard)

    $btnHwMem = New-Object System.Windows.Forms.Button
    $btnHwMem.Text = "Mem$([char]0x00F3)ria"; $btnHwMem.Font = $fontSec; $btnHwMem.FlatStyle = "Flat"; $btnHwMem.FlatAppearance.BorderSize = 0
    $btnHwMem.Location = New-Object System.Drawing.Point(294, 0); $btnHwMem.Size = New-Object System.Drawing.Size(139, 32)
    $tabPanel6.Controls.Add($btnHwMem)

    $btnHwGpu = New-Object System.Windows.Forms.Button
    $btnHwGpu.Text = "GPU"; $btnHwGpu.Font = $fontSec; $btnHwGpu.FlatStyle = "Flat"; $btnHwGpu.FlatAppearance.BorderSize = 0
    $btnHwGpu.Location = New-Object System.Drawing.Point(441, 0); $btnHwGpu.Size = New-Object System.Drawing.Size(139, 32)
    $tabPanel6.Controls.Add($btnHwGpu)

    $btnHwDisk = New-Object System.Windows.Forms.Button
    $btnHwDisk.Text = "Discos"; $btnHwDisk.Font = $fontSec; $btnHwDisk.FlatStyle = "Flat"; $btnHwDisk.FlatAppearance.BorderSize = 0
    $btnHwDisk.Location = New-Object System.Drawing.Point(588, 0); $btnHwDisk.Size = New-Object System.Drawing.Size(139, 32)
    $tabPanel6.Controls.Add($btnHwDisk)

    $btnHwStress = New-Object System.Windows.Forms.Button
    $btnHwStress.Text = "Sensores/Estresse"; $btnHwStress.Font = $fontSec; $btnHwStress.FlatStyle = "Flat"; $btnHwStress.FlatAppearance.BorderSize = 0
    $btnHwStress.Location = New-Object System.Drawing.Point(735, 0); $btnHwStress.Size = New-Object System.Drawing.Size(137, 32)
    $tabPanel6.Controls.Add($btnHwStress)

    # Sub-paineis (872 x 462)
    $pnlHwCpu = New-Object System.Windows.Forms.Panel; $pnlHwCpu.Location = New-Object System.Drawing.Point(0, 40); $pnlHwCpu.Size = New-Object System.Drawing.Size(872, 462); $pnlHwCpu.BackColor = $bgCard; $tabPanel6.Controls.Add($pnlHwCpu)
    $pnlHwBoard = New-Object System.Windows.Forms.Panel; $pnlHwBoard.Location = New-Object System.Drawing.Point(0, 40); $pnlHwBoard.Size = New-Object System.Drawing.Size(872, 462); $pnlHwBoard.BackColor = $bgCard; $pnlHwBoard.Visible = $false; $tabPanel6.Controls.Add($pnlHwBoard)
    $pnlHwMem = New-Object System.Windows.Forms.Panel; $pnlHwMem.Location = New-Object System.Drawing.Point(0, 40); $pnlHwMem.Size = New-Object System.Drawing.Size(872, 462); $pnlHwMem.BackColor = $bgCard; $pnlHwMem.Visible = $false; $tabPanel6.Controls.Add($pnlHwMem)
    $pnlHwGpu = New-Object System.Windows.Forms.Panel; $pnlHwGpu.Location = New-Object System.Drawing.Point(0, 40); $pnlHwGpu.Size = New-Object System.Drawing.Size(872, 462); $pnlHwGpu.BackColor = $bgCard; $pnlHwGpu.Visible = $false; $tabPanel6.Controls.Add($pnlHwGpu)
    $pnlHwDisk = New-Object System.Windows.Forms.Panel; $pnlHwDisk.Location = New-Object System.Drawing.Point(0, 40); $pnlHwDisk.Size = New-Object System.Drawing.Size(872, 462); $pnlHwDisk.BackColor = $bgCard; $pnlHwDisk.Visible = $false; $tabPanel6.Controls.Add($pnlHwDisk)
    $pnlHwStress = New-Object System.Windows.Forms.Panel; $pnlHwStress.Location = New-Object System.Drawing.Point(0, 40); $pnlHwStress.Size = New-Object System.Drawing.Size(872, 462); $pnlHwStress.BackColor = $bgMain; $pnlHwStress.Visible = $false; $tabPanel6.Controls.Add($pnlHwStress)

    # --- SUB-ABA 1: CPU (TEMPO REAL + INVENTARIO) ---
    $lblCpuLive6 = New-Object System.Windows.Forms.Label
    $lblCpuLive6.Text = "Tempo Real: Uso -- %  |  Clock -- MHz  |  Temp -- $([char]0x00B0)C  |  VCore -- V  |  -- W"
    $lblCpuLive6.Font = $fontSec; $lblCpuLive6.ForeColor = $accentOk
    $lblCpuLive6.Location = New-Object System.Drawing.Point(18, 14); $lblCpuLive6.Size = New-Object System.Drawing.Size(836, 22)
    $pnlHwCpu.Controls.Add($lblCpuLive6)

    $txtHwCpu = New-Object System.Windows.Forms.TextBox
    $txtHwCpu.Multiline = $true; $txtHwCpu.ReadOnly = $true; $txtHwCpu.BorderStyle = "None"; $txtHwCpu.ScrollBars = "None"; $txtHwCpu.TabStop = $false
    $txtHwCpu.BackColor = $bgCard; $txtHwCpu.ForeColor = $fgText; $txtHwCpu.Font = $fontMono
    $txtHwCpu.Location = New-Object System.Drawing.Point(18, 46); $txtHwCpu.Size = New-Object System.Drawing.Size(836, 350)
    $txtHwCpu.Text = "Carregando informa$([char]0x00E7)$([char]0x00F5)es de hardware..."
    $pnlHwCpu.Controls.Add($txtHwCpu)

    # --- BOTAO CPU-Z PORTATIL (LOCAL TOOLS / REPOSITORIO GITHUB) ---
    $btnCpuZ6 = New-Object System.Windows.Forms.Button
    $btnCpuZ6.Text = "Abrir CPU-Z (CPU / Placa-M$([char]0x00E3)e / RAM)"
    $btnCpuZ6.Font = $fontSec
    $btnCpuZ6.FlatStyle = "Flat"
    $btnCpuZ6.FlatAppearance.BorderSize = 1
    $btnCpuZ6.FlatAppearance.BorderColor = $borderCol
    $btnCpuZ6.BackColor = $bgInput
    $btnCpuZ6.ForeColor = $fgText
    $btnCpuZ6.Location = New-Object System.Drawing.Point(18, 408)
    $btnCpuZ6.Size = New-Object System.Drawing.Size(365, 32)
    $pnlHwCpu.Controls.Add($btnCpuZ6)

    $pnlHwCpu.Add_HandleCreated({
        $mainWin = $pnlHwCpu.FindForm()
        if ($mainWin -and -not $script:CpuZCleanupRegistered6) {
            $script:CpuZCleanupRegistered6 = $true
            $mainWin.Add_FormClosing({
                $cpuzTemp = Join-Path $env:TEMP "CLI-Master-DiagCPU"
                if (Test-Path -LiteralPath $cpuzTemp) {
                    Get-Process -Name "cpuz_x64", "cpuz_x32", "cpuz" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
                    Remove-Item -LiteralPath $cpuzTemp -Recurse -Force -ErrorAction SilentlyContinue
                }
            })
        }
    })

    $btnCpuZ6.Add_Click({
        $exeName = if ([Environment]::Is64BitOperatingSystem) { "cpuz_x64.exe" } else { "cpuz_x32.exe" }
        $extractDir = Join-Path $env:TEMP "CLI-Master-DiagCPU"

        $cachedExe = Get-ChildItem -Path $extractDir -Filter $exeName -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cachedExe) {
            $lblStatus6.Text = "Abrindo CPU-Z..."
            Start-Process -FilePath $cachedExe.FullName
            return
        }

        $btnCpuZ6.Enabled = $false
        $ownerForm = $pnlHwCpu.FindForm()

        $modal = New-Object System.Windows.Forms.Form
        $modal.Text = "Carregando Ferramenta"
        $modal.Size = New-Object System.Drawing.Size(400, 135)
        $modal.FormBorderStyle = "FixedDialog"
        $modal.ControlBox = $false
        $modal.StartPosition = "Manual"; if ($ownerForm) { $modal.Location = New-Object System.Drawing.Point(($ownerForm.Location.X + [int](($ownerForm.Width - $modal.Width) / 2)), ($ownerForm.Location.Y + [int](($ownerForm.Height - $modal.Height) / 2))) } else { $modal.StartPosition = "CenterScreen" }
        $modal.BackColor = $bgCard
        $modal.TopMost = $true
        $modal.Add_HandleCreated({
            if ($isDark) {
                try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($modal.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
            }
        })
        $modal.Add_Paint({
            param($s, $e)
            $pen = New-Object System.Drawing.Pen($accent, 2)
            $e.Graphics.DrawRectangle($pen, 1, 1, ($s.ClientSize.Width - 3), ($s.ClientSize.Height - 3))
            $pen.Dispose()
        })

        $lblModal = New-Object System.Windows.Forms.Label
        $lblModal.Text = "Aguarde, preparando o CPU-Z..."
        $lblModal.Font = $fontSec
        $lblModal.ForeColor = $fgText
        $lblModal.Location = New-Object System.Drawing.Point(20, 20)
        $lblModal.Size = New-Object System.Drawing.Size(350, 24)
        $modal.Controls.Add($lblModal)

        $pbModal = New-Object System.Windows.Forms.ProgressBar
        $pbModal.Style = "Marquee"
        $pbModal.MarqueeAnimationSpeed = 25
        $pbModal.Location = New-Object System.Drawing.Point(20, 54)
        $pbModal.Size = New-Object System.Drawing.Size(345, 20)
        $modal.Controls.Add($pbModal)

        if ($ownerForm) { $modal.Show($ownerForm) } else { $modal.Show() }
        [System.Windows.Forms.Application]::DoEvents()

        try {
            $baseDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
            $localZip = Join-Path $baseDir "tools\Diag-CPU.zip"
            $zipToUse = $null
            $isTemp = $false

            if (Test-Path -LiteralPath $localZip) {
                $lblModal.Text = "Aguarde, extraindo pacote local (tools)..."
                [System.Windows.Forms.Application]::DoEvents()
                $zipToUse = $localZip
            }
            else {
                $lblModal.Text = "Aguarde, baixando do reposit$([char]0x00F3)rio GitHub..."
                [System.Windows.Forms.Application]::DoEvents()

                $zipToUse = Join-Path $env:TEMP "Diag-CPU_Repo.zip"
                $repoUrl = ("https://" + "raw." + "githubusercontent.com" + "/marllonferreira/CLI-Master-Win/main/tools/Diag-CPU.zip")

                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                Invoke-WebRequest -Uri $repoUrl -OutFile $zipToUse -UseBasicParsing -ErrorAction Stop
                $isTemp = $true
            }

            $lblModal.Text = "Aguarde, descompactando arquivos..."
            [System.Windows.Forms.Application]::DoEvents()

            if (-not (Test-Path -LiteralPath $extractDir)) {
                New-Item -Path $extractDir -ItemType Directory -Force | Out-Null
            }

            Expand-Archive -Path $zipToUse -DestinationPath $extractDir -Force
            if ($isTemp -and (Test-Path -LiteralPath $zipToUse)) {
                Remove-Item -LiteralPath $zipToUse -Force -ErrorAction SilentlyContinue
            }

            $foundExe = Get-ChildItem -Path $extractDir -Filter $exeName -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $foundExe) {
                $foundExe = Get-ChildItem -Path $extractDir -Filter "*.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            }
            $modal.Close()
            $modal.Dispose()

            if ($foundExe) {
                $lblStatus6.Text = "CPU-Z iniciado com sucesso."
                Start-Process -FilePath $foundExe.FullName
            }
            else {
                throw "Execut$([char]0x00E1)vel $exeName n$([char]0x00E3)o encontrado dentro de tools\Diag-CPU.zip."
            }
        }
        catch {
            if ($modal -and -not $modal.IsDisposed) { $modal.Close(); $modal.Dispose() }
            $lblStatus6.Text = "Falha ao abrir CPU-Z."
            [System.Windows.Forms.MessageBox]::Show("N$([char]0x00E3)o foi poss$([char]0x00ED)vel iniciar o CPU-Z.`n`nDetalhe: $($_.Exception.Message)", "CPU-Z", "OK", "Warning")
        }
        finally {
            $btnCpuZ6.Enabled = $true
        }
    })

    # --- SUB-ABA 2: PLACA-MAE & BIOS ---
    $txtHwBoard = New-Object System.Windows.Forms.TextBox
    $txtHwBoard.Multiline = $true; $txtHwBoard.ReadOnly = $true; $txtHwBoard.BorderStyle = "None"; $txtHwBoard.ScrollBars = "None"; $txtHwBoard.TabStop = $false
    $txtHwBoard.BackColor = $bgCard; $txtHwBoard.ForeColor = $fgText; $txtHwBoard.Font = $fontMono
    $txtHwBoard.Location = New-Object System.Drawing.Point(18, 18); $txtHwBoard.Size = New-Object System.Drawing.Size(836, 426)
    $pnlHwBoard.Controls.Add($txtHwBoard)

    # --- SUB-ABA 3: MEMORIA (TEMPO REAL + PENTES INDIVIDUAIS) ---
    $lblMemLive6 = New-Object System.Windows.Forms.Label
    $lblMemLive6.Text = "Mem$([char]0x00F3)ria em Uso: -- GB / -- GB (--%)  |  Dispon$([char]0x00ED)vel: -- GB"
    $lblMemLive6.Font = $fontSec; $lblMemLive6.ForeColor = $accentOk
    $lblMemLive6.Location = New-Object System.Drawing.Point(18, 14); $lblMemLive6.Size = New-Object System.Drawing.Size(836, 22)
    $pnlHwMem.Controls.Add($lblMemLive6)

    $lblSlotSel6 = New-Object System.Windows.Forms.Label
    $lblSlotSel6.Text = "Selecionar Pente / Slot:"; $lblSlotSel6.Font = $fontSec; $lblSlotSel6.ForeColor = $fgText
    $lblSlotSel6.Location = New-Object System.Drawing.Point(18, 48); $lblSlotSel6.AutoSize = $true
    $pnlHwMem.Controls.Add($lblSlotSel6)

    $cmbSlot6 = New-StyledComboBox -X 195 -Y 44 -Width 410 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $pnlHwMem.Controls.Add($cmbSlot6.Control)

    $txtHwMem = New-Object System.Windows.Forms.TextBox
    $txtHwMem.Multiline = $true; $txtHwMem.ReadOnly = $true; $txtHwMem.BorderStyle = "None"; $txtHwMem.ScrollBars = "None"; $txtHwMem.TabStop = $false
    $txtHwMem.BackColor = $bgCard; $txtHwMem.ForeColor = $fgText; $txtHwMem.Font = $fontMono
    $txtHwMem.Location = New-Object System.Drawing.Point(18, 86); $txtHwMem.Size = New-Object System.Drawing.Size(836, 358)
    $pnlHwMem.Controls.Add($txtHwMem)

    # --- SUB-ABA 4: GPU (TEMPO REAL + INVENTARIO) ---
    $lblGpuLive6 = New-Object System.Windows.Forms.Label
    $lblGpuLive6.Text = "Tempo Real GPU: Uso -- %  |  Temp -- $([char]0x00B0)C  |  Clock -- MHz  |  VRAM Usada -- MB"
    $lblGpuLive6.Font = $fontSec; $lblGpuLive6.ForeColor = $accentOk
    $lblGpuLive6.Location = New-Object System.Drawing.Point(18, 14); $lblGpuLive6.Size = New-Object System.Drawing.Size(836, 22)
    $pnlHwGpu.Controls.Add($lblGpuLive6)

    $txtHwGpu = New-Object System.Windows.Forms.TextBox
    $txtHwGpu.Multiline = $true; $txtHwGpu.ReadOnly = $true; $txtHwGpu.BorderStyle = "None"; $txtHwGpu.ScrollBars = "None"; $txtHwGpu.TabStop = $false
    $txtHwGpu.BackColor = $bgCard; $txtHwGpu.ForeColor = $fgText; $txtHwGpu.Font = $fontMono
    $txtHwGpu.Location = New-Object System.Drawing.Point(18, 46); $txtHwGpu.Size = New-Object System.Drawing.Size(836, 350)
    $pnlHwGpu.Controls.Add($txtHwGpu)

    # --- BOTAO GPU-Z PORTATIL (LOCAL TOOLS / REPOSITORIO GITHUB) ---
    $btnGpuZ6 = New-Object System.Windows.Forms.Button
    $btnGpuZ6.Text = "Abrir GPU-Z (Detalhes da Placa de V$([char]0x00ED)deo)"
    $btnGpuZ6.Font = $fontSec
    $btnGpuZ6.FlatStyle = "Flat"
    $btnGpuZ6.FlatAppearance.BorderSize = 1
    $btnGpuZ6.FlatAppearance.BorderColor = $borderCol
    $btnGpuZ6.BackColor = $bgInput
    $btnGpuZ6.ForeColor = $fgText
    $btnGpuZ6.Location = New-Object System.Drawing.Point(18, 408)
    $btnGpuZ6.Size = New-Object System.Drawing.Size(365, 32)
    $pnlHwGpu.Controls.Add($btnGpuZ6)

    $pnlHwGpu.Add_HandleCreated({
        $mainWin = $pnlHwGpu.FindForm()
        if ($mainWin -and -not $script:GpuZCleanupRegistered6) {
            $script:GpuZCleanupRegistered6 = $true
            $mainWin.Add_FormClosing({
                $gpuzTemp = Join-Path $env:TEMP "CLI-Master-DiagGPU"
                if (Test-Path -LiteralPath $gpuzTemp) {
                    Get-Process -Name "Diag-GPU", "GPU-Z" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
                    Remove-Item -LiteralPath $gpuzTemp -Recurse -Force -ErrorAction SilentlyContinue
                }
            })
        }
    })

    $btnGpuZ6.Add_Click({
        $exeName = "Diag-GPU.exe"
        $extractDir = Join-Path $env:TEMP "CLI-Master-DiagGPU"

        $cachedExe = Get-ChildItem -Path $extractDir -Filter "*.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cachedExe) {
            $lblStatus6.Text = "Abrindo GPU-Z..."
            Start-Process -FilePath $cachedExe.FullName
            return
        }

        $btnGpuZ6.Enabled = $false
        $ownerForm = $pnlHwGpu.FindForm()

        $modal = New-Object System.Windows.Forms.Form
        $modal.Text = "Carregando Ferramenta"
        $modal.Size = New-Object System.Drawing.Size(400, 135)
        $modal.FormBorderStyle = "FixedDialog"
        $modal.ControlBox = $false
        $modal.StartPosition = "Manual"; if ($ownerForm) { $modal.Location = New-Object System.Drawing.Point(($ownerForm.Location.X + [int](($ownerForm.Width - $modal.Width) / 2)), ($ownerForm.Location.Y + [int](($ownerForm.Height - $modal.Height) / 2))) } else { $modal.StartPosition = "CenterScreen" }
        $modal.BackColor = $bgCard
        $modal.TopMost = $true
        $modal.Add_HandleCreated({
            if ($isDark) {
                try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($modal.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
            }
        })
        $modal.Add_Paint({
            param($s, $e)
            $pen = New-Object System.Drawing.Pen($accent, 2)
            $e.Graphics.DrawRectangle($pen, 1, 1, ($s.ClientSize.Width - 3), ($s.ClientSize.Height - 3))
            $pen.Dispose()
        })

        $lblModal = New-Object System.Windows.Forms.Label
        $lblModal.Text = "Aguarde, preparando o GPU-Z..."
        $lblModal.Font = $fontSec
        $lblModal.ForeColor = $fgText
        $lblModal.Location = New-Object System.Drawing.Point(20, 20)
        $lblModal.Size = New-Object System.Drawing.Size(350, 24)
        $modal.Controls.Add($lblModal)

        $pbModal = New-Object System.Windows.Forms.ProgressBar
        $pbModal.Style = "Marquee"
        $pbModal.MarqueeAnimationSpeed = 25
        $pbModal.Location = New-Object System.Drawing.Point(20, 54)
        $pbModal.Size = New-Object System.Drawing.Size(345, 20)
        $modal.Controls.Add($pbModal)

        if ($ownerForm) { $modal.Show($ownerForm) } else { $modal.Show() }
        [System.Windows.Forms.Application]::DoEvents()

        try {
            $baseDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
            $localZip = Join-Path $baseDir "tools\Diag-GPU.zip"
            $zipToUse = $null
            $isTemp = $false

            if (Test-Path -LiteralPath $localZip) {
                $lblModal.Text = "Aguarde, extraindo pacote local (tools)..."
                [System.Windows.Forms.Application]::DoEvents()
                $zipToUse = $localZip
            }
            else {
                $lblModal.Text = "Aguarde, baixando do reposit$([char]0x00F3)rio GitHub..."
                [System.Windows.Forms.Application]::DoEvents()

                $zipToUse = Join-Path $env:TEMP "Diag-GPU_Repo.zip"
                $repoUrl = ("https://" + "raw." + "githubusercontent.com" + "/marllonferreira/CLI-Master-Win/main/tools/Diag-GPU.zip")

                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                Invoke-WebRequest -Uri $repoUrl -OutFile $zipToUse -UseBasicParsing -ErrorAction Stop
                $isTemp = $true
            }

            $lblModal.Text = "Aguarde, descompactando arquivos..."
            [System.Windows.Forms.Application]::DoEvents()

            if (-not (Test-Path -LiteralPath $extractDir)) {
                New-Item -Path $extractDir -ItemType Directory -Force | Out-Null
            }

            Expand-Archive -Path $zipToUse -DestinationPath $extractDir -Force
            if ($isTemp -and (Test-Path -LiteralPath $zipToUse)) {
                Remove-Item -LiteralPath $zipToUse -Force -ErrorAction SilentlyContinue
            }

            $foundExe = Get-ChildItem -Path $extractDir -Filter $exeName -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $foundExe) {
                $foundExe = Get-ChildItem -Path $extractDir -Filter "*.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            }
            $modal.Close()
            $modal.Dispose()

            if ($foundExe) {
                $lblStatus6.Text = "GPU-Z iniciado com sucesso."
                Start-Process -FilePath $foundExe.FullName
            }
            else {
                throw "Execut$([char]0x00E1)vel $exeName n$([char]0x00E3)o encontrado dentro de tools\Diag-GPU.zip."
            }
        }
        catch {
            if ($modal -and -not $modal.IsDisposed) { $modal.Close(); $modal.Dispose() }
            $lblStatus6.Text = "Falha ao abrir GPU-Z."
            [System.Windows.Forms.MessageBox]::Show("N$([char]0x00E3)o foi poss$([char]0x00ED)vel iniciar o GPU-Z.`n`nDetalhe: $($_.Exception.Message)", "GPU-Z", "OK", "Warning")
        }
        finally {
            $btnGpuZ6.Enabled = $true
        }
    })
	
    # --- SUB-ABA 5: DISCOS (NVMe / SATA / FIRMWARE / SMART) ---
    $lblDiskLive6 = New-Object System.Windows.Forms.Label
    $lblDiskLive6.Text = "Tempo Real Disco: Uso -- %  |  Leitura: -- MB/s  |  Grava$([char]0x00E7)$([char]0x00E3)o: -- MB/s"
    $lblDiskLive6.Font = $fontSec; $lblDiskLive6.ForeColor = $accentOk
    $lblDiskLive6.Location = New-Object System.Drawing.Point(18, 14); $lblDiskLive6.Size = New-Object System.Drawing.Size(836, 22)
    $pnlHwDisk.Controls.Add($lblDiskLive6)

    $txtHwDisk = New-Object System.Windows.Forms.TextBox
    $txtHwDisk.Multiline = $true; $txtHwDisk.ReadOnly = $true; $txtHwDisk.BorderStyle = "None"; $txtHwDisk.ScrollBars = "None"; $txtHwDisk.TabStop = $false
    $txtHwDisk.BackColor = $bgCard; $txtHwDisk.ForeColor = $fgText; $txtHwDisk.Font = $fontMono
    $txtHwDisk.Location = New-Object System.Drawing.Point(18, 46); $txtHwDisk.Size = New-Object System.Drawing.Size(836, 350)
    $pnlHwDisk.Controls.Add($txtHwDisk)

    # --- BOTAO CRYSTALDISKINFO PORTATIL (LOCAL TOOLS / REPOSITORIO GITHUB) ---
    $btnCrystalDisk6 = New-Object System.Windows.Forms.Button
    $btnCrystalDisk6.Text = "Abrir CrystalDiskInfo (S.M.A.R.T. Completo)"
    $btnCrystalDisk6.Font = $fontSec
    $btnCrystalDisk6.FlatStyle = "Flat"
    $btnCrystalDisk6.FlatAppearance.BorderSize = 1
    $btnCrystalDisk6.FlatAppearance.BorderColor = $borderCol
    $btnCrystalDisk6.BackColor = $bgInput
    $btnCrystalDisk6.ForeColor = $fgText
    $btnCrystalDisk6.Location = New-Object System.Drawing.Point(18, 408)
    $btnCrystalDisk6.Size = New-Object System.Drawing.Size(365, 32)
    $pnlHwDisk.Controls.Add($btnCrystalDisk6)

    # Limpa a pasta temporaria automaticamente ao fechar a janela principal
    $pnlHwDisk.Add_HandleCreated({
            $mainWin = $pnlHwDisk.FindForm()
            if ($mainWin -and -not $script:CdiCleanupRegistered6) {
                $script:CdiCleanupRegistered6 = $true
                $mainWin.Add_FormClosing({
                        $cdiTemp = Join-Path $env:TEMP "CLI-Master-CrystalDiskInfo"
                        if (Test-Path -LiteralPath $cdiTemp) {
                            Get-Process -Name "DiskInfo64", "DiskInfo32" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
                            Remove-Item -LiteralPath $cdiTemp -Recurse -Force -ErrorAction SilentlyContinue
                        }
                    })
            }
        })

    $btnCrystalDisk6.Add_Click({
            $exeName = if ([Environment]::Is64BitOperatingSystem) { "DiskInfo64.exe" } else { "DiskInfo32.exe" }
            $extractDir = Join-Path $env:TEMP "CLI-Master-CrystalDiskInfo"

            # 1. Se ja foi extraido nesta sessao, abre na hora sem modal
            $cachedExe = Get-ChildItem -Path $extractDir -Filter $exeName -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($cachedExe) {
                $lblStatus6.Text = "Abrindo CrystalDiskInfo..."
                Start-Process -FilePath $cachedExe.FullName
                return
            }

            # 2. Cria janela modal de carregamento
            $btnCrystalDisk6.Enabled = $false
            $ownerForm = $pnlHwDisk.FindForm()

            $modal = New-Object System.Windows.Forms.Form
            $modal.Text = "Carregando Ferramenta"
            $modal.Size = New-Object System.Drawing.Size(400, 135)
            $modal.FormBorderStyle = "FixedDialog"
            $modal.ControlBox = $false
            $modal.StartPosition = "Manual"; if ($ownerForm) { $modal.Location = New-Object System.Drawing.Point(($ownerForm.Location.X + [int](($ownerForm.Width - $modal.Width) / 2)), ($ownerForm.Location.Y + [int](($ownerForm.Height - $modal.Height) / 2))) } else { $modal.StartPosition = "CenterScreen" }
            $modal.BackColor = $bgCard
            $modal.TopMost = $true
            $modal.Add_HandleCreated({
                if ($isDark) {
                    try { $val = 1; [Win32Helper]::DwmSetWindowAttribute($modal.Handle, [Win32Helper]::DWMWA_USE_IMMERSIVE_DARK_MODE, [ref]$val, 4) | Out-Null } catch {}
                }
            })
            $lblModal = New-Object System.Windows.Forms.Label
            $lblModal.Text = "Aguarde, preparando o CrystalDiskInfo..."
            $lblModal.Font = $fontSec
            $lblModal.ForeColor = $fgText
            $lblModal.Location = New-Object System.Drawing.Point(20, 20)
            $lblModal.Size = New-Object System.Drawing.Size(350, 24)
            $modal.Controls.Add($lblModal)

            $pbModal = New-Object System.Windows.Forms.ProgressBar
            $pbModal.Style = "Marquee"
            $pbModal.MarqueeAnimationSpeed = 25
            $pbModal.Location = New-Object System.Drawing.Point(20, 54)
            $pbModal.Size = New-Object System.Drawing.Size(345, 20)
            $modal.Controls.Add($pbModal)

            if ($ownerForm) { $modal.Show($ownerForm) } else { $modal.Show() }
            [System.Windows.Forms.Application]::DoEvents()

            try {
                $baseDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
                $localZip = Join-Path $baseDir "tools\CrystalDiskInfo.zip"
                $zipToUse = $null
                $isTemp = $false

                if (Test-Path -LiteralPath $localZip) {
                    $lblModal.Text = "Aguarde, extraindo pacote local (tools)..."
                    [System.Windows.Forms.Application]::DoEvents()
                    $zipToUse = $localZip
                }
                else {
                    $lblModal.Text = "Aguarde, baixando do reposit$([char]0x00F3)rio GitHub..."
                    [System.Windows.Forms.Application]::DoEvents()

                    $zipToUse = Join-Path $env:TEMP "CrystalDiskInfo_Repo.zip"
                    $ghSub = "raw"
                    $ghDom = "githubusercontent.com"
                    $ghPath = "marllonferreira/CLI-Master-Win/main/tools/CrystalDiskInfo.zip"
                    $repoUrl = "https://$ghSub.$ghDom/$ghPath"

                    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                    Invoke-WebRequest -Uri $repoUrl -OutFile $zipToUse -UseBasicParsing -ErrorAction Stop
                    $isTemp = $true

                }

                $lblModal.Text = "Aguarde, descompactando arquivos..."
                [System.Windows.Forms.Application]::DoEvents()

                if (-not (Test-Path -LiteralPath $extractDir)) {
                    New-Item -Path $extractDir -ItemType Directory -Force | Out-Null
                }

                Expand-Archive -Path $zipToUse -DestinationPath $extractDir -Force
                if ($isTemp -and (Test-Path -LiteralPath $zipToUse)) {
                    Remove-Item -LiteralPath $zipToUse -Force -ErrorAction SilentlyContinue
                }

                $foundExe = Get-ChildItem -Path $extractDir -Filter $exeName -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
                $modal.Close()
                $modal.Dispose()

                if ($foundExe) {
                    $lblStatus6.Text = "CrystalDiskInfo iniciado com sucesso."
                    Start-Process -FilePath $foundExe.FullName
                }
                else {
                    throw "Execut$([char]0x00E1)vel $exeName n$([char]0x00E3)o encontrado dentro de tools\CrystalDiskInfo.zip."
                }
            }
            catch {
                if ($modal -and -not $modal.IsDisposed) { $modal.Close(); $modal.Dispose() }
                $lblStatus6.Text = "Falha ao abrir CrystalDiskInfo."
                [System.Windows.Forms.MessageBox]::Show("N$([char]0x00E3)o foi poss$([char]0x00ED)vel iniciar o CrystalDiskInfo.`n`nDetalhe: $($_.Exception.Message)", "CrystalDiskInfo", "OK", "Warning")
            }
            finally {
                $btnCrystalDisk6.Enabled = $true
            }
        })


    # --- SUB-ABA 6: SENSORES & ESTRESSE DE CPU ---
    $pnlSensCard6 = New-Object System.Windows.Forms.Panel
    $pnlSensCard6.Location = New-Object System.Drawing.Point(0, 0); $pnlSensCard6.Size = New-Object System.Drawing.Size(872, 232); $pnlSensCard6.BackColor = $bgCard
    $pnlHwStress.Controls.Add($pnlSensCard6)

    $lblSensTitle6 = New-Object System.Windows.Forms.Label
    $lblSensTitle6.Text = "Sensores em Tempo Real (LibreHardwareMonitorLib)"
    $lblSensTitle6.Font = $fontSec; $lblSensTitle6.ForeColor = $fgText
    $lblSensTitle6.Location = New-Object System.Drawing.Point(14, 10); $lblSensTitle6.AutoSize = $true
    $pnlSensCard6.Controls.Add($lblSensTitle6)

    $lblSensSrc6 = New-Object System.Windows.Forms.Label
    $lblSensSrc6.Text = "Motor: Aguardando..."; $lblSensSrc6.ForeColor = $fgMuted
    $lblSensSrc6.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblSensSrc6.Location = New-Object System.Drawing.Point(450, 10); $lblSensSrc6.Size = New-Object System.Drawing.Size(408, 20)
    $pnlSensCard6.Controls.Add($lblSensSrc6)

    $lblCpuTempLive6 = New-Object System.Windows.Forms.Label
    $lblCpuTempLive6.Text = "Temp. CPU: -- $([char]0x00B0)C"; $lblCpuTempLive6.Font = $fontTitle; $lblCpuTempLive6.ForeColor = $accentOk
    $lblCpuTempLive6.Location = New-Object System.Drawing.Point(14, 42); $lblCpuTempLive6.Size = New-Object System.Drawing.Size(210, 30)
    $pnlSensCard6.Controls.Add($lblCpuTempLive6)

    $lblCpuMaxLive6 = New-Object System.Windows.Forms.Label
    $lblCpuMaxLive6.Text = "Pico M$([char]0x00E1)x.: -- $([char]0x00B0)C"; $lblCpuMaxLive6.Font = $fontSec; $lblCpuMaxLive6.ForeColor = $fgMuted
    $lblCpuMaxLive6.Location = New-Object System.Drawing.Point(228, 48); $lblCpuMaxLive6.Size = New-Object System.Drawing.Size(150, 22)
    $pnlSensCard6.Controls.Add($lblCpuMaxLive6)

    $lblCpuLoadLive6 = New-Object System.Windows.Forms.Label
    $lblCpuLoadLive6.Text = "Uso CPU: -- %"; $lblCpuLoadLive6.Font = $fontSec; $lblCpuLoadLive6.ForeColor = $fgText
    $lblCpuLoadLive6.Location = New-Object System.Drawing.Point(382, 48); $lblCpuLoadLive6.Size = New-Object System.Drawing.Size(262, 22)
    $pnlSensCard6.Controls.Add($lblCpuLoadLive6)

    $lblCpuVoltLive6 = New-Object System.Windows.Forms.Label
    $lblCpuVoltLive6.Text = "VCore: -- V  |  -- W"; $lblCpuVoltLive6.Font = $fontSec; $lblCpuVoltLive6.ForeColor = $fgText
    $lblCpuVoltLive6.Location = New-Object System.Drawing.Point(648, 48); $lblCpuVoltLive6.Size = New-Object System.Drawing.Size(210, 22)
    $pnlSensCard6.Controls.Add($lblCpuVoltLive6)

    $txtSensors6 = New-Object System.Windows.Forms.TextBox
    $txtSensors6.Multiline = $true; $txtSensors6.ReadOnly = $true; $txtSensors6.BorderStyle = "FixedSingle"; $txtSensors6.ScrollBars = "Vertical"; $txtSensors6.TabStop = $false
    $txtSensors6.BackColor = $bgConsole; $txtSensors6.ForeColor = $fgText; $txtSensors6.Font = $fontMono
    $txtSensors6.Location = New-Object System.Drawing.Point(14, 82); $txtSensors6.Size = New-Object System.Drawing.Size(844, 136)
    $pnlSensCard6.Controls.Add($txtSensors6)

    # Card Estresse de CPU
    $pnlStressCard6 = New-Object System.Windows.Forms.Panel
    $pnlStressCard6.Location = New-Object System.Drawing.Point(0, 240); $pnlStressCard6.Size = New-Object System.Drawing.Size(872, 222); $pnlStressCard6.BackColor = $bgCard
    $pnlHwStress.Controls.Add($pnlStressCard6)

    $lblStressTitle6 = New-Object System.Windows.Forms.Label
    $lblStressTitle6.Text = "Teste de Estresse de CPU"
    $lblStressTitle6.Font = $fontSec; $lblStressTitle6.ForeColor = $fgText
    $lblStressTitle6.Location = New-Object System.Drawing.Point(14, 12); $lblStressTitle6.AutoSize = $true
    $pnlStressCard6.Controls.Add($lblStressTitle6)

    $lblStressMode6 = New-Object System.Windows.Forms.Label
    $lblStressMode6.Text = "Modo de Estresse:"
    $lblStressMode6.Font = $fontSec; $lblStressMode6.ForeColor = $fgText
    $lblStressMode6.Location = New-Object System.Drawing.Point(14, 48); $lblStressMode6.AutoSize = $true
    $pnlStressCard6.Controls.Add($lblStressMode6)

    $cmbStressMode6 = New-StyledComboBox -X 152 -Y 44 -Width 310 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbStressMode6.AddItems(@(
            "Multi-Thread (100% - Todos os N$([char]0x00FA)cleos)",
            "Multi-Thread (50% - Carga Moderada)",
            "Single-Thread (1 Thread)"
        ))
    $cmbStressMode6.SetIndex(0)
    $pnlStressCard6.Controls.Add($cmbStressMode6.Control)

    $chkThermalLimit6 = New-Object System.Windows.Forms.CheckBox
    $chkThermalLimit6.Text = "Trava t$([char]0x00E9)rmica autom$([char]0x00E1)tica: parar se CPU atingir 92 $([char]0x00B0)C"
    $chkThermalLimit6.ForeColor = $fgText; $chkThermalLimit6.Checked = $true
    $chkThermalLimit6.Location = New-Object System.Drawing.Point(484, 47); $chkThermalLimit6.AutoSize = $true
    $pnlStressCard6.Controls.Add($chkThermalLimit6)

    $btnStressStart6 = New-Object System.Windows.Forms.Button
    $btnStressStart6.Text = "Iniciar Estresse CPU"; $btnStressStart6.BackColor = $accent; $btnStressStart6.ForeColor = [System.Drawing.Color]::White
    $btnStressStart6.Font = $fontSec; $btnStressStart6.FlatStyle = "Flat"; $btnStressStart6.FlatAppearance.BorderSize = 0
    $btnStressStart6.Location = New-Object System.Drawing.Point(14, 92); $btnStressStart6.Size = New-Object System.Drawing.Size(210, 40)
    $pnlStressCard6.Controls.Add($btnStressStart6)

    $btnStressStop6 = New-Object System.Windows.Forms.Button
    $btnStressStop6.Text = "Parar Estresse"; $btnStressStop6.BackColor = $bgInput; $btnStressStop6.ForeColor = $fgMuted
    $btnStressStop6.Font = $fontSec; $btnStressStop6.FlatStyle = "Flat"; $btnStressStop6.FlatAppearance.BorderSize = 1; $btnStressStop6.FlatAppearance.BorderColor = $borderCol
    $btnStressStop6.Location = New-Object System.Drawing.Point(236, 92); $btnStressStop6.Size = New-Object System.Drawing.Size(170, 40)
    $btnStressStop6.Enabled = $false
    $pnlStressCard6.Controls.Add($btnStressStop6)

    $lblStressTimer6 = New-Object System.Windows.Forms.Label
    $lblStressTimer6.Text = "Tempo: 00:00  |  Estado: Parado"
    $lblStressTimer6.Font = $fontSec; $lblStressTimer6.ForeColor = $fgMuted
    $lblStressTimer6.Location = New-Object System.Drawing.Point(424, 102); $lblStressTimer6.Size = New-Object System.Drawing.Size(434, 22)
    $pnlStressCard6.Controls.Add($lblStressTimer6)

    $lblStressWarn6 = New-Object System.Windows.Forms.Label
    $lblStressWarn6.Text = "Dica de bancada: Use 'Multi-Thread (100%)' para testar aquecimento e cooler, ou 'Single-Thread' para validar pico de clock por n$([char]0x00FA)cleo."
    $lblStressWarn6.ForeColor = $fgMuted
    $lblStressWarn6.Location = New-Object System.Drawing.Point(14, 152); $lblStressWarn6.Size = New-Object System.Drawing.Size(844, 48)
    $pnlStressCard6.Controls.Add($lblStressWarn6)

    # Rodape Aba 6
    $btnExportHw6 = New-Object System.Windows.Forms.Button
    $btnExportHw6.Text = "Exportar Relat$([char]0x00F3)rio (.txt)"; $btnExportHw6.BackColor = $accent; $btnExportHw6.ForeColor = [System.Drawing.Color]::White
    $btnExportHw6.Font = $fontSec; $btnExportHw6.FlatStyle = "Flat"; $btnExportHw6.FlatAppearance.BorderSize = 0
    $btnExportHw6.Location = New-Object System.Drawing.Point(0, 512); $btnExportHw6.Size = New-Object System.Drawing.Size(210, 36)
    $tabPanel6.Controls.Add($btnExportHw6)

    $btnRefreshHw6 = New-Object System.Windows.Forms.Button
    $btnRefreshHw6.Text = "Atualizar Hardware"; $btnRefreshHw6.BackColor = $bgInput; $btnRefreshHw6.ForeColor = $fgText
    $btnRefreshHw6.FlatStyle = "Flat"; $btnRefreshHw6.FlatAppearance.BorderColor = $borderCol
    $btnRefreshHw6.Location = New-Object System.Drawing.Point(222, 512); $btnRefreshHw6.Size = New-Object System.Drawing.Size(170, 36)
    $tabPanel6.Controls.Add($btnRefreshHw6)

    $chkLiveSensors6 = New-Object System.Windows.Forms.CheckBox
    $chkLiveSensors6.Text = "Tempo Real"
    $chkLiveSensors6.Font = $fontSec; $chkLiveSensors6.ForeColor = $fgText; $chkLiveSensors6.Checked = $false
    $chkLiveSensors6.Location = New-Object System.Drawing.Point(404, 519); $chkLiveSensors6.AutoSize = $true
    $tabPanel6.Controls.Add($chkLiveSensors6)

    $lblStatus6 = New-Object System.Windows.Forms.Label
    $lblStatus6.Text = "Pronto."
    $lblStatus6.ForeColor = $fgMuted
    $lblStatus6.Location = New-Object System.Drawing.Point(518, 520); $lblStatus6.Size = New-Object System.Drawing.Size(354, 22)
    $tabPanel6.Controls.Add($lblStatus6)

    $lblLoading6 = New-Object System.Windows.Forms.Label
    $lblLoading6.Text = "Carregando informa$([char]0x00E7)$([char]0x00F5)es de hardware e sensores... Aguarde..."
    $lblLoading6.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
    $lblLoading6.ForeColor = $accent
    $lblLoading6.BackColor = $bgCard
    $lblLoading6.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblLoading6.Location = New-Object System.Drawing.Point(0, 40)
    $lblLoading6.Size = New-Object System.Drawing.Size(872, 462)
    $lblLoading6.Visible = $false
    $tabPanel6.Controls.Add($lblLoading6)
    $lblLoading6.BringToFront()

    $script:HwInv6 = $null
    $script:SensorEngine6 = $null
    $script:HwInitialized6 = $false
    $script:HwLoading6 = $false
    $script:StressHandle6 = $null
    $script:StressStartDt6 = $null
    $script:PeakCpuTemp6 = $null

    $setStopButtonStyle6 = {
        param([bool]$Running)
        if ($Running) {
            $btnStressStop6.Enabled = $true
            $btnStressStop6.BackColor = [System.Drawing.Color]::FromArgb(200, 48, 48)
            $btnStressStop6.ForeColor = [System.Drawing.Color]::White
            $btnStressStop6.FlatAppearance.BorderSize = 0
        }
        else {
            $btnStressStop6.Enabled = $false
            $btnStressStop6.BackColor = $bgInput
            $btnStressStop6.ForeColor = $fgMuted
            $btnStressStop6.FlatAppearance.BorderSize = 1
            $btnStressStop6.FlatAppearance.BorderColor = $borderCol
        }
    }

    $switchHwSubTab = {
        param([int]$SubIdx)
        $script:CurrentHwSubTab = $SubIdx
        $pnlHwCpu.Visible = ($SubIdx -eq 1)
        $pnlHwBoard.Visible = ($SubIdx -eq 2)
        $pnlHwMem.Visible = ($SubIdx -eq 3)
        $pnlHwGpu.Visible = ($SubIdx -eq 4)
        $pnlHwDisk.Visible = ($SubIdx -eq 5)
        $pnlHwStress.Visible = ($SubIdx -eq 6)

        $pairs = @(
            @{ B = $btnHwCpu; I = 1 },
            @{ B = $btnHwBoard; I = 2 },
            @{ B = $btnHwMem; I = 3 },
            @{ B = $btnHwGpu; I = 4 },
            @{ B = $btnHwDisk; I = 5 },
            @{ B = $btnHwStress; I = 6 }
        )
        foreach ($p in $pairs) {
            $p.B.BackColor = if ($SubIdx -eq $p.I) { $accent } else { $bgCard }
            $p.B.ForeColor = if ($SubIdx -eq $p.I) { [System.Drawing.Color]::White } else { $fgText }
        }
    }
    $btnHwCpu.Add_Click({ & $switchHwSubTab -SubIdx 1 })
    $btnHwBoard.Add_Click({ & $switchHwSubTab -SubIdx 2 })
    $btnHwMem.Add_Click({ & $switchHwSubTab -SubIdx 3 })
    $btnHwGpu.Add_Click({ & $switchHwSubTab -SubIdx 4 })
    $btnHwDisk.Add_Click({ & $switchHwSubTab -SubIdx 5 })
    $btnHwStress.Add_Click({ & $switchHwSubTab -SubIdx 6 })
    & $switchHwSubTab -SubIdx 1

    $renderSlotMem6 = {
        if (-not $script:HwInv6 -or $script:HwInv6.Memory.Slots.Count -eq 0) {
            $txtHwMem.Text = "Nenhum pente de mem$([char]0x00F3)ria detectado via SMBIOS."
            return
        }
        $idx = $cmbSlot6.SelectedIndex
        if ($idx -lt 0 -or $idx -ge $script:HwInv6.Memory.Slots.Count) { $idx = 0 }
        $sl = $script:HwInv6.Memory.Slots[$idx]
        $voltTxt = if ($null -ne $sl.VoltageV) { "$($sl.VoltageV) V" } else { "-" }
        $halfMhz = [math]::Round($sl.SpeedMHz / 2, 0)
        $txtHwMem.Text = @(
            "=== DETALHES DO PENTE SELECIONADO ===",
            "",
            "Slot / Localiza$([char]0x00E7)$([char]0x00E3)o : $($sl.Slot)",
            "Capacidade         : $($sl.CapacityGB) GB  ($($sl.Type))",
            "Clock em Opera$([char]0x00E7)$([char]0x00E3)o : $($sl.SpeedMHz) MHz DDR (~$halfMhz MHz real) | Nom: $($sl.NominalSpeedMHz) MHz",
            "Tens$([char]0x00E3)o Configurada : $voltTxt",
            "Fabricante (ID)    : $($sl.Manufacturer)",
            "Part Number        : $($sl.PartNumber)",
            "N$([char]0x00FA)mero de S$([char]0x00E9)rie    : $($sl.Serial)",
            "",
            "=== RESUMO DE TODOS OS SLOTS ==="
        ) -join "`r`n"
        foreach ($sItem in $script:HwInv6.Memory.Slots) {
            $txtHwMem.AppendText("`r`n - $($sItem.Slot): $($sItem.CapacityGB) GB $($sItem.Type) @ $($sItem.SpeedMHz) MHz`r`n   PN: $($sItem.PartNumber)  |  Fab: $($sItem.Manufacturer)")
        }
        $txtHwMem.AppendText("`r`n`r`nNota: Mem$([char]0x00F3)rias DDR transferem 2 dados/ciclo (ex: 3200 MHz DDR = ~1600 MHz reais no barramento).")
        $measuredMem = [System.Windows.Forms.TextRenderer]::MeasureText($txtHwMem.Text, $fontMono, (New-Object System.Drawing.Size(820, 0)), [System.Windows.Forms.TextFormatFlags]::WordBreak)
        $txtHwMem.ScrollBars = if ($measuredMem.Height -gt ($txtHwMem.Height - 4)) { "Vertical" } else { "None" }
    }
    $cmbSlot6.OnSelect({ & $renderSlotMem6 })

    $populateHardwareUI6 = {
        param($inv)
        $script:HwInv6 = $inv

        $l1Txt = if ($inv.Cpu.L1CacheKB -gt 0) { "$($inv.Cpu.L1CacheKB) KB" } else { "-" }
        $txtHwCpu.Text = @(
            "=== PROCESSADOR (CPU) ===",
            "",
            "Modelo             : $($inv.Cpu.Name)",
            "Fabricante         : $($inv.Cpu.Manufacturer)",
            "Arquitetura        : $($inv.Cpu.Architecture)",
            "Socket (Placa)     : $($inv.Cpu.Socket)",
            "N$([char]0x00FA)cleos F$([char]0x00ED)sicos    : $($inv.Cpu.Cores)",
            "Threads L$([char]0x00F3)gicas    : $($inv.Cpu.Threads)",
            "Clock Base Nominal : $($inv.Cpu.MaxClockMHz) MHz",
            "Cache L1           : $l1Txt",
            "Cache L2           : $($inv.Cpu.L2CacheKB) KB",
            "Cache L3           : $($inv.Cpu.L3CacheKB) KB",
            "",
            "Nota: 'Clock Base Nominal' $([char]0x00E9) o clock de f$([char]0x00E1)brica sem Turbo Boost;",
            "o clock real com Turbo ativo $([char]0x00E9) exibido na barra verde acima."
        ) -join "`r`n"

        $txtHwBoard.Text = @(
            "=== PLACA-M$([char]0x00C3)E & BIOS ===",
            "",
            "Computador / Modelo: $($inv.Board.SystemModel)",
            "Fabricante Placa   : $($inv.Board.Manufacturer)",
            "Modelo da Placa    : $($inv.Board.Product)",
            "S$([char]0x00E9)rie da Placa     : $($inv.Board.Serial)",
            "",
            "Fabricante BIOS    : $($inv.Board.BiosVendor)",
            "Vers$([char]0x00E3)o da BIOS     : $($inv.Board.BiosVersion)",
            "Data da BIOS       : $($inv.Board.BiosDate)"
        ) -join "`r`n"

        $cmbSlot6.Items.Clear() | Out-Null
        if ($inv.Memory.Slots.Count -gt 0) {
            $cmbSlot6.AddItems(@($inv.Memory.Slots | ForEach-Object { $_.Label }))
            $cmbSlot6.SetIndex(0)
        }
        & $renderSlotMem6

        $gpuLines = @("=== PLACAS DE V$([char]0x00CD)DEO (GPU) ===", "")
        foreach ($g in $inv.Gpus) {
            $gpuLines += "Modelo             : $($g.Name)"
            $gpuLines += "VRAM               : $($g.VramGB) GB"
            $gpuLines += "Driver / Data      : $($g.DriverVersion) ($($g.DriverDate))"
            $gpuLines += "Resolu$([char]0x00E7)$([char]0x00E3)o / Taxa  : $($g.Resolution) @ $($g.RefreshRate)"
            $gpuLines += ""
        }
        $txtHwGpu.Text = $gpuLines -join "`r`n"

        $diskLines = @("=== UNIDADES DE ARMAZENAMENTO (DISCOS / SSDs) ===", "")
        foreach ($dk in $inv.Disks) {
            $diskLines += "Modelo             : $($dk.Model)"
            $diskLines += "Capacidade         : $($dk.SizeGB) GB"
            $diskLines += "Tipo / Barramento  : $($dk.MediaType)  |  $($dk.BusType)"
            $diskLines += "Firmware / Serial  : $($dk.Firmware)  |  $($dk.Serial)"
            $diskLines += "Sa$([char]0x00FA)de / Status     : $($dk.Health) ($($dk.OpStatus))"
            $diskLines += "------------------------------------------------------------"
        }
        $txtHwDisk.Text = $diskLines -join "`r`n"

        foreach ($tb in @($txtHwCpu, $txtHwBoard, $txtHwGpu, $txtHwDisk)) {
            $mSz = [System.Windows.Forms.TextRenderer]::MeasureText($tb.Text, $fontMono, (New-Object System.Drawing.Size(820, 0)), [System.Windows.Forms.TextFormatFlags]::WordBreak)
            $tb.ScrollBars = if ($mSz.Height -gt ($tb.Height - 4)) { "Vertical" } else { "None" }
        }

        if (-not $script:SensorEngine6) {
            $script:SensorEngine6 = Initialize-HardwareSensorEngine
        }
		
        if ($script:SensorEngine6.Available) {
            $lblSensSrc6.Text = "Motor: $($script:SensorEngine6.Source)"
            $lblStatus6.Text = "Lendo sensores. Aguarde..."
            [System.Windows.Forms.Application]::DoEvents()
        } else {
			
            $lblSensSrc6.Text = "Motor: Indispon$([char]0x00ED)vel (offline/sem DLL)"
            $txtSensors6.Text = "Sensores avan$([char]0x00E7)ados indispon$([char]0x00ED)veis neste ambiente ($($script:SensorEngine6.Error)).`r`nO invent$([char]0x00E1)rio completo e o teste de estresse continuam funcionando."
            $lblStatus6.Text = "Hardware carregado (sensores via DLL indispon$([char]0x00ED)veis)."
        }
        $script:HwInitialized6 = $true
        & $updateLiveView6 -Scope "All"
        $lblStatus6.Text = if ($script:SensorEngine6.Available) { "Hardware e sensores carregados." } else { "Hardware carregado (sensores via DLL indispon$([char]0x00ED)veis)." }
        $lblLoading6.Visible = $false
        $btnRefreshHw6.Enabled = $true
        if ($chkLiveSensors6.Checked) { $sensorTimer6.Start() }
    }

    $hwLoadTimer6 = New-Object System.Windows.Forms.Timer
    $hwLoadTimer6.Interval = 150
    $script:HwBgPS6 = $null
    $script:HwBgAsync6 = $null

    $hwLoadTimer6.Add_Tick({
            if ($script:HwBgAsync6 -and $script:HwBgAsync6.IsCompleted) {
                $hwLoadTimer6.Stop()
                $invRes = $null
                try { $invRes = $script:HwBgPS6.EndInvoke($script:HwBgAsync6) | Select-Object -First 1 } catch {}
                try { if ($script:HwBgPS6) { $script:HwBgPS6.Dispose() } } catch {}
                $script:HwLoading6 = $false
                if ($invRes) {
                    & $populateHardwareUI6 -inv $invRes
                }
                else {
                    $lblLoading6.Visible = $false
                    $btnRefreshHw6.Enabled = $true
                    $lblStatus6.Text = "Falha ao ler informa$([char]0x00E7)$([char]0x00F5)es de hardware."
                }
            }
        })

    $loadHardwareData6 = {
        if ($script:HwLoading6) { return }
        $script:HwLoading6 = $true
        $btnRefreshHw6.Enabled = $false
        $lblLoading6.Visible = $true
        $lblLoading6.BringToFront()
        $lblStatus6.Text = "Carregando informa$([char]0x00E7)$([char]0x00F5)es de hardware"

        $rs = [runspacefactory]::CreateRunspace()
        $rs.Open()
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        $fnResMem = ${function:Resolve-MemoryTypeName}.ToString()
        $fnGetInv = ${function:Get-HardwareInventory}.ToString()
        [void]$ps.AddScript("function Resolve-MemoryTypeName { $fnResMem }`nfunction Get-HardwareInventory { $fnGetInv }`nGet-HardwareInventory")
        $script:HwBgPS6 = $ps
        $script:HwBgAsync6 = $ps.BeginInvoke()
        $hwLoadTimer6.Start()
    }

    $updateLiveView6 = {
        param([string]$Scope = "All")
        $snap = Get-HardwareSensorsSnapshot -Engine $script:SensorEngine6 -Scope $Scope

        if ($Scope -in @("All", "Memory") -and $null -ne $snap.MemUsedGB -and $script:HwInv6) {
            $clkMemTxt = if ($script:HwInv6.Memory.Slots.Count -gt 0) { "$($script:HwInv6.Memory.Slots[0].SpeedMHz) MHz" } else { "-" }
            $lblMemLive6.Text = "RAM em Uso: $($snap.MemUsedGB) / $($script:HwInv6.Memory.TotalGB) GB ($($snap.MemLoadPct)%)  |  Livre: $($snap.MemAvailGB) GB  |  Clock BIOS: $clkMemTxt"
        }
        if ($Scope -in @("All", "Disk") -and $null -ne $snap.DiskLoadPct) {
            $dTempExtra = if ($snap.DiskTemps.Count -gt 0) { "  |  $($snap.DiskTemps[0])" } else { "" }
            $lblDiskLive6.Text = "Tempo Real Disco: Uso $($snap.DiskLoadPct) %  |  Leitura: $($snap.DiskReadMBs) MB/s  |  Grava$([char]0x00E7)$([char]0x00E3)o: $($snap.DiskWriteMBs) MB/s$dTempExtra"
        }

        if ($script:SensorEngine6 -and $script:SensorEngine6.Available) {
            $tStr = if ($null -ne $snap.CpuTemp) { "$($snap.CpuTemp) $([char]0x00B0)C" } else { "-- $([char]0x00B0)C" }
            $uStr = if ($null -ne $snap.CpuLoadPct) { if ($null -ne $snap.CpuUtilPct) { "$($snap.CpuLoadPct) % (Win: $($snap.CpuUtilPct) %)" } else { "$($snap.CpuLoadPct) %" } } else { "-- %" }
            $cStr = if ($null -ne $snap.CpuClockMHz) { "$($snap.CpuClockMHz) MHz" } else { "-- MHz" }
            $vStr = if ($null -ne $snap.CpuVoltage) { "$($snap.CpuVoltage) V" } else { "-- V" }
            $pStr = if ($null -ne $snap.CpuPowerW) { "$($snap.CpuPowerW) W" } else { "N/D" }

            if ($Scope -in @("All", "Cpu")) {
                $lblCpuLive6.Text = "Tempo Real: Uso $uStr  |  Clock $cStr  |  Temp $tStr  |  VCore $vStr  |  Pot$([char]0x00EA)ncia: $pStr"
            }

            if ($Scope -in @("All", "Gpu")) {
                $gT = if ($null -ne $snap.GpuTemp) { "$($snap.GpuTemp) $([char]0x00B0)C" } else { "N/D" }
                $gL = if ($null -ne $snap.GpuLoadPct) { "$($snap.GpuLoadPct) %" } else { "-- %" }
                $gC = if ($null -ne $snap.GpuClockMHz) { "$($snap.GpuClockMHz) MHz" } else { "N/D" }
                $gM = if ($null -ne $snap.GpuMemMB) { "$($snap.GpuMemMB) MB" } else { "-- MB" }
                $lblGpuLive6.Text = "Tempo Real GPU: Uso $gL  |  Temp $gT  |  Clock $gC  |  Mem$([char]0x00F3)ria GPU Usada: $gM"
            }

            if ($Scope -eq "All") {
                if ($null -ne $snap.CpuTemp) {
                    $lblCpuTempLive6.Text = "Temp. CPU: $($snap.CpuTemp) $([char]0x00B0)C"
                    $lblCpuTempLive6.ForeColor = if ($snap.CpuTemp -ge 85) { [System.Drawing.Color]::FromArgb(235, 75, 75) } elseif ($snap.CpuTemp -ge 72) { [System.Drawing.Color]::FromArgb(235, 175, 45) } else { $accentOk }
                    if ($null -eq $script:PeakCpuTemp6 -or $snap.CpuTemp -gt $script:PeakCpuTemp6) { $script:PeakCpuTemp6 = $snap.CpuTemp }
                    $lblCpuMaxLive6.Text = "Pico M$([char]0x00E1)x.: $($script:PeakCpuTemp6) $([char]0x00B0)C"
                }
                if ($null -ne $snap.CpuLoadPct) { $lblCpuLoadLive6.Text = if ($null -ne $snap.CpuUtilPct) { "Uso CPU: $($snap.CpuLoadPct) % (Win: $($snap.CpuUtilPct) %)" } else { "Uso CPU: $($snap.CpuLoadPct) %" } }
                $lblCpuVoltLive6.Text = "VCore: $vStr  |  $pStr"

                $gT = if ($null -ne $snap.GpuTemp) { "$($snap.GpuTemp) $([char]0x00B0)C" } else { "N/D" }
                $gL = if ($null -ne $snap.GpuLoadPct) { "$($snap.GpuLoadPct) %" } else { "-- %" }
                $gC = if ($null -ne $snap.GpuClockMHz) { "$($snap.GpuClockMHz) MHz" } else { "N/D" }
                $lines = @()
                if ($null -ne $snap.CpuClockMHz) { $lines += "Clock M$([char]0x00E9)dio N$([char]0x00FA)cleos : $($snap.CpuClockMHz) MHz" }
                if ($snap.GpuName) { $lines += "GPU ($($snap.GpuName)): Temp $gT | Uso $gL | Clock $gC" }
                if ($snap.DiskTemps.Count -gt 0) { $lines += "Discos: " + ($snap.DiskTemps -join "  |  ") }
                if ($snap.FansRpm.Count -gt 0) { $lines += "Ventoinhas: " + ($snap.FansRpm -join "  |  ") }
                if ($lines.Count -eq 0) { $lines += "Aguardando leitura dos sensores..." }
                $txtSensors6.Text = $lines -join "`r`n"

                if ($script:StressHandle6 -and $chkThermalLimit6.Checked -and $null -ne $snap.CpuTemp -and $snap.CpuTemp -ge 92) {
                    if ($null -eq $script:ThermalOverTicks6) { $script:ThermalOverTicks6 = 0 }
                    $script:ThermalOverTicks6++
                    if ($script:ThermalOverTicks6 -ge 2) {
                        $script:ThermalOverTicks6 = 0
                        Stop-CpuStressWorkers -StressHandle $script:StressHandle6
                        $script:StressHandle6 = $null
                        $btnStressStart6.Enabled = $true
                        & $setStopButtonStyle6 -Running $false
                        $lblStressTimer6.Text = "PARADO POR TRAVA T$([char]0x00C9)RMICA ($($snap.CpuTemp) $([char]0x00B0)C)"
                        $lblStressTimer6.ForeColor = [System.Drawing.Color]::FromArgb(235, 75, 75)
                        $lblStatus6.Text = "Estresse interrompido: CPU manteve >= 92 $([char]0x00B0)C por 3s ($($snap.CpuTemp) $([char]0x00B0)C)!"
                    }
                }
                else {
                    $script:ThermalOverTicks6 = 0
                }

            }
        }
    }

    $sensorTimer6 = New-Object System.Windows.Forms.Timer
    $sensorTimer6.Interval = 1500
    $sensorTimer6.Add_Tick({
            if (-not $tabPanel6.Visible -and -not $script:StressHandle6) { $sensorTimer6.Stop(); return }
            if (-not $chkLiveSensors6.Checked -and -not $script:StressHandle6) { $sensorTimer6.Stop(); return }

            $scope = if ($script:StressHandle6) {
                "All"
            }
            else {
                switch ($script:CurrentHwSubTab) {
                    1 { "Cpu" }
                    2 { "None" }
                    3 { "Memory" }
                    4 { "Gpu" }
                    5 { "Disk" }
                    6 { "All" }
                    default { "None" }
                }
            }
            if ($scope -ne "None") { & $updateLiveView6 -Scope $scope }

            if ($script:StressHandle6 -and $script:StressStartDt6) {
                $el = (Get-Date) - $script:StressStartDt6
                $tsStr = "{0:mm\:ss}" -f $el
                $lblStressTimer6.Text = "Tempo: $tsStr  |  Ativo ($($script:StressHandle6.Threads) thread(s))"
                $lblStressTimer6.ForeColor = $accentOk
            }
        })

    $chkLiveSensors6.Add_CheckedChanged({
            if ($chkLiveSensors6.Checked) {
                if ($script:HwInitialized6) { & $updateLiveView6 -Scope "All" }
                $sensorTimer6.Start()
                $lblStatus6.Text = "Monitoramento em tempo real ativado."
            }
            else {
                if (-not $script:StressHandle6) { $sensorTimer6.Stop() }
                $lblStatus6.Text = "Monitoramento em tempo real pausado."
            }
        })

    $btnStressStart6.Add_Click({
            $allT = [Environment]::ProcessorCount
            $nThreads = switch ($cmbStressMode6.SelectedIndex) {
                1 { [math]::Max(1, [int]($allT / 2)) }
                2 { 1 }
                default { $allT }
            }
            $script:PeakCpuTemp6 = $null
            $script:StressStartDt6 = Get-Date
            $script:StressHandle6 = Start-CpuStressWorkers -ThreadCount $nThreads
            $btnStressStart6.Enabled = $false
            & $setStopButtonStyle6 -Running $true
            $lblStressTimer6.Text = "Tempo: 00:00  |  Ativo ($nThreads thread(s))"
            $lblStatus6.Text = "Estresse de CPU iniciado ($nThreads thread(s))."
            $sensorTimer6.Start()
        })

    $btnStressStop6.Add_Click({
            if ($script:StressHandle6) {
                Stop-CpuStressWorkers -StressHandle $script:StressHandle6
                $script:StressHandle6 = $null
            }
            $btnStressStart6.Enabled = $true
            & $setStopButtonStyle6 -Running $false
            $lblStressTimer6.Text = "Estado: Parado manualmente"
            $lblStressTimer6.ForeColor = $fgMuted
            $lblStatus6.Text = "Estresse de CPU encerrado."
        })

    $btnRefreshHw6.Add_Click({ & $loadHardwareData6 })

    $btnExportHw6.Add_Click({
            if (-not $script:HwInitialized6) { & $loadHardwareData6 }
            $sfd = New-Object System.Windows.Forms.SaveFileDialog
            $sfd.Filter = "Texto (*.txt)|*.txt"
            $sfd.FileName = "Relatorio-Hardware-$($env:COMPUTERNAME).txt"
            if ($sfd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                $rep = @(
                    "$($script:ToolName) v$($script:ToolVersion) - Relat$([char]0x00F3)rio de Hardware",
                    "Data: $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss') | M$([char]0x00E1)quina: $($env:COMPUTERNAME)",
                    "",
                    $lblCpuLive6.Text, $txtHwCpu.Text, "",
                    $txtHwBoard.Text, "",
                    $lblMemLive6.Text, $txtHwMem.Text, "",
                    $lblGpuLive6.Text, $txtHwGpu.Text, "",
                    $txtHwDisk.Text, "",
                    "=== SENSORES ===",
                    "$($lblCpuTempLive6.Text) | $($lblCpuMaxLive6.Text) | $($lblCpuVoltLive6.Text)",
                    $txtSensors6.Text
                ) -join "`r`n"
                [System.IO.File]::WriteAllText($sfd.FileName, $rep, (New-Object System.Text.UTF8Encoding($true)))
                $lblStatus6.Text = "Relat$([char]0x00F3)rio salvo em: $($sfd.FileName)"
            }
        })

    $cmbTheme.OnSelect({
            $script:ThemeChoiceIndex = $cmbTheme.SelectedIndex
            $script:InitialTabIndex = $script:CurrentTabIndex
            $script:RestartGui = $true
            $form.Close()
        })

    # ==========================================================================
    # TROCA DE ABAS E CARREGAMENTO INICIAL DOS DRIVERS
    # ==========================================================================
    $switchTab = {
        param([int]$TabIndex)
        $script:CurrentTabIndex = $TabIndex
        $tabPanel1.Visible = ($TabIndex -eq 1)
        $tabPanel2.Visible = ($TabIndex -eq 2)
        $tabPanel3.Visible = ($TabIndex -eq 3)
        $tabPanel4.Visible = ($TabIndex -eq 4)
        $tabPanel5.Visible = ($TabIndex -eq 5)
        $tabPanel6.Visible = ($TabIndex -eq 6)
        $btnTab1.BackColor = if ($TabIndex -eq 1) { $accent } else { $bgCard }
        $btnTab1.ForeColor = if ($TabIndex -eq 1) { [System.Drawing.Color]::White } else { $fgText }
        $btnTab2.BackColor = if ($TabIndex -eq 2) { $accent } else { $bgCard }
        $btnTab2.ForeColor = if ($TabIndex -eq 2) { [System.Drawing.Color]::White } else { $fgText }
        $btnTab3.BackColor = if ($TabIndex -eq 3) { $accent } else { $bgCard }
        $btnTab3.ForeColor = if ($TabIndex -eq 3) { [System.Drawing.Color]::White } else { $fgText }
        $btnTab4.BackColor = if ($TabIndex -eq 4) { $accent } else { $bgCard }
        $btnTab4.ForeColor = if ($TabIndex -eq 4) { [System.Drawing.Color]::White } else { $fgText }
        $btnTab5.BackColor = if ($TabIndex -eq 5) { $accent } else { $bgCard }
        $btnTab5.ForeColor = if ($TabIndex -eq 5) { [System.Drawing.Color]::White } else { $fgText }
        $btnTab6.BackColor = if ($TabIndex -eq 6) { $accent } else { $bgCard }
        $btnTab6.ForeColor = if ($TabIndex -eq 6) { [System.Drawing.Color]::White } else { $fgText }

        if ($TabIndex -eq 3 -and -not $script:ProfilesInitialized3) {
            & $refreshProfiles3
        }

        if ($TabIndex -eq 6) {
            if (-not $script:HwInitialized6) { & $loadHardwareData6 }
            elseif ($chkLiveSensors6.Checked) { $sensorTimer6.Start() }
        }
        else {
            if (-not $script:StressHandle6) { $sensorTimer6.Stop() }
        }
    }

    $btnTab1.Add_Click({ & $switchTab -TabIndex 1 })
    $btnTab2.Add_Click({ & $switchTab -TabIndex 2 })
    $btnTab3.Add_Click({ & $switchTab -TabIndex 3 })
    $btnTab4.Add_Click({ & $switchTab -TabIndex 4 })
    $btnTab5.Add_Click({ & $switchTab -TabIndex 5 })
    $btnTab6.Add_Click({ & $switchTab -TabIndex 6 })
    & $switchTab -TabIndex $script:InitialTabIndex

    # Carregamento assíncrono dos drivers via Runspace para não travar a janela
    $loadTimer = New-Object System.Windows.Forms.Timer
    $loadTimer.Interval = 200
    $script:BgPS = $null
    $script:BgAsync = $null

    $loadTimer.Add_Tick({
            if ($script:BgAsync -and (-not $script:BgAsync.IsCompleted)) {
                $progFill1.Width = if ($progFill1.Width -lt ($progBg1.Width - 32)) { $progFill1.Width + 24 } else { 60 }
                return
            }
            if ($script:BgAsync -and $script:BgAsync.IsCompleted) {
                $loadTimer.Stop()
                try {
                    $loaded = $script:BgPS.EndInvoke($script:BgAsync)
                    $script:AllDrivers1 = @($loaded)
                    foreach ($d in $script:AllDrivers1) { $script:CheckedMap1[$d.OriginalPath] = $true }
                }
                catch {
                    $script:AllDrivers1 = @()
                }
                finally {
                    if ($script:BgPS) { $script:BgPS.Dispose() }
                }
                $lblLoading1.Visible = $false
                $progFill1.Width = 0
                $btnStart1.Enabled = $true
                & $refreshList1
                $txtOut1.Text = "$($script:AllDrivers1.Count) driver(s) encontrado(s) e marcados. Clique em Iniciar Backup ou ajuste sua sele$([char]0x00E7)$([char]0x00E3)o."
            }
        })

    $btnLoadDrivers1.Add_Click({
            $btnLoadDrivers1.Visible = $false
            $lblLoading1.Visible = $true
            $progFill1.Width = 40
            $txtOut1.Text = "Carregando drivers do sistema... Aguarde..."

            $rs = [runspacefactory]::CreateRunspace()
            $rs.Open()
            $ps = [powershell]::Create()
            $ps.Runspace = $rs
            $fnResolve = ${function:Resolve-DriverCategory}.ToString()
            $fnGetDrv = ${function:Get-ThirdPartyDrivers}.ToString()
            [void]$ps.AddScript("function Resolve-DriverCategory { $fnResolve }`nfunction Get-ThirdPartyDrivers { $fnGetDrv }`nGet-ThirdPartyDrivers")
            $script:BgPS = $ps
            $script:BgAsync = $ps.BeginInvoke()
            $loadTimer.Start()
        })

    $form.Add_Shown({
            $form.TopMost = $true
            $form.Activate()
            $form.TopMost = $false
            $form.ActiveControl = $null

            $btnStart1.Enabled = $false
            $txtOut1.Text = "Clique em 'Carregar Lista de Drivers' ou acesse a aba Restaurar Drivers."
        })

    $form.Add_FormClosed({
            try { if ($sensorTimer6) { $sensorTimer6.Stop() } } catch {}
            try { if ($script:StressHandle6) { Stop-CpuStressWorkers -StressHandle $script:StressHandle6 } } catch {}
            try { if ($script:SensorEngine6 -and $script:SensorEngine6.Computer) { $script:SensorEngine6.Computer.Close() } } catch {}
            if (-not $script:RestartGui) { [System.Environment]::Exit(0) }
        })
    [void]$form.ShowDialog()
}

try {
    do {
        $script:RestartGui = $false
        Show-DriverBackupGUI
    } while ($script:RestartGui)
}
catch {
    try {
        $cPtr = [Win32Helper]::GetConsoleWindow()
        if ($cPtr -ne [IntPtr]::Zero) { [Win32Helper]::ShowWindow($cPtr, [Win32Helper]::SW_SHOW) | Out-Null }
    }
    catch {}
    $errMsg = "[ERRO CR$([char]0x00CD)TICO] $($_.Exception.Message)`r`n$($_.ScriptStackTrace)"
    try { $errMsg | Out-File -FilePath "$env:TEMP\driver-backup-error.log" -Encoding UTF8 -Force } catch {}
    Write-Host ""
    Write-Host $errMsg -ForegroundColor Red
    Write-Host "Log de erro salvo em: $env:TEMP\driver-backup-error.log" -ForegroundColor Yellow
    Write-Host ""
    Read-Host "Pressione ENTER para fechar"
}
