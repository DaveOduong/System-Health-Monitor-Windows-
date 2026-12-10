# SYSTEM HEALTH MONITOR
## Cross-Platform Project Requirements

**Project Type:** System Administration and Monitoring  
**Supported Platforms:** Linux and Windows  
**Languages:** Bash 4.0+ and PowerShell 5.1+  
**Difficulty:** Beginner to Intermediate  
**Estimated Development Time:** 16–24 hours

---

## 1. Project Overview

Develop a cross-platform System Health Monitor that monitors and evaluates the overall condition of Linux and Windows computers.

The application collects system information, monitors resource usage, identifies abnormal processes, checks network connectivity, detects hardware and driver problems, and monitors system services.

It compares collected information against configurable thresholds and generates an overall system health status:

- HEALTHY
- WARNING
- CRITICAL

Every monitoring session generates a timestamped report saved to a log file.

The application will use Bash for Linux and PowerShell for Windows while maintaining consistent reporting and monitoring functionality.

## 2. Project Objectives

- Monitor system resource utilization.
- Identify performance problems.
- Display hardware and operating system information.
- Detect abnormal processes and failed services.
- Monitor network connectivity and DNS.
- Identify driver and hardware problems.
- Monitor battery and temperature where supported.
- Generate system health reports.
- Maintain historical monitoring records.
- Support Linux and Windows environments.

## 3. System Architecture

The application will use separate platform-specific scripts.

### Linux
- Language: Bash.
- Main script: `health_monitor.sh`.
- Uses native Linux commands and system files.

### Windows
- Language: PowerShell.
- Main script: `health_monitor.ps1`.
- Uses Windows system commands and CIM/WMI information.

### Shared functionality

Both implementations must:
- Use the same resource thresholds.
- Follow the same health evaluation rules.
- Generate reports using the same format.
- Maintain separate platform log files.
- Provide equivalent monitoring features where supported.

## 4. Functional Requirements

### A. System Information

| ID | Requirement |
|---|---|
| FR01 | Display computer hostname. |
| FR02 | Display current date and time. |
| FR03 | Display operating system name and version. |
| FR04 | Display processor model and number of CPU cores. |
| FR05 | Display total installed RAM. |
| FR06 | Display system uptime. |
| FR07 | Display system architecture. |

### B. Resource Monitoring

| ID | Requirement |
|---|---|
| FR08 | Display CPU usage percentage. |
| FR09 | Display CPU load where supported. |
| FR10 | Display total, used and available RAM. |
| FR11 | Display RAM usage percentage. |
| FR12 | Display swap or virtual memory usage. |
| FR13 | Display disk capacity, used and available space. |
| FR14 | Display disk usage percentage. |
| FR15 | Display inode usage on Linux and equivalent filesystem information on Windows where available. |
| FR16 | Monitor all mounted or available filesystems. |
| FR17 | Display CPU temperature where supported. |

### C. Process Monitoring

| ID | Requirement |
|---|---|
| FR18 | Display the five processes using the most RAM. |
| FR19 | Display the five processes using the most CPU. |
| FR20 | Display process names, PIDs and resource usage. |
| FR21 | Detect abnormal or unresponsive processes where identifiable. |
| FR22 | Identify processes consuming excessive CPU. |
| FR23 | Identify processes consuming excessive memory. |
| FR24 | Detect unusually high process counts. |
| FR25 | Identify processes repeatedly appearing among the top CPU users. |

### D. Network Monitoring

| ID | Requirement |
|---|---|
| FR26 | Check internet connectivity. |
| FR27 | Check DNS resolution. |
| FR28 | Display ONLINE or OFFLINE status. |
| FR29 | Display network interface information. |
| FR30 | Detect connectivity failures within a defined timeout. |

### E. Hardware and Driver Monitoring

| ID | Requirement |
|---|---|
| FR31 | Display available hardware devices. |
| FR32 | Identify active hardware drivers. |
| FR33 | Detect devices with missing or problematic drivers where identifiable. |
| FR34 | Identify recent kernel or system hardware errors where accessible. |
| FR35 | Display CPU temperature where supported. |
| FR36 | Display battery percentage on laptops. |
| FR37 | Display battery charging status. |

### F. Service Monitoring

