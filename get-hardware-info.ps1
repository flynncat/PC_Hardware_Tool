# ============================================================
#  PC 硬件配置一键获取工具 v1.0
#  功能: 采集本机所有硬件信息，生成精美 HTML 网页报告
#  用途: DIY 装机参考、硬件盘点
#  生成文件: hardware-report.html
# ============================================================

$ErrorActionPreference = "SilentlyContinue"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$outputFile = Join-Path $scriptDir "hardware-report.html"
$timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

Write-Host "正在采集硬件信息..." -ForegroundColor Cyan

# ==================== 采集函数 ====================

function Get-SystemInfo {
    $cs = Get-CimInstance Win32_ComputerSystem
    $os = Get-CimInstance Win32_OperatingSystem
    return @{
        ComputerName  = $cs.Name
        Manufacturer  = $cs.Manufacturer
        Model         = $cs.Model
        SystemType    = $cs.SystemType
        TotalRAM_GB   = [math]::Round($cs.TotalPhysicalMemory / 1GB, 2)
        OSName        = $os.Caption
        OSVersion     = $os.Version
        OSArch        = $os.OSArchitecture
        InstallDate   = $os.InstallDate
    }
}

function Get-CPUInfo {
    $cpus = Get-CimInstance Win32_Processor
    $results = @()
    foreach ($cpu in $cpus) {
        $results += [PSCustomObject]@{
            Name           = $cpu.Name -replace '\s+', ' '
            Manufacturer   = $cpu.Manufacturer
            MaxClockSpeed  = "$($cpu.MaxClockSpeed) MHz"
            Cores          = $cpu.NumberOfCores
            LogicalProcessors = $cpu.NumberOfLogicalProcessors
            ThreadsPerCore = if ($cpu.NumberOfCores) { [math]::Round($cpu.NumberOfLogicalProcessors / $cpu.NumberOfCores, 0) } else { "N/A" }
            Socket         = $cpu.SocketDesignation
            L2Cache        = if ($cpu.L2CacheSize) { "$([math]::Round($cpu.L2CacheSize / 1KB, 0)) KB" } else { "N/A" }
            L3Cache        = if ($cpu.L3CacheSize) { "$([math]::Round($cpu.L3CacheSize / 1KB, 0)) KB" } else { "N/A" }
            Architecture   = $cpu.Architecture
            Family         = $cpu.Family
            Virtualization = $cpu.VirtualizationFirmwareEnabled
        }
    }
    return $results
}

function Get-MotherboardInfo {
    $board = Get-CimInstance Win32_BaseBoard
    $bios  = Get-CimInstance Win32_BIOS
    return [PSCustomObject]@{
        Manufacturer    = $board.Manufacturer
        Product         = $board.Product
        Version         = $board.Version
        SerialNumber    = $board.SerialNumber
        BIOSVendor      = $bios.Manufacturer
        BIOSVersion     = $bios.SMBIOSBIOSVersion
        BIOSReleaseDate = if ($bios.ReleaseDate) { Get-Date $bios.ReleaseDate -Format "yyyy-MM-dd" } else { "N/A" }
    }
}

function Get-RAMInfo {
    $modules = Get-CimInstance Win32_PhysicalMemory
    $results = @()
    $totalGB = 0
    foreach ($mem in $modules) {
        $capacityGB = [math]::Round($mem.Capacity / 1GB, 0)
        $totalGB += $capacityGB
        # 推断内存类型
        $memType = switch ($mem.SMBIOSMemoryType) {
            20 { "DDR" }
            21 { "DDR2" }
            22 { "DDR2 FB-DIMM" }
            24 { "DDR3" }
            26 { "DDR4" }
            34 { "DDR5" }
            0  { "Unknown" }
            default { "Type $($mem.SMBIOSMemoryType)" }
        }
        $results += [PSCustomObject]@{
            Slot          = $mem.DeviceLocator
            Capacity      = "${capacityGB} GB"
            Speed         = "$($mem.Speed) MHz"
            Type          = $memType
            Manufacturer  = $mem.Manufacturer
            PartNumber    = $mem.PartNumber
            SerialNumber  = $mem.SerialNumber
            FormFactor    = switch ($mem.FormFactor) {
                8  { "DIMM" }
                12 { "SODIMM" }
                default { "Factor $($mem.FormFactor)" }
            }
            DataWidth     = "$($mem.DataWidth) bit"
            ConfiguredClockSpeed = "$($mem.ConfiguredClockSpeed) MHz"
        }
    }
    return @{ Modules = $results; TotalGB = $totalGB }
}

