Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class DofusMem {
  [DllImport("psapi.dll")] public static extern bool EmptyWorkingSet(IntPtr hProcess);
}
"@

# ---------------- CONFIG ----------------
$script:DofusNames = @('Dofus', 'Dofus Retro', 'DofusRetro')
$script:Navegadores = @('chrome', 'msedge', 'firefox', 'opera', 'brave', 'vivaldi')
$script:AppsFondo = @('Teams', 'ms-teams', 'OneDrive', 'Spotify', 'Skype', 'SkypeApp', 'YourPhone',
    'PhoneExperienceHost', 'Widgets', 'WidgetService', 'Cortana', 'GameBar', 'WhatsApp', 'Telegram')
$script:OtrosLaunchers = @('Steam', 'steamwebhelper', 'EpicGamesLauncher', 'Battle.net', 'GalaxyClient',
    'Origin', 'EADesktop', 'UbisoftConnect', 'upc')
$script:Orig = @{}
$script:ModoActivo = $false
$script:UltimoConteo = 0

# ---------------- FUNCIONES ----------------
function Log($t) {
    $script:txtLog.AppendText("[" + (Get-Date -Format 'HH:mm:ss') + "] $t`r`n")
}

function Get-Dofus {
    @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $script:DofusNames -contains $_.Name } | Sort-Object Id)
}

function Get-Ram {
    $o = Get-CimInstance Win32_OperatingSystem
    [pscustomobject]@{ Total = $o.TotalVisibleMemorySize / 1MB; Libre = $o.FreePhysicalMemory / 1MB }
}

function Cerrar-Lista($nombres) {
    $c = 0
    foreach ($n in $nombres) {
        foreach ($p in @(Get-Process -Name $n -ErrorAction SilentlyContinue)) {
            try { Stop-Process -Id $p.Id -Force -ErrorAction Stop; $c++ } catch {}
        }
    }
    $c
}

function Liberar-RAM {
    $n = 0
    foreach ($p in Get-Process -ErrorAction SilentlyContinue) {
        if ($p.Id -eq $PID -or $script:DofusNames -contains $p.Name) { continue }
        try { if ([DofusMem]::EmptyWorkingSet($p.Handle)) { $n++ } } catch {}
    }
    $n
}

function Aplicar-Dofus([bool]$PermitirCerrar) {
    $slots = [int]$script:num.Value
    $procs = Get-Dofus

    if ($PermitirCerrar -and $procs.Count -gt $slots) {
        $extra = $procs.Count - $slots
        $r = [System.Windows.Forms.MessageBox]::Show(
            "Tienes $($procs.Count) cuentas abiertas y elegiste $slots.`n¿Cerrar las $extra ultimas?",
            'DofusBoost', 'YesNo', 'Question')
        if ($r -eq 'Yes') {
            foreach ($p in $procs | Select-Object -Last $extra) {
                try { $p.CloseMainWindow() | Out-Null; Start-Sleep -Milliseconds 800
                      if (-not $p.HasExited) { $p.Kill() } } catch {}
            }
            Log "Cerradas $extra cuenta(s) extra."
            Start-Sleep -Milliseconds 500
            $procs = Get-Dofus
        }
    }

    $cores = [Environment]::ProcessorCount
    $i = 0
    foreach ($p in $procs) {
        try {
            if (-not $script:Orig.ContainsKey($p.Id)) {
                $script:Orig[$p.Id] = @{ Prio = $p.PriorityClass; Aff = $p.ProcessorAffinity }
            }
            $p.PriorityClass = 'High'
            if ($script:chkNucleos.Checked -and $slots -gt 1 -and $slots -lt $cores) {
                $per = [math]::Floor($cores / $slots)
                if ($per -ge 1) {
                    $slot = $i % $slots
                    $mask = ([int64]1 -shl $per) - 1
                    $mask = $mask -shl ($slot * $per)
                    $p.ProcessorAffinity = [IntPtr]$mask
                }
            }
            $i++
        } catch { Log "No pude ajustar PID $($p.Id): $($_.Exception.Message)" }
    }
    if ($procs.Count -gt 0) { Log "Prioridad ALTA aplicada a $($procs.Count) cuenta(s) de Dofus." }
}

