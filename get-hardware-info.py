#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
PC 硬件配置一键获取工具 v1.0
使用 Python + WMI 采集所有硬件信息，生成精美 HTML 网页报告
"""

import subprocess
import json
import re
import os
import sys
from datetime import datetime

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
OUTPUT_FILE = os.path.join(SCRIPT_DIR, "hardware-report.html")

def run_ps(command):
    """Run PowerShell command and return stdout."""
    try:
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", command],
            capture_output=True, text=True, timeout=30, encoding="utf-8", errors="replace"
        )
        return result.stdout.strip()
    except Exception as e:
        print(f"  [WARN] PS command failed: {e}")
        return ""

def run_ps_json(command):
    """Run PowerShell command and parse JSON output."""
    output = run_ps(command)
    if not output:
        return None
    try:
        return json.loads(output)
    except json.JSONDecodeError:
        # Retry with error handling
        full_cmd = f"try {{ {command} }} catch {{ Write-Output '[]' }}"
        output = run_ps(full_cmd)
        try:
            return json.loads(output)
        except:
            return None

def get_system_info():
    print("  [1/7] 采集系统信息...")
    data = run_ps_json("""
        $cs = Get-CimInstance Win32_ComputerSystem | Select-Object Name, Manufacturer, Model, SystemType, TotalPhysicalMemory;
        $os = Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, OSArchitecture, InstallDate;
        @{
            ComputerName = $cs.Name;
            Manufacturer = $cs.Manufacturer;
            Model = $cs.Model;
            SystemType = $cs.SystemType;
            TotalRAM_GB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 2);
            OSName = $os.Caption;
            OSVersion = $os.Version;
            OSArch = $os.OSArchitecture;
            InstallDate = if ($os.InstallDate) { Get-Date $os.InstallDate -Format 'yyyy-MM-dd' } else { 'N/A' }
        } | ConvertTo-Json
    """)
    return data or {}

def get_cpu_info():
    print("  [2/7] 采集 CPU 信息...")
    data = run_ps_json("""
        Get-CimInstance Win32_Processor | ForEach-Object {
            [PSCustomObject]@{
                Name = ($_.Name -replace '\\s+', ' ').Trim();
                Manufacturer = $_.Manufacturer;
                MaxClockSpeed = if ($_.MaxClockSpeed) { "$($_.MaxClockSpeed) MHz" } else { 'N/A' };
                Cores = $_.NumberOfCores;
                LogicalProcessors = $_.NumberOfLogicalProcessors;
                Socket = $_.SocketDesignation;
                L2Cache = if ($_.L2CacheSize) { "$([math]::Round($_.L2CacheSize / 1KB, 0)) KB" } else { 'N/A' };
                L3Cache = if ($_.L3CacheSize) { "$([math]::Round($_.L3CacheSize / 1KB, 0)) KB" } else { 'N/A' };
                Virtualization = if ($_.VirtualizationFirmwareEnabled) { 'Yes' } else { 'No' }
            }
        } | ConvertTo-Json
    """)
    return data if isinstance(data, list) else ([data] if data else [])

def get_motherboard_info():
    print("  [3/7] 采集主板信息...")
    data = run_ps_json("""
        $board = Get-CimInstance Win32_BaseBoard | Select-Object Manufacturer, Product, Version, SerialNumber;
        $bios = Get-CimInstance Win32_BIOS | Select-Object Manufacturer, SMBIOSBIOSVersion, ReleaseDate;
        [PSCustomObject]@{
            Manufacturer = $board.Manufacturer;
            Product = $board.Product;
            Version = $board.Version;
            SerialNumber = $board.SerialNumber;
            BIOSVendor = $bios.Manufacturer;
            BIOSVersion = $bios.SMBIOSBIOSVersion;
            BIOSReleaseDate = if ($bios.ReleaseDate) { Get-Date $bios.ReleaseDate -Format 'yyyy-MM-dd' } else { 'N/A' }
        } | ConvertTo-Json
    """)
    return data or {}

def get_ram_info():
    print("  [4/7] 采集内存信息...")
    data = run_ps_json("""
        Get-CimInstance Win32_PhysicalMemory | ForEach-Object {
            $memType = switch ($_.SMBIOSMemoryType) {
                20 { 'DDR' }
                21 { 'DDR2' }
                22 { 'DDR2 FB-DIMM' }
                24 { 'DDR3' }
                26 { 'DDR4' }
                34 { 'DDR5' }
                default { "Type $($_.SMBIOSMemoryType)" }
            };
            $formFactor = switch ($_.FormFactor) {
                8  { 'DIMM' }
                12 { 'SODIMM' }
                default { "Factor $($_.FormFactor)" }
            };
            [PSCustomObject]@{
                Slot = $_.DeviceLocator;
                Capacity = "$([math]::Round($_.Capacity / 1GB, 0)) GB";
                Speed = if ($_.Speed) { "$($_.Speed) MHz" } else { 'N/A' };
                Type = $memType;
                Manufacturer = $_.Manufacturer;
                PartNumber = $_.PartNumber;
                SerialNumber = $_.SerialNumber;
                FormFactor = $formFactor;
                DataWidth = if ($_.DataWidth) { "$($_.DataWidth) bit" } else { 'N/A' };
                ConfiguredSpeed = if ($_.ConfiguredClockSpeed) { "$($_.ConfiguredClockSpeed) MHz" } else { 'N/A' }
            }
        } | ConvertTo-Json
    """)
    modules = data if isinstance(data, list) else ([data] if data else [])
    total_gb = 0
    for m in modules:
        cap = m.get("Capacity", "0 GB")
        try:
            total_gb += float(cap.replace(" GB", ""))
        except:
            pass
    return {"Modules": modules, "TotalGB": int(total_gb)}

def get_gpu_info():
    print("  [5/7] 采集显卡信息...")
    data = run_ps_json("""
        Get-CimInstance Win32_VideoController | ForEach-Object {
            $ram = if ($_.AdapterRAM) { "$([math]::Round($_.AdapterRAM / 1GB, 2)) GB" } else { 'N/A (可能是集成显卡)' };
            [PSCustomObject]@{
                Name = $_.Name;
                DriverVersion = $_.DriverVersion;
                DriverDate = if ($_.DriverDate) { Get-Date $_.DriverDate -Format 'yyyy-MM-dd' } else { 'N/A' };
                AdapterRAM = $ram;
                VideoProcessor = $_.VideoProcessor;
                CurrentResolution = if ($_.CurrentHorizontalResolution) { "$($_.CurrentHorizontalResolution)×$($_.CurrentVerticalResolution)" } else { 'N/A' };
                CurrentRefreshRate = if ($_.CurrentRefreshRate) { "$($_.CurrentRefreshRate) Hz" } else { 'N/A' };
                AdapterCompatibility = $_.AdapterCompatibility
            }
        } | ConvertTo-Json
    """)
    return data if isinstance(data, list) else ([data] if data else [])

def get_disk_info():
    print("  [6/7] 采集硬盘信息...")
    # First get physical disks
    physical = run_ps_json("""
        Get-PhysicalDisk -ErrorAction SilentlyContinue | ForEach-Object {
            [PSCustomObject]@{
                DeviceId = $_.DeviceId;
                SerialNumber = $_.SerialNumber;
                MediaType = $_.MediaType;
                BusType = $_.BusType
            }
        } | ConvertTo-Json
    """)
    if physical is None:
        physical = []
    elif not isinstance(physical, list):
        physical = [physical]

    # Get disk drives with partitions
    disk_data = run_ps_json("""
        Get-CimInstance Win32_DiskDrive | ForEach-Object {
            $disk = $_;
            $partitions = Get-CimInstance -Query "ASSOCIATORS OF {Win32_DiskDrive.DeviceID='$($disk.DeviceID)'} WHERE AssocClass=Win32_DiskDriveToDiskPartition";
            $driveList = @();
            foreach ($part in $partitions) {
                $logical = Get-CimInstance -Query "ASSOCIATORS OF {Win32_DiskPartition.DeviceID='$($part.DeviceID)'} WHERE AssocClass=Win32_LogicalDiskToPartition";
                foreach ($ld in $logical) {
                    if ($ld.DeviceID) {
                        $free = if ($ld.FreeSpace) { [math]::Round($ld.FreeSpace / 1GB, 1) } else { 0 };
                        $size = if ($ld.Size) { [math]::Round($ld.Size / 1GB, 1) } else { 0 };
                        $driveList += "$($ld.DeviceID) (${size}GB, 可用${free}GB)"
                    }
                }
            }
            [PSCustomObject]@{
                Model = ($disk.Model -replace '\\s+', ' ').Trim();
                SerialNumber = $disk.SerialNumber;
                Size = "$([math]::Round($disk.Size / 1GB, 2)) GB";
                Interface = $disk.InterfaceType;
                Firmware = $disk.FirmwareRevision;
                Partitions = if ($driveList.Count -gt 0) { [string]::Join(' | ', $driveList) } else { 'N/A' };
                Index = $disk.Index
            }
        } | ConvertTo-Json
    """)
    if disk_data is None:
        disk_data = []
    elif not isinstance(disk_data, list):
        disk_data = [disk_data]

    # Merge physical disk info
    for d in disk_data:
        d["MediaType"] = "N/A"
        d["BusType"] = "N/A"
        serial = d.get("SerialNumber", "")
        idx = d.get("Index", -1)
        for p in physical:
            pd_serial = p.get("SerialNumber", "")
            pd_idx = p.get("DeviceId", -1)
            if serial and pd_serial and serial == pd_serial:
                d["MediaType"] = p.get("MediaType", "N/A")
                d["BusType"] = p.get("BusType", "N/A")
                break
            if idx == pd_idx:
                d["MediaType"] = p.get("MediaType", "N/A")
                d["BusType"] = p.get("BusType", "N/A")
                break
    return disk_data

def get_network_info():
    print("  [7/7] 采集网卡信息...")
    data = run_ps_json("""
        Get-CimInstance Win32_NetworkAdapter | Where-Object { $_.PhysicalAdapter -eq $true -and $_.Name -notmatch 'Bluetooth|WAN|Virtual|Hyper-V|TAP|VPN|ZeroTier|Tailscale' } | ForEach-Object {
            $adapter = $_;
            $cfg = Get-CimInstance Win32_NetworkAdapterConfiguration | Where-Object { $_.Index -eq $adapter.Index } | Select-Object -First 1;
            $speed = if ($adapter.Speed -and $adapter.Speed -gt 0) { "$([math]::Round($adapter.Speed / 1e9, 2)) Gbps" } else { 'N/A' };
            [PSCustomObject]@{
                Name = $adapter.Name;
                Manufacturer = $adapter.Manufacturer;
                MACAddress = if ($cfg.MACAddress) { $cfg.MACAddress } else { 'N/A' };
                AdapterType = $adapter.AdapterType;
                Speed = $speed
            }
        } | ConvertTo-Json
    """)
    return data if isinstance(data, list) else ([data] if data else [])

# ==================== HTML 翻译映射 ====================

HEADER_MAP = {
    "Name": "CPU 名称", "Manufacturer": "制造商", "MaxClockSpeed": "最大频率",
    "Cores": "核心数", "LogicalProcessors": "逻辑处理器", "Socket": "插槽",
    "L2Cache": "L2 缓存", "L3Cache": "L3 缓存", "Virtualization": "虚拟化",
    "Product": "型号", "Version": "版本", "SerialNumber": "序列号",
    "BIOSVendor": "BIOS 厂商", "BIOSVersion": "BIOS 版本", "BIOSReleaseDate": "BIOS 发布日期",
    "Slot": "插槽", "Capacity": "容量", "Speed": "频率", "Type": "类型",
    "PartNumber": "型号", "FormFactor": "规格", "DataWidth": "数据位宽",
    "ConfiguredSpeed": "配置频率",
    "DriverVersion": "驱动版本", "DriverDate": "驱动日期", "AdapterRAM": "显存",
    "VideoProcessor": "图形处理器", "CurrentResolution": "当前分辨率",
    "CurrentRefreshRate": "当前刷新率", "AdapterCompatibility": "适配器",
    "Model": "型号", "Size": "容量", "MediaType": "介质类型", "BusType": "总线类型",
    "Interface": "接口", "Firmware": "固件", "Partitions": "分区",
    "MACAddress": "MAC 地址", "AdapterType": "适配器类型",
}

def translate_header(h):
    return HEADER_MAP.get(h, h)

def dict_to_table_rows(data_list):
    if not data_list:
        return '<tr><td colspan="99" style="text-align:center;color:#999;">无数据</td></tr>'
    rows = ""
    for item in data_list:
        rows += "<tr>"
        for v in item.values():
            val = str(v) if v else "N/A"
            rows += f"<td>{val}</td>"
        rows += "</tr>"
    return rows

def dict_to_table(data_list):
    if not data_list:
        return '<div class="table-wrap"><table class="hw-table"><tr><td colspan="99" style="text-align:center;color:#999;padding:20px;">无数据</td></tr></table></div>'
    headers = list(data_list[0].keys())
    thead = "<tr>" + "".join(f"<th>{translate_header(h)}</th>" for h in headers) + "</tr>"
    tbody = dict_to_table_rows(data_list)
    return f'<div class="table-wrap"><table class="hw-table"><thead>{thead}</thead><tbody>{tbody}</tbody></table></div>'

def kv_table(data_dict, label_map=None):
    if label_map is None:
        label_map = {
            "ComputerName": "计算机名", "Manufacturer": "制造商", "Model": "型号",
            "SystemType": "系统类型", "TotalRAM_GB": "总内存",
            "OSName": "操作系统", "OSVersion": "系统版本", "OSArch": "系统架构",
            "InstallDate": "安装日期",
        }
    rows = ""
    for k, v in data_dict.items():
        label = label_map.get(k, k)
        val = str(v) if v else "N/A"
        rows += f'<tr><td class="kv-label">{label}</td><td class="kv-value">{val}</td></tr>'
    return f'<div class="table-wrap"><table class="hw-table kv-table"><tbody>{rows}</tbody></table></div>'

def gen_summary_cards(sys_info, cpu_list, ram_info, mb_info, gpu_list, disk_list):
    cards = []

    # CPU
    if cpu_list:
        cpu = cpu_list[0]
        name = cpu.get("Name", "N/A")
        name = name.split("@")[0].strip()
        cards.append({
            "icon": "&#9881;", "title": "CPU 处理器",
            "lines": [name,
                      f'{cpu.get("Cores","?")} 核 {cpu.get("LogicalProcessors","?")} 线程',
                      cpu.get("MaxClockSpeed", "N/A")]
        })
    else:
        cards.append({"icon": "&#9881;", "title": "CPU 处理器", "lines": ["N/A", "", ""]})

    # 主板
    cards.append({
        "icon": "&#9733;", "title": "主板",
        "lines": [mb_info.get("Manufacturer", "N/A"),
                  mb_info.get("Product", "N/A"),
                  f'BIOS: {mb_info.get("BIOSVersion", "N/A")}']
    })

    # 内存
    total_gb = ram_info.get("TotalGB", 0)
    modules = ram_info.get("Modules", [])
    ram_type_speed = ""
    if modules:
        m = modules[0]
        ram_type_speed = f'{m.get("Type","")} {m.get("Speed","")}'
    cards.append({
        "icon": "&#9776;", "title": "内存",
        "lines": [f"{total_gb} GB",
                  f"{len(modules)} 条已安装",
                  ram_type_speed]
    })

    # 显卡
    if gpu_list:
        gpu = gpu_list[0]
        cards.append({
            "icon": "&#9650;", "title": "显卡",
            "lines": [gpu.get("Name", "N/A"),
                      gpu.get("AdapterRAM", "N/A"),
                      f"共 {len(gpu_list)} 个显卡" if len(gpu_list) > 1 else ""]
        })
    else:
        cards.append({"icon": "&#9650;", "title": "显卡", "lines": ["N/A", "", ""]})

    # 存储
    disk_count = len(disk_list)
    disk_total = 0
    for d in disk_list:
        sz = d.get("Size", "0 GB")
        try:
            disk_total += float(sz.replace(" GB", ""))
        except:
            pass
    cards.append({
        "icon": "&#9729;", "title": "存储",
        "lines": [f"共 {disk_count} 块硬盘",
                  f"{disk_total:.0f} GB 总容量", ""]
    })

    # 系统
    cards.append({
        "icon": "&#9000;", "title": "系统",
        "lines": [sys_info.get("OSName", "N/A"),
                  sys_info.get("OSArch", "N/A"),
                  sys_info.get("ComputerName", "N/A")]
    })

    html = ""
    for c in cards:
        lines_html = "".join(f'<div class="card-line">{l}</div>' for l in c["lines"] if l)
        html += f"""