function Get-GPUInfo {
    $gpus = Get-CimInstance Win32_VideoController
    $results = @()
    foreach ($gpu in $gpus) {
        $ramGB = if ($gpu.AdapterRAM) { [math]::Round($gpu.AdapterRAM / 1GB, 2) } else { "N/A" }
        $results += [PSCustomObject]@{
            Name           = $gpu.Name
            DriverVersion  = $gpu.DriverVersion
            DriverDate     = if ($gpu.DriverDate) { Get-Date $gpu.DriverDate -Format "yyyy-MM-dd" } else { "N/A" }
            AdapterRAM     = if ($gpu.AdapterRAM) { "${ramGB} GB" } else { "N/A (可能是集成显卡)" }
            VideoProcessor = $gpu.VideoProcessor
            CurrentResolution = "$($gpu.CurrentHorizontalResolution)x$($gpu.CurrentVerticalResolution)"
            CurrentRefreshRate = "$($gpu.CurrentRefreshRate) Hz"
            MaxRefreshRate = "$($gpu.MaxRefreshRate) Hz"
            VideoModeDescription = $gpu.VideoModeDescription
            AdapterCompatibility = $gpu.AdapterCompatibility
        }
    }
    return $results
}

function Get-DiskInfo {
    $disks = Get-CimInstance Win32_DiskDrive
    $physical = Get-PhysicalDisk -ErrorAction SilentlyContinue
    $results = @()
    foreach ($disk in $disks) {
        $sizeGB = [math]::Round($disk.Size / 1GB, 2)
        # 获取对应物理磁盘的 MediaType
        $mediaType = "N/A"
        $busType = "N/A"
        if ($physical) {
            $matched = $physical | Where-Object { $_.SerialNumber -eq $disk.SerialNumber -and $_.SerialNumber } | Select-Object -First 1
            if (-not $matched) {
                $matched = $physical | Where-Object { $_.DeviceId -eq $disk.Index } | Select-Object -First 1
            }
            if ($matched) {
                $mediaType = $matched.MediaType
                $busType = $matched.BusType
            }
        }
        # 获取分区信息
        $partitions = Get-CimInstance -Query "ASSOCIATORS OF {Win32_DiskDrive.DeviceID='$($disk.DeviceID)'} WHERE AssocClass=Win32_DiskDriveToDiskPartition"
        $driveLetters = @()
        foreach ($part in $partitions) {
            $logicalDisks = Get-CimInstance -Query "ASSOCIATORS OF {Win32_DiskPartition.DeviceID='$($part.DeviceID)'} WHERE AssocClass=Win32_LogicalDiskToPartition"
            foreach ($ld in $logicalDisks) {
                if ($ld.DeviceID) {
                    $freeGB = if ($ld.FreeSpace) { [math]::Round($ld.FreeSpace / 1GB, 1) } else { "N/A" }
                    $sizeDiskGB = if ($ld.Size) { [math]::Round($ld.Size / 1GB, 1) } else { "N/A" }
                    $driveLetters += "$($ld.DeviceID) ($sizeDiskGB GB, 可用: $freeGB GB)"
                }
            }
        }
        $results += [PSCustomObject]@{
            Model        = $disk.Model -replace '\s+', ' '
            SerialNumber = $disk.SerialNumber
            Size         = "$sizeGB GB"
            MediaType    = $mediaType
            BusType      = $busType
            Interface    = $disk.InterfaceType
            Firmware     = $disk.FirmwareRevision
            Partitions   = if ($driveLetters.Count -gt 0) { $driveLetters -join " | " } else { "N/A" }
            SCSIBus      = $disk.SCSIBus
        }
    }
    return $results
}