function Activar-Modo {
    $btn.Enabled = $false
    $antes = (Get-Ram).Libre
    Log '--- ACTIVANDO MODO DOFUS ---'

    & powercfg /setactive SCHEME_MIN 2>$null
    Log 'Plan de energia: Alto rendimiento.'

    $kill = @()
    if ($script:chkNav.Checked)   { $kill += $script:Navegadores }
    if ($script:chkFondo.Checked) { $kill += $script:AppsFondo }
    if ($script:chkLaunch.Checked){ $kill += $script:OtrosLaunchers }
    if ($script:chkDiscord.Checked) { $kill += 'Discord' }
    $c = Cerrar-Lista $kill
    Log "Procesos cerrados: $c"

    Start-Sleep -Milliseconds 600
    $t = Liberar-RAM
    Log "RAM recortada en $t procesos."

    Aplicar-Dofus $true

    $script:ModoActivo = $true
    $despues = (Get-Ram).Libre
    $gan = [math]::Round($despues - $antes, 2)
    Log ("RAM libre: {0:N2} GB -> {1:N2} GB (ganancia {2} GB)" -f $antes, $despues, $gan)
    $btn.Text = 'DESACTIVAR (restaurar)'
    $btn.BackColor = [System.Drawing.Color]::FromArgb(180, 60, 60)
    $btn.Enabled = $true
}

function Desactivar-Modo {
    foreach ($id in @($script:Orig.Keys)) {
        $p = Get-Process -Id $id -ErrorAction SilentlyContinue
        if ($p) {
            try { $p.PriorityClass = $script:Orig[$id].Prio; $p.ProcessorAffinity = $script:Orig[$id].Aff } catch {}
        }
    }
    $script:Orig = @{}
    & powercfg /setactive SCHEME_BALANCED 2>$null
    $script:ModoActivo = $false
    Log 'Modo restaurado (plan equilibrado, prioridades originales).'
    $btn.Text = 'ACTIVAR MODO DOFUS'
    $btn.BackColor = [System.Drawing.Color]::FromArgb(40, 160, 90)
}

function Abrir-Launcher {
    $rutas = @(
        "$env:LOCALAPPDATA\Programs\zaap\Ankama Launcher.exe",
        "$env:LOCALAPPDATA\Programs\Ankama Launcher\Ankama Launcher.exe",
        "$env:ProgramFiles\Ankama Launcher\Ankama Launcher.exe"
    )
    $r = $rutas | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($r) { Start-Process $r; Log 'Ankama Launcher abierto.' }
    else { Log 'No encontre el Ankama Launcher. Abrelo manualmente.' }
}

# ---------------- INTERFAZ ----------------
$bg   = [System.Drawing.Color]::FromArgb(24, 26, 32)
$fg   = [System.Drawing.Color]::FromArgb(235, 235, 235)
$acc  = [System.Drawing.Color]::FromArgb(255, 150, 40)

$form = New-Object System.Windows.Forms.Form
$form.Text = 'DofusBoost - Optimizador para Dofus'
$form.Size = New-Object System.Drawing.Size(500, 690)
$form.StartPosition = 'CenterScreen'
$form.BackColor = $bg; $form.ForeColor = $fg
$form.FormBorderStyle = 'FixedSingle'; $form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font('Segoe UI', 10)

function Nuevo-Label($txt, $x, $y, $w, $h, $size, $bold, $color) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $txt; $l.Location = New-Object System.Drawing.Point($x, $y)
    $l.Size = New-Object System.Drawing.Size($w, $h)
    $style = if ($bold) { 'Bold' } else { 'Regular' }
    $l.Font = New-Object System.Drawing.Font('Segoe UI', $size, [System.Drawing.FontStyle]$style)
    $l.ForeColor = $color
    $form.Controls.Add($l); $l
}
function Nuevo-Check($txt, $y, $checked) {
    $c = New-Object System.Windows.Forms.CheckBox
    $c.Text = $txt; $c.Checked = $checked
    $c.Location = New-Object System.Drawing.Point(30, $y)
    $c.Size = New-Object System.Drawing.Size(430, 26)
    $c.ForeColor = $fg
    $form.Controls.Add($c); $c
}

$null = Nuevo-Label 'DOFUS BOOST' 20 12 450 40 22 $true $acc
$null = Nuevo-Label 'Modo juego de alto rendimiento solo para Dofus' 22 52 450 24 10 $false $fg

$script:lblRam    = Nuevo-Label '' 22 90 450 24 10 $true $fg
$script:lblDofus  = Nuevo-Label '' 22 116 450 24 10 $true $fg
$script:lblRec    = Nuevo-Label '' 22 142 450 24 9 $false ([System.Drawing.Color]::Silver)

