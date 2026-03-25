# Claude Code Notification

Claude Code 自定义通知系统，替代 Windows 原生 Toast，支持消息队列、动画堆叠。

## 特性

- **WPF 自定义弹窗** — 暗色主题，圆角卡片，右下角弹出
- **消息队列** — 最多显示 5 条，超出的被挤出屏幕底部
- **动画效果** — 新消息从右侧滑入最上方，旧消息被推下，消失时向下滑出
- **Daemon 架构** — 单进程管理所有通知窗口，自动启停
- **项目区分** — 按项目路径显示不同图标颜色和标题

## 文件说明

| 文件 | 说明 |
|------|------|
| `stop-notify.ps1` | 入口脚本，接收 stdin JSON，写入队列，确保 daemon 运行 |
| `notify-daemon.ps1` | 常驻进程，轮询队列目录，管理所有通知窗口的生命周期和动画 |
| `notify-popup.ps1` | 独立弹窗脚本（单通知模式，daemon 之前的版本） |
| `icon-claude.png` | 通知图标 |

## 安装

1. 将文件复制到 `~/.claude/hooks/` 目录
2. 在 `~/.claude/settings.json` 中配置 Stop hook：

```json
{
  "hooks": {
    "Stop": [
      {
        "matcher": "",
        "hooks": [
          {
            "type": "command",
            "command": "powershell -NoProfile -ExecutionPolicy Bypass -File 'C:/Users/你的用户名/.claude/hooks/stop-notify.ps1'"
          }
        ]
      }
    ]
  }
}
```

## 自定义

### 修改项目图标颜色

在 `stop-notify.ps1` 中修改判断逻辑：

```powershell
if ($json.cwd -like '*你的项目*') {
    $title = "MyProject [$cwd]"
    $iconChar = 'M'
    $iconColor = '#FF5722'
}
```

### 修改最大显示条数

在 `notify-daemon.ps1` 中修改：

```powershell
$script:maxVisible = 5  # 改成你想要的数量
```

## 依赖

- Windows 10/11
- PowerShell 5.1+
- .NET Framework (WPF)