function Get-NetworkAdapterInfo {
    $adapters = Get-CimInstance Win32_NetworkAdapter | Where-Object { $_.PhysicalAdapter -eq $true -and $_.Name -notmatch "Bluetooth|WAN|Virtual|Hyper-V" }
    $results = @()
    foreach ($adapter in $adapters) {
        # 获取对应的配置信息
        $configs = Get-CimInstance Win32_NetworkAdapterConfiguration | Where-Object { $_.Index -eq $adapter.Index }
        foreach ($cfg in $configs) {
            $mac = if ($cfg.MACAddress) { $cfg.MACAddress } else { "N/A" }
            $results += [PSCustomObject]@{
                Name        = $adapter.Name
                Manufacturer = $adapter.Manufacturer
                MACAddress  = $mac
                AdapterType = $adapter.AdapterType
                Speed       = if ($adapter.Speed -and $adapter.Speed -gt 0) { "$([math]::Round($adapter.Speed / 1e9, 2)) Gbps" } else { "N/A" }
            }
        }
    }
    return $results
}

# ==================== 采集所有数据 ====================

Write-Host "  [1/6] 正在采集系统信息..." -ForegroundColor Yellow
$sysInfo = Get-SystemInfo

Write-Host "  [2/6] 正在采集 CPU 信息..." -ForegroundColor Yellow
$cpuInfo = Get-CPUInfo

Write-Host "  [3/6] 正在采集主板信息..." -ForegroundColor Yellow
$mbInfo  = Get-MotherboardInfo

Write-Host "  [4/6] 正在采集内存信息..." -ForegroundColor Yellow
$ramInfo = Get-RAMInfo

Write-Host "  [5/6] 正在采集显卡信息..." -ForegroundColor Yellow
$gpuInfo = Get-GPUInfo

Write-Host "  [6/6] 正在采集硬盘信息..." -ForegroundColor Yellow
$diskInfo = Get-DiskInfo

Write-Host "  [额外] 正在采集网卡信息..." -ForegroundColor Yellow
$netInfo = Get-NetworkAdapterInfo

Write-Host "正在生成 HTML 报告..." -ForegroundColor Cyan

# ==================== 生成 HTML ====================

# 将对象转为 HTML Table Row 的辅助函数
function ConvertTo-HtmlTable {
    param([array]$Data, [string]$cssClass)
    if (-not $Data -or $Data.Count -eq 0) {
        return '<tr><td colspan="99" style="text-align:center;color:#999;">无数据</td></tr>'
    }
    $rows = ""
    foreach ($item in $Data) {
        $rows += "<tr>"
        $item.PSObject.Properties | ForEach-Object {
            $val = if ($_.Value) { $_.Value.ToString() } else { "N/A" }
            $rows += "<td>$val</td>"
        }
        $rows += "</tr>"
    }
    return $rows
}