<div class="summary-card">
    <div class="card-icon">{c['icon']}</div>
    <div class="card-title">{c['title']}</div>
    {lines_html}
</div>"""
    return html


# ==================== 主流程 ====================

def main():
    print("=" * 60)
    print("  PC 硬件配置一键获取工具 v1.0")
    print("=" * 60)
    print()

    timestamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")

    sys_info = get_system_info()
    cpu_list = get_cpu_info()
    mb_info = get_motherboard_info()
    ram_info = get_ram_info()
    gpu_list = get_gpu_info()
    disk_list = get_disk_info()
    net_list = get_network_info()

    # Init empty defaults for dict types
    if not isinstance(mb_info, dict):
        mb_info = {}

    print()
    print("  生成 HTML 报告...")

    summary_cards = gen_summary_cards(sys_info, cpu_list, ram_info, mb_info, gpu_list, disk_list)
    os_table = kv_table(sys_info)
    cpu_table = dict_to_table(cpu_list)
    mb_table = dict_to_table([mb_info] if mb_info else [])
    mem_summary = kv_table({
        "插槽使用": f'{len(ram_info.get("Modules", []))} 条',
        "总容量": f'{ram_info.get("TotalGB", 0)} GB',
    }, label_map={"插槽使用": "插槽使用", "总容量": "总容量"})
    mem_table = dict_to_table(ram_info.get("Modules", []))
    gpu_table = dict_to_table(gpu_list)
    disk_table = dict_to_table(disk_list)
    net_table = dict_to_table(net_list)

    html = f"""<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>PC 硬件配置报告 — {sys_info.get('ComputerName', 'Unknown')}</title>
