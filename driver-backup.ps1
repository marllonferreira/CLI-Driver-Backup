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
$script:ToolName    = "CLI Driver Backup"
$script:ToolVersion = "1.0.0"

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

    public const int SW_MINIMIZE = 6;
    public const int DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
}
"@
    }
} catch {}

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
    $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]$identity
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-WindowsDarkMode {
    try {
        $reg = Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" -Name "AppsUseLightTheme" -ErrorAction Stop
        return ($reg.AppsUseLightTheme -eq 0)
    } catch {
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
            } catch {
                [System.Windows.Forms.MessageBox]::Show(
                    "N$([char]0x00E3)o foi poss$([char]0x00ED)vel elevar automaticamente: $($_.Exception.Message)",
                    "Erro de Eleva$([char]0x00E7)$([char]0x00E3)o",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Error
                ) | Out-Null
            }
        }
    } else {
        [System.Windows.Forms.MessageBox]::Show(
            "Voc$([char]0x00EA) est$([char]0x00E1) executando em modo Remoto (Git / Shell) sem privil$([char]0x00E9)gios de Administrador.`n`nFeche este terminal, abra o PowerShell como Administrador e execute o comando novamente.",
            "$($script:ToolName) - Administrador Necess$([char]0x00E1)rio",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        ) | Out-Null
    }
}