function ConvertTo-HtmlTableWithHeader {
    param([array]$Data, [string]$cssClass)
    if (-not $Data -or $Data.Count -eq 0) {
        return '<table class="hw-table"><tr><td colspan="99" style="text-align:center;color:#999;">无数据</td></tr></table>'
    }
    $headers = $Data[0].PSObject.Properties.Name
    $colCount = $headers.Count

    $html = '<div class="table-wrap"><table class="hw-table"><thead><tr>'
    foreach ($h in $headers) {
        $displayName = switch ($h) {
            "MaxClockSpeed" { "最大频率" }
            "LogicalProcessors" { "逻辑处理器" }
            "ThreadsPerCore" { "每核线程数" }
            "L2Cache" { "L2 缓存" }
            "L3Cache" { "L3 缓存" }
            "Architecture" { "架构" }
            "Virtualization" { "虚拟化" }
            "BIOSVendor" { "BIOS 厂商" }
            "BIOSVersion" { "BIOS 版本" }
            "BIOSReleaseDate" { "BIOS 发布日期" }
            "SerialNumber" { "序列号" }
            "PartNumber" { "型号" }
            "FormFactor" { "规格" }
            "DataWidth" { "数据位宽" }
            "ConfiguredClockSpeed" { "配置频率" }
            "SMBIOSMemoryType" { "内存类型" }
            "DriverVersion" { "驱动版本" }
            "DriverDate" { "驱动日期" }
            "AdapterRAM" { "显存" }
            "VideoProcessor" { "图形处理器" }
            "CurrentResolution" { "当前分辨率" }
            "CurrentRefreshRate" { "当前刷新率" }
            "MaxRefreshRate" { "最大刷新率" }
            "VideoModeDescription" { "显示模式" }
            "AdapterCompatibility" { "适配器兼容" }
            "MediaType" { "介质类型" }
            "BusType" { "总线类型" }
            "Interface" { "接口" }
            "Firmware" { "固件版本" }
            "Partitions" { "分区" }
            "SCSIBus" { "SCSI 总线" }
            "MACAddress" { "MAC 地址" }
            "AdapterType" { "适配器类型" }
            "Speed" { "速率" }
            "ComputerName" { "计算机名" }
            "SystemType" { "系统类型" }
            "TotalRAM_GB" { "总内存(GB)" }
            "OSName" { "操作系统" }
            "OSVersion" { "系统版本" }
            "OSArch" { "系统架构" }
            "InstallDate" { "安装日期" }
            "MaxClockSpeed_MHz" { "最大频率" }
            "TotalRAM" { "总内存" }
            default { $h }
        }
        $html += "<th>$displayName</th>"
    }
    $html += "</tr></thead><tbody>"
    foreach ($item in $Data) {
        $html += "<tr>"
        foreach ($prop in $item.PSObject.Properties) {
            $val = if ($null -ne $prop.Value -and $prop.Value.ToString() -ne "") { $prop.Value.ToString() } else { "N/A" }
            $html += "<td>$val</td>"
        }
        $html += "</tr>"
    }
    $html += "</tbody></table></div>"
    return $html
}

# 简单键值对表格
function ConvertTo-KeyValueTable {
    param([hashtable]$Data, [string]$cssClass)
    $html = '<div class="table-wrap"><table class="hw-table kv-table"><tbody>'
    $labels = @{
        "ComputerName"   = "计算机名"
        "Manufacturer"   = "制造商"
        "Model"          = "型号"
        "SystemType"     = "系统类型"
        "TotalRAM_GB"    = "总内存"
        "OSName"         = "操作系统"
        "OSVersion"      = "系统版本"
        "OSArch"         = "系统架构"
        "InstallDate"    = "安装日期"
    }
    foreach ($key in $Data.Keys) {
        $label = if ($labels.ContainsKey($key)) { $labels[$key] } else { $key }
        $val = if ($Data[$key]) { $Data[$key].ToString() } else { "N/A" }
        $html += "<tr><td class='kv-label'>$label</td><td class='kv-value'>$val</td></tr>"
    }
    $html += "</tbody></table></div>"
    return $html
}

function Get-MemorySummaryTable {
    param($ramInfo)
    $html = '<div class="table-wrap"><table class="hw-table kv-table"><tbody>'
    $totalSlots = $ramInfo.Modules.Count
    $totalGB = $ramInfo.TotalGB
    $html += "<tr><td class='kv-label'>插槽使用</td><td class='kv-value'>$totalSlots 条</td></tr>"
    $html += "<tr><td class='kv-label'>总容量</td><td class='kv-value'>$totalGB GB</td></tr>"
    if ($ramInfo.Modules.Count -gt 0) {
        $speeds = $ramInfo.Modules | ForEach-Object { $_.Speed } | Select-Object -Unique
        $types = $ramInfo.Modules | ForEach-Object { $_.Type } | Select-Object -Unique
        $html += "<tr><td class='kv-label'>速度</td><td class='kv-value'>$($speeds -join ', ')</td></tr>"
        $html += "<tr><td class='kv-label'>类型</td><td class='kv-value'>$($types -join ', ')</td></tr>"
        $html += "<tr><td class='kv-label'>通道模式</td><td class='kv-value'>$($totalSlots) 通道</td></tr>"
    }
    $html += "</tbody></table></div>"
    return $html
}

