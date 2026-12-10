# System Health Monitor (using Windows)

A PowerShell tool that displays real-time Windows system information and resource usage.
<img width="439" height="532" alt="image" src="https://github.com/user-attachments/assets/20495593-407f-4e32-bd2b-7e1fce679595" />


### Features
- CPU and RAM usage
- Disk and page file monitoring
- Battery and Wi-Fi information
- System uptime and health status
- High-memory process detection
- Unresponsive application detection
- Automatic dashboard refresh every 2 seconds

### Technologies
- PowerShell 5.1+
- WMI/CIM
- Windows Performance Counters
- `netsh`

### Run from CMD
```cmd
powershell -ExecutionPolicy Bypass -File "health_monitor.ps1"
```

### Controls
- Press `Q` to exit.