| ID | Requirement |
|---|---|
| FR38 | Identify failed or stopped system services. |
| FR39 | Display service names and statuses. |
| FR40 | Display the number of problematic services. |

### G. Health Evaluation

| ID | Requirement |
|---|---|
| FR41 | Compare resource usage against configurable thresholds. |
| FR42 | Generate warnings when thresholds are exceeded. |
| FR43 | Identify critical resource conditions. |
| FR44 | Generate an overall system health status. |
| FR45 | Display specific problems affecting the health status. |

### H. Reporting and Logging

| ID | Requirement |
|---|---|
| FR46 | Generate readable system health reports. |
| FR47 | Include timestamps in reports. |
| FR48 | Assign a unique run ID to each report. |
| FR49 | Save reports to platform-specific log files. |
| FR50 | Preserve previous reports using append-only logging. |
| FR51 | Display recent monitoring reports. |
| FR52 | Display warning and critical events separately. |
| FR53 | Rotate log files when they reach 1 MB. |
| FR54 | Check available storage before writing reports. |

### I. User Interface and Automation

| ID | Requirement |
|---|---|
| FR55 | Provide an interactive numbered menu. |
| FR56 | Allow users to run a single monitoring check. |
| FR57 | Allow continuous monitoring. |
| FR58 | Allow users to configure monitoring intervals. |
| FR59 | Allow users to view recent reports. |
| FR60 | Allow users to configure resource thresholds. |
| FR61 | Provide help and usage instructions. |
| FR62 | Support command-line arguments. |
| FR63 | Handle interruption using Ctrl+C safely. |

## 5. Platform-Specific Technologies

### Linux – Bash

| Function | Commands |
|---|---|
| System information | `hostname`, `uname`, `lscpu` |
| CPU | `/proc/stat`, `top` |
| Memory | `free` |
| Disk | `df`, `df -i` |
| Processes | `ps` |
| Uptime | `uptime` |
| Network | `ping`, `getent`, `ip` |
| Drivers | `lspci`, `lsmod` |
| Services | `systemctl` |
| Temperature | `sensors`, `/sys/class/thermal` |
| Battery | `/sys/class/power_supply` |

### Windows – PowerShell

| Function | Commands |
|---|---|
| System information | `Get-ComputerInfo` |
| CPU | `Get-CimInstance Win32_Processor` |
| Memory | `Get-CimInstance Win32_OperatingSystem` |
| Disk | `Get-Volume` |
| Processes | `Get-Process` |
| Uptime | `Get-CimInstance Win32_OperatingSystem` |
| Network | `Test-Connection`, `Resolve-DnsName` |
| Network interfaces | `Get-NetAdapter` |
| Drivers | `Get-CimInstance Win32_PnPSignedDriver` |
| Services | `Get-Service` |
| Temperature | Available hardware sensor interfaces |
| Battery | `Get-CimInstance Win32_Battery` |

Optional or unavailable hardware information must display N/A rather than cause application failure.

## 6. Health Thresholds

Both platforms must use the same default thresholds.

| Metric | Warning | Critical |
|---|---:|---:|
| CPU usage | 70% | 90% |
| RAM usage | 75% | 90% |
| Swap/virtual memory | 25% | 60% |
| Disk usage | 80% | 95% |
| Inode usage (Linux) | 80% | 95% |
| Load average per core (Linux) | 1.0 | 2.0 |
| CPU temperature | 75°C | 90°C |

All thresholds must be configurable.

### Overall Health Rules

**HEALTHY**
- No resource thresholds exceeded.
- No abnormal processes detected.
- No failed services.
- Network connectivity available.
- No detected driver problems.

**WARNING**
- Any warning threshold exceeded.
- Abnormal processes detected.
- Failed services detected.
- Internet connection unavailable.
- Hardware devices with problematic drivers.

**CRITICAL**
- Any critical resource threshold exceeded.
- Critical system errors detected together with failed services.

Critical status takes priority over warning status.

### Exit Codes

- 0 = HEALTHY
- 1 = WARNING
- 2 = CRITICAL
- 3 = Application or usage error

## 7. User Interface

Both platforms must provide an equivalent interactive menu.

```text
========================================
       SYSTEM HEALTH MONITOR
========================================

Operating System: Windows / Linux

1. Run System Check
2. Continuous Monitoring
3. View Recent Reports
4. View System Information
5. Configure Thresholds
6. Exit

========================================
Select an option:
```