function Get-SummaryCards {
    param($sysInfo, $cpuInfo, $ramInfo, $mbInfo, $gpuInfo, $diskInfo)

    $cards = @()

    # CPU 卡片
    $cpuName = if ($cpuInfo.Count -gt 0) { ($cpuInfo[0].Name -split '@')[0].Trim() } else { "N/A" }
    $cpuCores = if ($cpuInfo.Count -gt 0) { "$($cpuInfo[0].Cores) 核 $($cpuInfo[0].LogicalProcessors) 线程" } else { "N/A" }
    $cpuSpeed = if ($cpuInfo.Count -gt 0) { $cpuInfo[0].MaxClockSpeed } else { "N/A" }
    $cards += @{
        icon = "&#9881;"
        title = "CPU 处理器"
        lines = @($cpuName, $cpuCores, $cpuSpeed)
    }

    # 主板卡片
    $mbTitle = if ($mbInfo.Manufacturer) { $mbInfo.Manufacturer } else { "N/A" }
    $mbProduct = if ($mbInfo.Product) { $mbInfo.Product } else { "N/A" }
    $mbBios = if ($mbInfo.BIOSVersion) { "BIOS: $($mbInfo.BIOSVersion)" } else { "" }
    $cards += @{
        icon = "&#9733;"
        title = "主板"
        lines = @($mbTitle, $mbProduct, $mbBios)
    }

    # 内存卡片
    $ramTitle = "$($ramInfo.TotalGB) GB"
    $ramSlots = "$($ramInfo.Modules.Count) 条已安装"
    $ramType = ""
    if ($ramInfo.Modules.Count -gt 0) {
        $ramType = "$($ramInfo.Modules[0].Type) $($ramInfo.Modules[0].Speed)"
    }
    $cards += @{
        icon = "&#9776;"
        title = "内存"
        lines = @($ramTitle, $ramSlots, $ramType)
    }

    # 显卡卡片
    $gpuFirst = if ($gpuInfo.Count -gt 0) { $gpuInfo[0] } else { $null }
    $gpuName = if ($gpuFirst) { $gpuFirst.Name } else { "N/A" }
    $gpuVRAM = if ($gpuFirst) { $gpuFirst.AdapterRAM } else { "N/A" }
    $cards += @{
        icon = "&#9650;"
        title = "显卡"
        lines = @($gpuName, $gpuVRAM, if ($gpuInfo.Count -gt 1) { "共 $($gpuInfo.Count) 个显卡" } else { "" })
    }

    # 硬盘卡片
    $diskCount = $diskInfo.Count
    $diskTotal = 0
    foreach ($d in $diskInfo) {
        $diskTotal += [double]($d.Size -replace ' GB', '')
    }
    $cards += @{
        icon = "&#9729;"
        title = "存储"
        lines = @("共 $diskCount 块硬盘", "$([math]::Round($diskTotal, 0)) GB 总容量", "")
    }

    # 系统卡片
    $cards += @{
        icon = "&#9000;"
        title = "系统"
        lines = @($sysInfo.OSName, $sysInfo.OSArch, $sysInfo.ComputerName)
    }

    $cardHtml = ""
    foreach ($card in $cards) {
        $cardHtml += @"
<div class="summary-card">
    <div class="card-icon">$($card.icon)</div>
    <div class="card-title">$($card.title)</div>
    $(foreach ($line in $card.lines) { if ($line) { "<div class='card-line'>$line</div>" } })
</div>
"@
    }
    return $cardHtml
}

# ==================== 构建 HTML ====================

$summaryCards = Get-SummaryCards $sysInfo $cpuInfo $ramInfo $mbInfo $gpuInfo $diskInfo
$cpuTable     = ConvertTo-HtmlTableWithHeader $cpuInfo
$mbTable      = ConvertTo-HtmlTableWithHeader @($mbInfo)
$memorySummary = Get-MemorySummaryTable $ramInfo
$memTable     = ConvertTo-HtmlTableWithHeader $ramInfo.Modules
$gpuTable     = ConvertTo-HtmlTableWithHeader $gpuInfo
$diskTable    = ConvertTo-HtmlTableWithHeader $diskInfo
$netTable     = ConvertTo-HtmlTableWithHeader $netInfo
$osTable      = ConvertTo-KeyValueTable $sysInfo