<style>
    :root {{
        --bg: #f0f2f5;
        --card-bg: #ffffff;
        --primary: #1677ff;
        --text: #1f1f1f;
        --text-secondary: #666;
        --border: #e8e8e8;
        --tag-bg: #e6f4ff;
        --tag-color: #1677ff;
    }}

    * {{ margin: 0; padding: 0; box-sizing: border-box; }}

    body {{
        font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC", "Microsoft YaHei", "Helvetica Neue", sans-serif;
        background: var(--bg);
        color: var(--text);
        line-height: 1.6;
        min-height: 100vh;
    }}

    .header {{
        background: linear-gradient(135deg, #1677ff 0%, #0958d9 100%);
        color: #fff;
        padding: 40px 32px;
        text-align: center;
        position: relative;
        overflow: hidden;
    }}
    .header::after {{
        content: '';
        position: absolute;
        top: -50%; left: -50%;
        width: 200%; height: 200%;
        background: radial-gradient(circle at 30% 50%, rgba(255,255,255,0.08) 0%, transparent 60%);
    }}
    .header h1 {{
        font-size: 28px; font-weight: 600;
        position: relative; z-index: 1;
    }}
    .header .subtitle {{
        font-size: 14px; opacity: .85; margin-top: 8px;
        position: relative; z-index: 1;
    }}
    .header .pc-name {{
        font-size: 16px; font-weight: 500; opacity: .9; margin-top: 4px;
        position: relative; z-index: 1;
    }}

    .container {{
        max-width: 1200px;
        margin: 0 auto;
        padding: 24px 20px 60px;
    }}

    .summary-grid {{
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(180px, 1fr));
        gap: 16px;
        margin-bottom: 32px;
    }}
    .summary-card {{
        background: var(--card-bg);
        border-radius: 12px;
        padding: 20px;
        text-align: center;
        box-shadow: 0 1px 4px rgba(0,0,0,0.06);
        transition: transform .2s, box-shadow .2s;
        border: 1px solid var(--border);
    }}
    .summary-card:hover {{
        transform: translateY(-2px);
        box-shadow: 0 4px 16px rgba(0,0,0,0.1);
    }}
    .card-icon {{ font-size: 32px; margin-bottom: 8px; color: var(--primary); }}
    .card-title {{
        font-size: 13px; color: var(--text-secondary); font-weight: 500;
        margin-bottom: 8px; text-transform: uppercase; letter-spacing: 1px;
    }}
    .card-line {{
        font-size: 13px; color: var(--text); margin-top: 2px;
        overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
    }}

    .section {{
        background: var(--card-bg);
        border-radius: 12px;
        margin-bottom: 20px;
        box-shadow: 0 1px 4px rgba(0,0,0,0.06);
        border: 1px solid var(--border);
        overflow: hidden;
    }}
    .section-header {{
        padding: 18px 24px;
        border-bottom: 1px solid var(--border);
        display: flex; align-items: center; gap: 10px;
    }}
    .section-header .section-icon {{ font-size: 20px; }}
    .section-header h2 {{ font-size: 17px; font-weight: 600; }}
    .section-header .badge {{
        background: var(--tag-bg); color: var(--tag-color);
        font-size: 12px; padding: 2px 10px; border-radius: 10px;
    }}
    .section-body {{ padding: 20px 24px; }}

    .table-wrap {{ overflow-x: auto; }}
    .hw-table {{
        width: 100%; border-collapse: collapse; font-size: 13px;
    }}
    .hw-table thead th {{
        background: #fafafa; padding: 10px 14px; text-align: left;
        font-weight: 600; color: var(--text-secondary);
        border-bottom: 2px solid var(--border); white-space: nowrap; font-size: 12px;
    }}
    .hw-table tbody td {{
        padding: 10px 14px; border-bottom: 1px solid #f0f0f0;
        vertical-align: top; max-width: 350px;
        overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
    }}
    .hw-table tbody tr:hover {{ background: #fafafa; }}
    .hw-table tbody tr:last-child td {{ border-bottom: none; }}

    .kv-table .kv-label {{
        font-weight: 600; color: var(--text-secondary);
        width: 180px; background: #fafafa;
    }}
    .kv-table .kv-value {{ color: var(--text); }}

    .footer {{
        text-align: center; padding: 24px;
        color: #999; font-size: 12px;
    }}

    @media print {{
        body {{ background: #fff; }}
        .section {{ break-inside: avoid; }}
    }}
    @media (max-width: 768px) {{
        .summary-grid {{ grid-template-columns: repeat(2, 1fr); }}
        .section-body {{ padding: 12px; }}
        .hw-table thead th, .hw-table tbody td {{ padding: 8px 10px; font-size: 12px; }}
    }}
</style>
</head>
<body>

<div class="header">
    <h1>&#128187; PC 硬件配置报告</h1>
    <div class="subtitle">采集时间: {timestamp} &nbsp;|&nbsp; DIY 装机参考</div>
    <div class="pc-name">{sys_info.get('ComputerName', 'N/A')} &mdash; {sys_info.get('OSName', 'N/A')}</div>
</div>

<div class="container">

    {summary_cards}

    <!-- System -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9000;</span>
            <h2>系统概况</h2>
        </div>
        <div class="section-body">{os_table}</div>
    </div>

    <!-- CPU -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9881;</span>
            <h2>CPU 处理器</h2>
            <span class="badge">{len(cpu_list)} 颗</span>
        </div>
        <div class="section-body">{cpu_table}</div>
    </div>

    <!-- Motherboard -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9733;</span>
            <h2>主板</h2>
        </div>
        <div class="section-body">{mb_table}</div>
    </div>

    <!-- RAM -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9776;</span>
            <h2>内存</h2>
            <span class="badge">{len(ram_info.get('Modules', []))} 条 / {ram_info.get('TotalGB', 0)} GB</span>
        </div>
        <div class="section-body">
            <div style="margin-bottom:20px;">{mem_summary}</div>
            {mem_table}
        </div>
    </div>

    <!-- GPU -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9650;</span>
            <h2>显卡 / GPU</h2>
            <span class="badge">{len(gpu_list)} 个</span>
        </div>
        <div class="section-body">{gpu_table}</div>
    </div>

    <!-- Disks -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9729;</span>
            <h2>硬盘 / 存储</h2>
            <span class="badge">{len(disk_list)} 块</span>
        </div>
        <div class="section-body">{disk_table}</div>
    </div>

    <!-- Network -->
    <div class="section">
        <div class="section-header">
            <span class="section-icon">&#9737;</span>
            <h2>网络适配器</h2>
            <span class="badge">{len(net_list)} 个</span>
        </div>
        <div class="section-body">{net_table}</div>
    </div>

</div>

<div class="footer">
    <p>PC Hardware Report &copy; 2026 &mdash; 由 WorkBuddy 生成 &mdash; 仅供 DIY 装机参考</p>
</div>

</body>
</html>"""

    with open(OUTPUT_FILE, "w", encoding="utf-8") as f:
        f.write(html)

    print()
    print("=" * 60)
    print("  报告生成完成!")
    print(f"  文件位置: {OUTPUT_FILE}")
    print("=" * 60)
    print()

    # Open in browser
    os.startfile(OUTPUT_FILE)


if __name__ == "__main__":
    main()