## 8. Non-Functional Requirements

| Category | Requirement |
|---|---|
| Compatibility | Native Linux and Windows support. |
| Performance | Normal checks should finish within five seconds, excluding network timeout. |
| Usability | Clear, readable and consistently formatted reports. |
| Reliability | Handle missing commands and unsupported hardware. |
| Maintainability | Use functions and avoid duplicated code. |
| Portability | Use platform-native commands. |
| Safety | Read-only monitoring. |
| Error handling | Handle invalid input, permissions and failed commands. |
| Logging | Preserve historical records and rotate oversized logs. |

The application must not automatically terminate processes, restart services, modify drivers or change system settings.

## 9. Project Structure

```text
system-monitor/
│
├── linux/
│   └── health_monitor.sh
│
├── windows/
│   └── health_monitor.ps1
│
├── config/
│   └── thresholds.conf
│
├── logs/
│   ├── linux/
│   │   └── health_monitor.log
│   │
│   └── windows/
│       └── health_monitor.log
│
├── tests/
│   └── test_cases.md
│
└── README.md
```

## 10. Development Plan

| Phase | Task | Learning Area |
|---|---|---|
| 1 | Create Linux and Windows scripts | Script structure |
| 2 | Display system information | Variables and commands |
| 3 | Monitor CPU and load | Resource monitoring |
| 4 | Monitor RAM, swap and disk | Data processing |
| 5 | Check internet and DNS | Networking |
| 6 | Monitor processes | Loops and conditions |
| 7 | Check hardware and drivers | System administration |
| 8 | Monitor services and battery | Platform commands |
| 9 | Evaluate system health | Conditional logic |
| 10 | Generate reports and logs | File handling |
| 11 | Create menus and automation | Functions and loops |
| 12 | Add error handling | Validation and exit codes |
| 13 | Test both operating systems | Debugging |
| 14 | Finalize documentation | README and testing |

## 11. Testing Requirements

The following tests must be performed on both platforms where applicable:

| Test | Expected Result |
|---|---|
| Normal system conditions | HEALTHY |
| CPU above warning threshold | WARNING |
| RAM above critical threshold | CRITICAL |
| Disk above warning threshold | WARNING |
| Internet disconnected | WARNING |
| DNS unavailable | Network warning |
| Failed service detected | WARNING |
| High resource-consuming process | WARNING |
| Missing optional utility | N/A, continue |
| Unsupported hardware | N/A, continue |
| Invalid menu selection | Error message |
| Invalid monitoring interval | Error message |
| Log reaches 1 MB | Log rotation |
| Ctrl+C during monitoring | Clean exit |
| No battery available | N/A |

## 12. Deliverables

1. `health_monitor.sh` – Linux monitoring application.
2. `health_monitor.ps1` – Windows monitoring application.
3. `thresholds.conf` – Shared monitoring threshold configuration.
4. `logs/` – Sample monitoring records for both platforms.
5. `README.md` – Installation, configuration and usage instructions.
6. `test_cases.md` – Testing procedures and results.

## 13. Definition of Done

- Both Linux and Windows implementations work natively.
- Both produce consistent health reports.
- All core monitoring requirements are implemented.
- Unsupported features are handled gracefully.
- Warning and critical conditions are correctly identified.
- Logs are saved and rotated correctly.
- Interactive and command-line modes work.
- Invalid input and missing permissions are handled.
- Continuous monitoring can be stopped safely.
- Bash passes ShellCheck.
- PowerShell passes appropriate syntax and script validation.
- Neither implementation modifies the monitored system.

## 14. Future Enhancements

- JSON report generation.
- Automatic monitoring using cron and Windows Task Scheduler.
- Daily and weekly health summaries.
- Remote monitoring of multiple computers.
- GPU monitoring.
- Listening port monitoring.
- Failed login detection.
- Desktop notifications.
- Web-based monitoring dashboard.

## 15. Development Approach

Develop the Linux implementation first using Bash, then implement the equivalent Windows functionality using PowerShell.

Build one feature at a time, test it independently on each platform, and integrate it into the main application.

The final objective is a cross-platform system monitoring tool that provides consistent diagnostics and reporting on both Linux and Windows computers.