$html = @"
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>PC 硬件配置报告 — $($sysInfo.ComputerName)</title>
<style>
    :root {
        --bg: #f0f2f5;
        --card-bg: #ffffff;
        --primary: #1677ff;
        --text: #1f1f1f;
        --text-secondary: #666;
        --border: #e8e8e8;
        --tag-bg: #e6f4ff;
        --tag-color: #1677ff;
        --success: #52c41a;
        --warning: #faad14;
    }

    * { margin: 0; padding: 0; box-sizing: border-box; }

    body {
        font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC", "Microsoft YaHei", "Helvetica Neue", sans-serif;
        background: var(--bg);
        color: var(--text);
        line-height: 1.6;
        min-height: 100vh;
    }

    /* === Header === */
    .header {
        background: linear-gradient(135deg, #1677ff 0%, #0958d9 100%);
        color: #fff;
        padding: 40px 32px;
        text-align: center;
        position: relative;
        overflow: hidden;
    }
    .header::after {
        content: '';
        position: absolute;
        top: -50%;
        left: -50%;
        width: 200%;
        height: 200%;
        background: radial-gradient(circle at 30% 50%, rgba(255,255,255,0.08) 0%, transparent 60%);
    }
    .header h1 {
        font-size: 28px;
        font-weight: 600;
        position: relative;
        z-index: 1;
    }
    .header .subtitle {
        font-size: 14px;
        opacity: .85;
        margin-top: 8px;
        position: relative;
        z-index: 1;
    }
    .header .pc-name {
        font-size: 16px;
        font-weight: 500;
        opacity: .9;
        margin-top: 4px;
        position: relative;
        z-index: 1;
    }

    /* === Container === */
    .container {
        max-width: 1200px;
        margin: 0 auto;
        padding: 24px 20px 60px;
    }

    /* === Summary Cards === */
    .summary-grid {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(180px, 1fr));
        gap: 16px;
        margin-bottom: 32px;
    }
    .summary-card {
        background: var(--card-bg);
        border-radius: 12px;
        padding: 20px;
        text-align: center;
        box-shadow: 0 1px 4px rgba(0,0,0,0.06);
        transition: transform .2s, box-shadow .2s;
        border: 1px solid var(--border);
    }
    .summary-card:hover {
        transform: translateY(-2px);
        box-shadow: 0 4px 16px rgba(0,0,0,0.1);
    }
    .card-icon {
        font-size: 32px;
        margin-bottom: 8px;
        color: var(--primary);
    }
    .card-title {
        font-size: 13px;
        color: var(--text-secondary);
        font-weight: 500;
        margin-bottom: 8px;
        text-transform: uppercase;
        letter-spacing: 1px;
    }
    .card-line {
        font-size: 13px;
        color: var(--text);
        margin-top: 2px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
    }

    /* === Section === */
    .section {
        background: var(--card-bg);
        border-radius: 12px;
        margin-bottom: 20px;
        box-shadow: 0 1px 4px rgba(0,0,0,0.06);
        border: 1px solid var(--border);
        overflow: hidden;
    }
    .section-header {
        padding: 18px 24px;
        border-bottom: 1px solid var(--border);
        display: flex;
        align-items: center;
        gap: 10px;
    }
    .section-header .section-icon {
        font-size: 20px;
    }
    .section-header h2 {
        font-size: 17px;
        font-weight: 600;
        color: var(--text);
    }
    .section-header .badge {
        background: var(--tag-bg);
        color: var(--tag-color);
        font-size: 12px;
        padding: 2px 10px;
        border-radius: 10px;
        font-weight: 500;
    }
    .section-body {
        padding: 20px 24px;
    }

    /* === Tables === */
    .table-wrap {
        overflow-x: auto;
    }
    .hw-table {
        width: 100%;
        border-collapse: collapse;
        font-size: 13px;
    }
    .hw-table thead th {
        background: #fafafa;
        padding: 10px 14px;
        text-align: left;
        font-weight: 600;
        color: var(--text-secondary);
        border-bottom: 2px solid var(--border);
        white-space: nowrap;
        font-size: 12px;
    }
    .hw-table tbody td {
        padding: 10px 14px;
        border-bottom: 1px solid #f0f0f0;
        vertical-align: top;
        max-width: 350px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
    }
    .hw-table tbody tr:hover {
        background: #fafafa;
    }
    .hw-table tbody tr:last-child td {
        border-bottom: none;
    }

    .kv-table .kv-label {
        font-weight: 600;
        color: var(--text-secondary);
        width: 180px;
        background: #fafafa;
    }
    .kv-table .kv-value {
        color: var(--text);
    }

    /* === Footer === */
    .footer {
        text-align: center;
        padding: 24px;
        color: #999;
        font-size: 12px;
    }

    /* === Print === */
    @media print {
        body { background: #fff; }
        .header { padding: 20px 32px; }
        .summary-card { break-inside: avoid; }
        .section { break-inside: avoid; }
    }

    /* === Responsive === */
    @media (max-width: 768px) {
        .summary-grid {
            grid-template-columns: repeat(2, 1fr);
        }
        .section-body {
            padding: 12px;
        }
        .hw-table thead th,
        .hw-table tbody td {
            padding: 8px 10px;
            font-size: 12px;
        }
    }
</style>
</head>
<body>

<div class="header">
    <h1>&#128187; PC 硬件配置报告</h1>
    <div class="subtitle">采集时间: $timestamp &nbsp;|&nbsp; DIY 装机参考</div>
    <div class="pc-name">$($sysInfo.ComputerName) &mdash; $($sysInfo.OSName)</div>
</div>

<div class="container">

    <!-- ====== Summary Cards ====== -->
    <div class="summary-grid">
        $summaryCards
    </div>

    <!-- ====== System Info ====== -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9000;</span>
            <h2>系统概况</h2>
        </div>
        <div class="section-body">
            $osTable
        </div>
    </div>

    <!-- ====== CPU ====== -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9881;</span>
            <h2>CPU 处理器</h2>
            <span class="badge">$($cpuInfo.Count) 颗</span>
        </div>
        <div class="section-body">
            $cpuTable
        </div>
    </div>

    <!-- ====== Motherboard ====== -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9733;</span>
            <h2>主板</h2>
        </div>
        <div class="section-body">
            $mbTable
        </div>
    </div>

    <!-- ====== RAM ====== -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9776;</span>
            <h2>内存</h2>
            <span class="badge">$($ramInfo.Modules.Count) 条 / $($ramInfo.TotalGB) GB</span>
        </div>
        <div class="section-body">
            <div style="margin-bottom:20px;">
                $memorySummary
            </div>
            $memTable
        </div>
    </div>

    <!-- ====== GPU ====== -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9650;</span>
            <h2>显卡 / GPU</h2>
            <span class="badge">$($gpuInfo.Count) 个</span>
        </div>
        <div class="section-body">
            $gpuTable
        </div>
    </div>

    <!-- ====== Disks ====== -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9729;</span>
            <h2>硬盘 / 存储</h2>
            <span class="badge">$($diskInfo.Count) 块</span>
        </div>
        <div class="section-body">
            $diskTable
        </div>
    </div>

    <!-- ====== Network ====== -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9737;</span>
            <h2>网络适配器</h2>
            <span class="badge">$($netInfo.Count) 个</span>
        </div>
        <div class="section-body">
            $netTable
        </div>
    </div>

</div>

<div class="footer">
    <p>PC Hardware Report &copy; 2026 &mdash; 由 WorkBuddy 生成 &mdash; 仅供 DIY 装机参考</p>
</div>

</body>
</html>
"@

# 写入文件
$html | Out-File -FilePath $outputFile -Encoding UTF8

Write-Host ""
Write-Host "========================================" -ForegroundColor Green
Write-Host "  报告生成完成!" -ForegroundColor Green
Write-Host "  文件位置: $outputFile" -ForegroundColor White
Write-Host "========================================" -ForegroundColor Green
Write-Host ""

# 在浏览器中打开
Start-Process $outputFile
