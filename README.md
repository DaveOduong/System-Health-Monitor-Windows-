# System Health Monitor

A cross-platform system monitoring tool that checks computer performance, identifies potential problems, and displays results directly in the terminal through an interactive dashboard.

### Features
- Monitors CPU, RAM, swap/page file, disk and temperature.
- Checks network connectivity and DNS.
- Displays running processes and resource usage.
- Detects abnormal processes and excessive resource consumption.
- Checks device drivers, system errors and failed services.
- Identifies system health as **HEALTHY**, **WARNING** or **CRITICAL**.
- Supports one-time checks and automatic live monitoring.
- Allows customizable warning and critical thresholds.

### Technologies
- **Linux:** Bash 4.0+
- **Windows:** PowerShell 5.1+ / PowerShell 7+
- Uses built-in operating system utilities and management interfaces.

### Files
- `health_monitor.sh` – Linux implementation.
- `health_monitor.ps1` – Windows implementation.
- `thresholds.conf` – Optional configuration file for custom monitoring thresholds.

### Running

**Linux**
```bash
chmod +x health_monitor.sh
./health_monitor.sh
```

**Windows**
```powershell
.\health_monitor.ps1
```

Both versions provide an interactive menu for one-time checks and live monitoring.

### Safety
Read-only monitoring. Does not modify system settings or automatically generate reports or log files. Some checks may be unavailable depending on system permissions or hardware support.
