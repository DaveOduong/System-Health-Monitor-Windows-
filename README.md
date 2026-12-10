# System Health Monitor

A Windows system monitoring tool that displays real-time computer health and performance information in an interactive terminal dashboard.

### Features
- **CPU:** Processor usage.
- **Memory:** RAM and page file usage.
- **Storage:** Disk space and availability.
- **Temperature:** CPU and GPU temperatures where supported.
- **Battery:** Charge level, power status and estimated battery health.
- **Network:** Wi-Fi name, frequency band, signal strength, latency and packet loss.
- **Processes:** Running processes, top CPU and memory consumers, and unresponsive processes.
- **System:** Operating system, uptime and overall health status.

### Technologies
- PowerShell 5.1+ / PowerShell 7+
- Windows Management Instrumentation (WMI/CIM)
- Windows Performance Counters
- Built-in Windows networking utilities

### Requirements
- Windows 10 or Windows 11.
- PowerShell 5.1 or later.
- Internet connection for external network latency testing.

### Running from Command Prompt (CMD)

If the script is saved in your Downloads folder, open CMD and enter:

```cmd
powershell -ExecutionPolicy Bypass -File "%USERPROFILE%\Downloads\health_monitor.ps1"

```
<img width="712" height="437" alt="image" src="https://github.com/user-attachments/assets/7595b321-2b8d-463f-b831-c2c6e1f6a977" />


### Dashboard Controls
- Press **Q** to stop monitoring.
- Dashboard refreshes automatically every 2 seconds.
- No numbered menus or manual refresh required.

### Additional Notes
- Read-only monitoring; does not intentionally modify system settings.
- No automatic report or log files are generated.
- CPU/GPU temperatures and battery health depend on hardware and Windows sensor availability.
- Some hardware information may display as N/A when unsupported.