function Get-SystemMetadata {
    $osInfo   = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
    $csInfo   = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    $biosInfo = Get-CimInstance -ClassName Win32_BIOS -ErrorAction SilentlyContinue

    $osCaption    = if ($osInfo) { $osInfo.Caption.Trim() } else { [System.Environment]::OSVersion.VersionString }
    $osBuild      = if ($osInfo) { $osInfo.BuildNumber } else { [System.Environment]::OSVersion.Version.Build }
    $arch         = if ($osInfo) { $osInfo.OSArchitecture } else { $env:PROCESSOR_ARCHITECTURE }
    $hostname     = $env:COMPUTERNAME
    $manufacturer = if ($csInfo -and $csInfo.Manufacturer) { $csInfo.Manufacturer.Trim() } else { "Desconhecido" }
    $model        = if ($csInfo -and $csInfo.Model) { $csInfo.Model.Trim() } else { "Generico" }
    $serial       = if ($biosInfo -and $biosInfo.SerialNumber) { $biosInfo.SerialNumber.Trim() } else { "N/D" }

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
        '^Display$'                    { return $catVideo }
        '^Net'                         { return "Rede" }
        '^(MEDIA|AudioEndpoint)$'      { return $catAudio }
        '^Bluetooth$'                  { return "Bluetooth" }
        default                        { return "Outros" }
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
            $cat     = Resolve-DriverCategory -ClassName $drv.ClassName
            $infName = [System.IO.Path]::GetFileName($drv.OriginalFileName)
            $infBase = [System.IO.Path]::GetFileNameWithoutExtension($drv.OriginalFileName)
            $ver     = if ($drv.Version) { $drv.Version.ToString() } else { "N/D" }
            $prov    = if ($drv.ProviderName) { $drv.ProviderName.Trim() } else { "Desconhecido" }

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
    } catch {}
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
        } elseif ($validSubs.Count -gt 1) {
            return [PSCustomObject]@{
                Valid          = $false
                ResolvedFolder = $FolderPath
                Reason         = "Foram encontrados $($validSubs.Count) backups nesta pasta.`nSelecione diretamente a subpasta espec$([char]0x00ED)fica do computador desejado."
                Drivers        = @()
            }
        } else {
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
        $cls  = if ($rawHead -match '(?im)^\s*Class\s*=\s*([^\r\n;]+)') { $matches[1].Trim() } else { "Outros" }
        $prov = if ($rawHead -match '(?im)^\s*Provider\s*=\s*([^\r\n;]+)') { $matches[1].Trim().Trim('"').Trim('%') } else { $f.Directory.Name }
        $cat  = Resolve-DriverCategory -ClassName $cls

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
    $container.Location  = New-Object System.Drawing.Point($X, $Y)
    $container.Size      = New-Object System.Drawing.Size($Width, $Height)
    $container.BackColor = $BorderColor

    $btn = New-Object System.Windows.Forms.Button
    $btn.Location  = New-Object System.Drawing.Point(1, 1)
    $btn.Size      = New-Object System.Drawing.Size(($Width - 2), ($Height - 2))
    $btn.BackColor = $BgInput
    $btn.ForeColor = $FgText
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 0
    $btn.FlatAppearance.MouseOverBackColor = $BgInput
    $btn.FlatAppearance.MouseDownBackColor = $BgInput
    $btn.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $btn.Padding   = New-Object System.Windows.Forms.Padding(4, 0, 22, 0)
    $container.Controls.Add($btn)

    $lblArrow = New-Object System.Windows.Forms.Label
    $lblArrow.Text      = [char]0x25BC
    $lblArrow.ForeColor = $FgText
    $lblArrow.BackColor = $BgInput
    $lblArrow.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $lblArrow.Location  = New-Object System.Drawing.Point(($Width - 22), 1)
    $lblArrow.Size      = New-Object System.Drawing.Size(20, ($Height - 2))
    $container.Controls.Add($lblArrow)
    $lblArrow.BringToFront()

    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $menu.ShowImageMargin = $false
    $menu.BackColor = $BgInput
    $menu.ForeColor = $FgText

    $state = [PSCustomObject]@{
        Control       = $container
        Button        = $btn
        Menu          = $menu
        Items         = (New-Object System.Collections.ArrayList)
        SelectedIndex = -1
        SelectedItem  = $null
        OnChanged     = $null
    }

    $state | Add-Member -MemberType ScriptMethod -Name "AddItems" -Value {
        param([array]$List)
        foreach ($item in $List) { [void]$this.Items.Add($item) }
    }
    $state | Add-Member -MemberType ScriptMethod -Name "SetIndex" -Value {
        param([int]$Idx)
        if ($Idx -ge 0 -and $Idx -lt $this.Items.Count) {
            $this.SelectedIndex = $Idx
            $this.SelectedItem  = $this.Items[$Idx]
            $this.Button.Text   = $this.Items[$Idx].ToString()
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
            $mi.Text      = $state.Items[$idx].ToString()
            $mi.BackColor = if ($idx -eq $state.SelectedIndex) { $Accent } else { $BgInput }
            $mi.ForeColor = if ($idx -eq $state.SelectedIndex) { [System.Drawing.Color]::White } else { $FgText }
            $mi.Tag       = [PSCustomObject]@{ State = $state; Idx = $idx }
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
# INTERFACE GRÁFICA MODERNA (2 ABAS: BACKUP | RESTAURAR DRIVERS)
# ==============================================================================

function Show-DriverBackupGUI {
    $execMode = Get-ExecutionMode
    $isAdmin  = Test-IsAdministrator
    $sysMeta  = Get-SystemMetadata

    if (-not $isAdmin) {
        Request-AdminElevation
        return
    }

    try {
        $consolePtr = [Win32Helper]::GetConsoleWindow()
        if ($consolePtr -ne [IntPtr]::Zero) {
            [Win32Helper]::ShowWindow($consolePtr, [Win32Helper]::SW_MINIMIZE) | Out-Null
        }
    } catch {}

    $isDark = Test-WindowsDarkMode
    if ($isDark) {
        $bgMain    = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $bgCard    = [System.Drawing.Color]::FromArgb(36, 36, 42)
        $bgInput   = [System.Drawing.Color]::FromArgb(48, 48, 56)
        $bgConsole = [System.Drawing.Color]::FromArgb(16, 16, 20)
        $fgText    = [System.Drawing.Color]::FromArgb(242, 242, 247)
        $fgMuted   = [System.Drawing.Color]::FromArgb(175, 175, 190)
        $borderCol = [System.Drawing.Color]::FromArgb(75, 75, 88)
        $accent    = [System.Drawing.Color]::FromArgb(0, 120, 215)
        $accentOk  = [System.Drawing.Color]::FromArgb(52, 199, 122)
    } else {
        $bgMain    = [System.Drawing.Color]::FromArgb(243, 243, 247)
        $bgCard    = [System.Drawing.Color]::FromArgb(255, 255, 255)
        $bgInput   = [System.Drawing.Color]::FromArgb(248, 248, 252)
        $bgConsole = [System.Drawing.Color]::FromArgb(250, 250, 252)
        $fgText    = [System.Drawing.Color]::FromArgb(24, 24, 28)
        $fgMuted   = [System.Drawing.Color]::FromArgb(95, 95, 108)
        $borderCol = [System.Drawing.Color]::FromArgb(200, 200, 212)
        $accent    = [System.Drawing.Color]::FromArgb(0, 103, 192)
        $accentOk  = [System.Drawing.Color]::FromArgb(16, 137, 62)
    }

    $fontTitle = New-Object System.Drawing.Font("Segoe UI", 13, [System.Drawing.FontStyle]::Bold)
    $fontSec   = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $fontNorm  = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Regular)
    $fontMono  = New-Object System.Drawing.Font("Consolas", 9, [System.Drawing.FontStyle]::Regular)

    # Janela Principal
    $form = New-Object System.Windows.Forms.Form
    $form.Text = "$($script:ToolName) v$($script:ToolVersion)"
    $form.Size = New-Object System.Drawing.Size(760, 710)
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
            } catch {}
        }
    })

    # --- CABEÇALHO GLOBAL ---
    $pnlHeader = New-Object System.Windows.Forms.Panel
    $pnlHeader.Location = New-Object System.Drawing.Point(16, 12)
    $pnlHeader.Size = New-Object System.Drawing.Size(712, 70)
    $pnlHeader.BackColor = $bgCard
    $form.Controls.Add($pnlHeader)

    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Text = "$($script:ToolName)  v$($script:ToolVersion)"
    $lblTitle.Font = $fontTitle
    $lblTitle.ForeColor = $fgText
    $lblTitle.Location = New-Object System.Drawing.Point(14, 8)
    $lblTitle.AutoSize = $true
    $pnlHeader.Controls.Add($lblTitle)

    $lblBadge = New-Object System.Windows.Forms.Label
    $lblBadge.Text = "Administrador [OK]"
    $lblBadge.ForeColor = $accentOk
    $lblBadge.Font = $fontSec
    $lblBadge.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblBadge.Location = New-Object System.Drawing.Point(440, 12)
    $lblBadge.Size = New-Object System.Drawing.Size(258, 22)
    $pnlHeader.Controls.Add($lblBadge)

    $lblSysInfo = New-Object System.Windows.Forms.Label
    $lblSysInfo.Text = "$($sysMeta.OSCaption) (Build $($sysMeta.OSBuild) | $($sysMeta.Architecture))  |  $($sysMeta.Manufacturer) $($sysMeta.Model)"
    $lblSysInfo.ForeColor = $fgMuted
    $lblSysInfo.Location = New-Object System.Drawing.Point(14, 40)
    $lblSysInfo.Size = New-Object System.Drawing.Size(684, 20)
    $pnlHeader.Controls.Add($lblSysInfo)

    # --- BARRA DE NAVEGAÇÃO (2 ABAS) ---
    $btnTab1 = New-Object System.Windows.Forms.Button
    $btnTab1.Text = "Backup"
    $btnTab1.Location = New-Object System.Drawing.Point(16, 90)
    $btnTab1.Size = New-Object System.Drawing.Size(352, 32)
    $btnTab1.FlatStyle = "Flat"; $btnTab1.FlatAppearance.BorderSize = 0; $btnTab1.Font = $fontSec
    $form.Controls.Add($btnTab1)

    $btnTab2 = New-Object System.Windows.Forms.Button
    $btnTab2.Text = "Restaurar Drivers"
    $btnTab2.Location = New-Object System.Drawing.Point(376, 90)
    $btnTab2.Size = New-Object System.Drawing.Size(352, 32)
    $btnTab2.FlatStyle = "Flat"; $btnTab2.FlatAppearance.BorderSize = 0; $btnTab2.Font = $fontSec
    $form.Controls.Add($btnTab2)

    $tabPanel1 = New-Object System.Windows.Forms.Panel
    $tabPanel1.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel1.Size = New-Object System.Drawing.Size(712, 534)
    $tabPanel1.BackColor = $bgMain
    $form.Controls.Add($tabPanel1)

    $tabPanel2 = New-Object System.Windows.Forms.Panel
    $tabPanel2.Location = New-Object System.Drawing.Point(16, 130)
    $tabPanel2.Size = New-Object System.Drawing.Size(712, 534)
    $tabPanel2.BackColor = $bgMain
    $tabPanel2.Visible = $false
    $form.Controls.Add($tabPanel2)

    # Metadados compartilhados
    $autoTag = if ($sysMeta.OSCaption -match "Windows 11") { "win-11" }
               elseif ($sysMeta.OSCaption -match "Windows 10") { "win-10" }
               else { ConvertTo-SafeFileName -Name $sysMeta.OSCaption }
    $safeBrand   = ConvertTo-SafeFileName -Name $sysMeta.Manufacturer
    $safeModel   = ConvertTo-SafeFileName -Name $sysMeta.Model
    $drives      = Get-AvailableDrives
    $driveLabels = @($drives | ForEach-Object { $_.Label })
    $defaultIdx  = 0
    for ($i = 0; $i -lt $drives.Count; $i++) {
        if (-not $drives[$i].IsSys -and $defaultIdx -eq 0) { $defaultIdx = $i }
    }
    $sysDrive = $env:SystemDrive.TrimEnd('\')

    # ==========================================================================
    # ABA 1: BACKUP (COMPLETO OU PERSONALIZADO + NOMES LEGÍVEIS)
    # ==========================================================================
    $pnlTop1 = New-Object System.Windows.Forms.Panel
    $pnlTop1.Location = New-Object System.Drawing.Point(0, 0)
    $pnlTop1.Size = New-Object System.Drawing.Size(712, 132)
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

    $cmbDrive1 = New-StyledComboBox -X 356 -Y 36 -Width 224 -Height 26 -BgInput $bgInput -FgText $fgText -BorderColor $borderCol -Accent $accent
    $cmbDrive1.AddItems($driveLabels)
    if ($cmbDrive1.Items.Count -gt 0) { $cmbDrive1.SetIndex($defaultIdx) }
    $pnlTop1.Controls.Add($cmbDrive1.Control)

    $btnBrowse1 = New-Object System.Windows.Forms.Button
    $btnBrowse1.Text = "Procurar..."; $btnBrowse1.BackColor = $bgInput; $btnBrowse1.ForeColor = $fgText
    $btnBrowse1.FlatStyle = "Flat"; $btnBrowse1.FlatAppearance.BorderColor = $borderCol
    $btnBrowse1.Location = New-Object System.Drawing.Point(590, 35); $btnBrowse1.Size = New-Object System.Drawing.Size(108, 28)
    $pnlTop1.Controls.Add($btnBrowse1)

    $lblFinalPath1 = New-Object System.Windows.Forms.Label
    $lblFinalPath1.ForeColor = $accent; $lblFinalPath1.Location = New-Object System.Drawing.Point(14, 68); $lblFinalPath1.Size = New-Object System.Drawing.Size(684, 20)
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
    $chkList1.Size = New-Object System.Drawing.Size(712, 186)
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
    $lblLoading1.Size = New-Object System.Drawing.Size(692, 60)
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
    $btnLoadDrivers1.Location = New-Object System.Drawing.Point(226, 213)
    $btnLoadDrivers1.Size = New-Object System.Drawing.Size(260, 40)
    $tabPanel1.Controls.Add($btnLoadDrivers1)
    $btnLoadDrivers1.BringToFront()

    $pnlOpts1 = New-Object System.Windows.Forms.Panel
    $pnlOpts1.Location = New-Object System.Drawing.Point(0, 334)
    $pnlOpts1.Size = New-Object System.Drawing.Size(712, 62)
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
    $progBg1.Location = New-Object System.Drawing.Point(0, 448); $progBg1.Size = New-Object System.Drawing.Size(712, 8); $progBg1.BackColor = $bgInput
    $tabPanel1.Controls.Add($progBg1)

    $progFill1 = New-Object System.Windows.Forms.Panel
    $progFill1.Location = New-Object System.Drawing.Point(0, 0); $progFill1.Size = New-Object System.Drawing.Size(0, 8); $progFill1.BackColor = $accent
    $progBg1.Controls.Add($progFill1)

    $txtOut1 = New-Object System.Windows.Forms.TextBox
    $txtOut1.Multiline = $true; $txtOut1.ReadOnly = $true; $txtOut1.ScrollBars = "None"
    $txtOut1.BackColor = $bgConsole; $txtOut1.ForeColor = $fgText; $txtOut1.Font = $fontMono; $txtOut1.BorderStyle = "FixedSingle"
    $txtOut1.Location = New-Object System.Drawing.Point(0, 462); $txtOut1.Size = New-Object System.Drawing.Size(712, 68)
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

        $destPath  = & $getFinalPath1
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
        $copied    = 0
        $totalSel  = @($selectedDrivers).Count
        $exportedNames = @()
        $usedNames = @{}

        $progFill1.Width = 0
        $btnStart1.Enabled = $false; $btnBrowse1.Enabled = $false; $btnOpen1.Visible = $false; $btnInfo1.Visible = $false
        $txtOut1.Text = "Exportando $totalSel pacote(s) de driver... Aguarde..."
        [System.Windows.Forms.Application]::DoEvents()

        foreach ($d in $selectedDrivers) {
            $srcFolder = Split-Path -Path $d.OriginalPath -Parent
            if (Test-Path -LiteralPath $srcFolder) {
                $catSafe  = ConvertTo-SafeFileName -Name $d.Category
                $provSafe = ConvertTo-SafeFileName -Name $d.Provider
                $infSafe  = ConvertTo-SafeFileName -Name $d.InfBase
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
                $progFill1.Width = [int](712 * ($copied / [math]::Max($totalSel, 1)))
                [System.Windows.Forms.Application]::DoEvents()
            }
        }

        $btnStart1.Enabled = $true; $btnBrowse1.Enabled = $true
        $duration = [math]::Round(((Get-Date) - $startTime).TotalSeconds, 1)
        $allFiles   = Get-ChildItem -LiteralPath $destPath -Recurse -File -ErrorAction SilentlyContinue
        $totalBytes = if ($allFiles) { ($allFiles | Measure-Object -Property Length -Sum).Sum } else { 0 }
        $totalMB    = [math]::Round(($totalBytes / 1MB), 2)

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
    $pnlTop2.Size = New-Object System.Drawing.Size(712, 102)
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
    $txtSrc2.Location = New-Object System.Drawing.Point(14, 36); $txtSrc2.Size = New-Object System.Drawing.Size(536, 26)
    $pnlTop2.Controls.Add($txtSrc2)

    $btnBrowse2 = New-Object System.Windows.Forms.Button
    $btnBrowse2.Text = "Procurar Pasta..."; $btnBrowse2.BackColor = $bgInput; $btnBrowse2.ForeColor = $fgText
    $btnBrowse2.FlatStyle = "Flat"; $btnBrowse2.FlatAppearance.BorderColor = $borderCol
    $btnBrowse2.Location = New-Object System.Drawing.Point(558, 35); $btnBrowse2.Size = New-Object System.Drawing.Size(140, 28)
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
    $chkList2.Size = New-Object System.Drawing.Size(712, 260)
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
    $progBg2.Location = New-Object System.Drawing.Point(0, 424); $progBg2.Size = New-Object System.Drawing.Size(712, 8); $progBg2.BackColor = $bgInput
    $tabPanel2.Controls.Add($progBg2)

    $progFill2 = New-Object System.Windows.Forms.Panel
    $progFill2.Location = New-Object System.Drawing.Point(0, 0); $progFill2.Size = New-Object System.Drawing.Size(0, 8); $progFill2.BackColor = $accent
    $progBg2.Controls.Add($progFill2)

    $txtOut2 = New-Object System.Windows.Forms.TextBox
    $txtOut2.Multiline = $true; $txtOut2.ReadOnly = $true; $txtOut2.ScrollBars = "None"
    $txtOut2.BackColor = $bgConsole; $txtOut2.ForeColor = $fgText; $txtOut2.Font = $fontMono; $txtOut2.BorderStyle = "FixedSingle"
    $txtOut2.Location = New-Object System.Drawing.Point(0, 438); $txtOut2.Size = New-Object System.Drawing.Size(712, 92)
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
        } else {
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
            $progFill2.Width = if ($progFill2.Width -lt 660) { $progFill2.Width + 14 } else { 60 }
        }
        if ($script:Proc2 -and $script:Proc2.HasExited) {
            $timer2.Stop()
            $exitCode = $script:Proc2.ExitCode
            $oemEnc = [System.Text.Encoding]::GetEncoding(850)
            $out = if (Test-Path -LiteralPath $script:TmpOut2) { [System.IO.File]::ReadAllText($script:TmpOut2, $oemEnc) } else { "" }
            $err = if (Test-Path -LiteralPath $script:TmpErr2) { [System.IO.File]::ReadAllText($script:TmpErr2, $oemEnc) } else { "" }
            Remove-Item -LiteralPath $script:TmpOut2, $script:TmpErr2, $script:TmpBat2 -Force -ErrorAction SilentlyContinue
            $progFill2.Width = 712
            $btnRestoreAll.Enabled = $true; $btnRestoreSel.Enabled = $true; $btnBrowse2.Enabled = $true
            $txtOut2.Text = "Restaura$([char]0x00E7)$([char]0x00E3)o finalizada (C$([char]0x00F3)digo: $exitCode).`r`n" + (($out + "`r`n" + $err).Trim())
        }
    })

    # ==========================================================================
    # TROCA DE ABAS E CARREGAMENTO INICIAL DOS DRIVERS
    # ==========================================================================
    $switchTab = {
        param([int]$TabIndex)
        $tabPanel1.Visible = ($TabIndex -eq 1)
        $tabPanel2.Visible = ($TabIndex -eq 2)
        $btnTab1.BackColor = if ($TabIndex -eq 1) { $accent } else { $bgCard }
        $btnTab1.ForeColor = if ($TabIndex -eq 1) { [System.Drawing.Color]::White } else { $fgText }
        $btnTab2.BackColor = if ($TabIndex -eq 2) { $accent } else { $bgCard }
        $btnTab2.ForeColor = if ($TabIndex -eq 2) { [System.Drawing.Color]::White } else { $fgText }
    }

    $btnTab1.Add_Click({ & $switchTab -TabIndex 1 })
    $btnTab2.Add_Click({ & $switchTab -TabIndex 2 })
    & $switchTab -TabIndex 1

    # Carregamento assíncrono dos drivers via Runspace para não travar a janela
    $loadTimer = New-Object System.Windows.Forms.Timer
    $loadTimer.Interval = 200
    $script:BgPS = $null
    $script:BgAsync = $null

    $loadTimer.Add_Tick({
        if ($script:BgAsync -and (-not $script:BgAsync.IsCompleted)) {
            $progFill1.Width = if ($progFill1.Width -lt 660) { $progFill1.Width + 24 } else { 60 }
            return
        }
        if ($script:BgAsync -and $script:BgAsync.IsCompleted) {
            $loadTimer.Stop()
            try {
                $loaded = $script:BgPS.EndInvoke($script:BgAsync)
                $script:AllDrivers1 = @($loaded)
                foreach ($d in $script:AllDrivers1) { $script:CheckedMap1[$d.OriginalPath] = $true }
            } catch {
                $script:AllDrivers1 = @()
            } finally {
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
        $lblLoading1.Visible     = $true
        $progFill1.Width         = 40
        $txtOut1.Text            = "Carregando drivers do sistema... Aguarde..."

        $rs = [runspacefactory]::CreateRunspace()
        $rs.Open()
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        $fnResolve = ${function:Resolve-DriverCategory}.ToString()
        $fnGetDrv  = ${function:Get-ThirdPartyDrivers}.ToString()
        [void]$ps.AddScript("function Resolve-DriverCategory { $fnResolve }`nfunction Get-ThirdPartyDrivers { $fnGetDrv }`nGet-ThirdPartyDrivers")
        $script:BgPS    = $ps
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

    $form.Add_FormClosed({ [System.Environment]::Exit(0) })
    [void]$form.ShowDialog()
}

try {
    Show-DriverBackupGUI
} catch {
    $errMsg = "[ERRO CR$([char]0x00CD)TICO] $($_.Exception.Message)`r`n$($_.ScriptStackTrace)"
    try { $errMsg | Out-File -FilePath "$env:TEMP\driver-backup-error.log" -Encoding UTF8 -Force } catch {}
    Write-Host ""
    Write-Host $errMsg -ForegroundColor Red
    Write-Host "Log de erro salvo em: $env:TEMP\driver-backup-error.log" -ForegroundColor Yellow
    Write-Host ""
    Read-Host "Pressione ENTER para fechar"
}
