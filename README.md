# Caff

**简体中文** · [English](README.en.md)

Caff 是一款 macOS 菜单栏防休眠工具。它把 Mac 的防休眠状态与某个正在运行的进程关联起来。例如，`rsync` 正在备份文件时，可以让 Mac 保持唤醒，同时允许显示器熄屏。备份进程退出后，Caff 会自动结束这项防休眠任务。

## 使用方法

1. 打开 Caff，点击菜单栏里的咖啡杯图标。Caff 不占用 Dock 栏。
2. 在「进程」中选择应用或进程。要为备份设置防休眠，可以直接搜索 `rsync`。
3. 勾选「阻止 Mac 因闲置而睡眠」，将持续时间设为「直到进程退出」，然后点击「启动防休眠」。也可以选择 15 分钟、1 小时，或输入自定义分钟数（正整数）。即使设置了时限，目标进程提前退出也会结束任务。
4. 任务运行期间，菜单栏图标会变成闪电。再次点击会直接打开「防休眠」列表。要提前结束，选中任务并点击「停止防休眠」。最后一项任务结束后，图标恢复为咖啡杯，下次打开时显示「进程」。

## 查找进程

- 「运行中的应用」列在最上方，使用 macOS 提供的本地化应用名称和图标。下方是所有用户的进程树，点击进程左侧的箭头可以展开子进程。
- 搜索支持应用名称、可执行文件名、PID 和用户名，忽略大小写。当前用户的匹配应用优先显示，其他匹配进程会连同父进程一起显示，方便辨认同名的辅助进程。
- 自己的进程只显示 PID，其他用户的进程同时显示用户名和 PID。

## 防休眠选项

可以为同一进程组合多个选项，也可以同时为多个进程创建任务。Caff 通过 IOKit 向 macOS 申请防休眠，各选项对应系统命令 `caffeinate` 的参数。

| 参数 | 作用 |
| --- | --- |
| `-i` | 阻止 Mac 因闲置而睡眠，显示器仍可按系统设置熄屏。 |
| `-d` | 阻止显示器因闲置而熄屏。 |
| `-m` | 阻止磁盘因闲置而休眠。 |
| `-s` | 接通交流电源时阻止系统睡眠。 |
| `-u` | 向系统声明用户活动。未设置时限时，此选项持续 5 秒。 |

## 从源码构建

Caff 支持 macOS 14 或更高版本，在 macOS 26 及以上使用液态玻璃界面。项目已使用 Xcode 27.2 验证构建。

在仓库根目录运行以下命令，即可用本机签名构建并打开应用。也可以在 Xcode 中打开 `Caff.xcodeproj`，选择 `Caff` 方案和「我的 Mac」运行。

```sh
xcodebuild -project Caff.xcodeproj -scheme Caff -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
open build/Build/Products/Release/Caff.app
```