$null = Nuevo-Label 'Cuentas activas:' 22 182 160 28 11 $true $acc
$script:num = New-Object System.Windows.Forms.NumericUpDown
$script:num.Minimum = 1; $script:num.Maximum = 8; $script:num.Value = 1
$script:num.Location = New-Object System.Drawing.Point(190, 180)
$script:num.Size = New-Object System.Drawing.Size(70, 30)
$script:num.Font = New-Object System.Drawing.Font('Segoe UI', 12, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($script:num)

$script:chkNucleos = Nuevo-Check 'Repartir nucleos del CPU entre las cuentas' 225 $true
$script:chkNav     = Nuevo-Check 'Cerrar navegadores (Chrome, Edge, Firefox...)' 255 $true
$script:chkFondo   = Nuevo-Check 'Cerrar apps de fondo (Teams, OneDrive, Spotify...)' 285 $true
$script:chkLaunch  = Nuevo-Check 'Cerrar otros launchers (Steam, Epic, Battle.net...)' 315 $true
$script:chkDiscord = Nuevo-Check 'Cerrar Discord tambien' 345 $false

$script:btn = New-Object System.Windows.Forms.Button
$btn = $script:btn
$btn.Text = 'ACTIVAR MODO DOFUS'
$btn.Location = New-Object System.Drawing.Point(30, 390)
$btn.Size = New-Object System.Drawing.Size(425, 60)
$btn.Font = New-Object System.Drawing.Font('Segoe UI', 14, [System.Drawing.FontStyle]::Bold)
$btn.FlatStyle = 'Flat'; $btn.FlatAppearance.BorderSize = 0
$btn.BackColor = [System.Drawing.Color]::FromArgb(40, 160, 90); $btn.ForeColor = 'White'
$btn.Add_Click({ if ($script:ModoActivo) { Desactivar-Modo } else { Activar-Modo } })
$form.Controls.Add($btn)

$btnL = New-Object System.Windows.Forms.Button
$btnL.Text = 'Abrir Ankama Launcher'
$btnL.Location = New-Object System.Drawing.Point(30, 460)
$btnL.Size = New-Object System.Drawing.Size(205, 36)
$btnL.FlatStyle = 'Flat'; $btnL.BackColor = [System.Drawing.Color]::FromArgb(50, 54, 66); $btnL.ForeColor = 'White'
$btnL.Add_Click({ Abrir-Launcher })
$form.Controls.Add($btnL)

$btnR = New-Object System.Windows.Forms.Button
$btnR.Text = 'Solo liberar RAM'
$btnR.Location = New-Object System.Drawing.Point(250, 460)
$btnR.Size = New-Object System.Drawing.Size(205, 36)
$btnR.FlatStyle = 'Flat'; $btnR.BackColor = [System.Drawing.Color]::FromArgb(50, 54, 66); $btnR.ForeColor = 'White'
$btnR.Add_Click({ $a = (Get-Ram).Libre; $n = Liberar-RAM; $d = (Get-Ram).Libre
                  Log ("RAM recortada en $n procesos: {0:N2} GB -> {1:N2} GB libres" -f $a, $d) })
$form.Controls.Add($btnR)

$script:txtLog = New-Object System.Windows.Forms.TextBox
$script:txtLog.Multiline = $true; $script:txtLog.ReadOnly = $true; $script:txtLog.ScrollBars = 'Vertical'
$script:txtLog.Location = New-Object System.Drawing.Point(30, 510)
$script:txtLog.Size = New-Object System.Drawing.Size(425, 125)
$script:txtLog.BackColor = [System.Drawing.Color]::FromArgb(14, 15, 19)
$script:txtLog.ForeColor = [System.Drawing.Color]::LightGreen
$script:txtLog.Font = New-Object System.Drawing.Font('Consolas', 9)
$form.Controls.Add($script:txtLog)

# ---------------- MONITOR EN VIVO ----------------
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2500
$timer.Add_Tick({
    $r = Get-Ram
    $usada = $r.Total - $r.Libre
    $script:lblRam.Text = ("RAM: {0:N1} GB usados / {1:N1} GB   (libre {2:N1} GB)" -f $usada, $r.Total, $r.Libre)
    $d = Get-Dofus
    $mb = 0; foreach ($p in $d) { $mb += $p.WorkingSet64 / 1MB }
    $script:lblDofus.Text = ("Dofus abiertos: {0}   |   RAM de Dofus: {1:N0} MB" -f $d.Count, $mb)
    $por = if ($d.Count -gt 0) { ($mb / 1024) / $d.Count } else { 1.3 }
    if ($por -lt 0.5) { $por = 0.5 }
    $mas = [math]::Max(0, [math]::Floor(($r.Libre - 1) / $por))
    $script:lblRec.Text = ("Con la RAM libre caben unas {0} cuenta(s) mas (~{1:N1} GB c/u)" -f $mas, $por)
    if ($script:ModoActivo -and $d.Count -ne $script:UltimoConteo) {
        Aplicar-Dofus $false
        if ($d.Count -gt [int]$script:num.Value) { Log "Aviso: tienes mas cuentas ($($d.Count)) de las elegidas." }
    }
    $script:UltimoConteo = $d.Count
})
$timer.Start()
$form.Add_Shown({ $timer.Interval = 2500; Log 'Listo. Elige cuantas cuentas y pulsa ACTIVAR.' })
$form.Add_FormClosing({ if ($script:ModoActivo) { Desactivar-Modo } })

[void]$form.ShowDialog()
