# 东京股神 9800

这是 **STONKS-9800**（TERNOX，2023）在 ARM Linux 掌机上的 PortMaster 移植包。

游戏是 GameMaker 2026 构建，并且使用了 YoYo Compiler（YYC）：`data.win` 里没有字节码，所以 GMLoader / GMLoaderNext 无法运行它。本移植改为用 Box64 运行官方的 x86_64 **Linux** 构建，由 Westonpack + gl4es 提供 X11/OpenGL 环境。启动脚本会把 Valve `libsteam_api.so` 里的 Steam 重启检查补丁成直接返回 false，因此没有运行 Steam 也能正常启动。

## 安装

1. 在 Steam 上拥有 STONKS-9800；
2. 用 Steam 客户端控制台 `steam://open/console` 下载 Linux depot：

   ```
   download_depot 1539140 1539142
   ```

3. 把 `Steam/steamapps/content/app_1539140/depot_1539142/` 里的内容复制到 `ports/stonks9800/gamedata/`。复制完成后应存在 `gamedataSTONKS_9800` 和 `gamedata/assets/game.unx`；
4. 在 PortMaster 中启动 **STONKS-9800**。首次启动会自动下载 `weston_pkg_0.2` 运行时。

如果是手动把文件夹复制到掌机，先给启动脚本加执行权限：

```
chmod +x ports/stonks9800/STONKS-9800.sh
```

不能使用 Windows 版：它同样是 YYC 构建，没有可供 GameMaker 兼容层执行的字节码。

## 操作

端口让 gptokeyb 完全接管实体手柄：

- gptokeyb 以 Xbox 360 模式读取实体手柄，并创建一个虚拟 Xbox 360 手柄给游戏；
- 游戏的 GameMaker 手柄层是自己扫 `/dev/input/event*` 的，**不读 SDL 的环境变量**：`SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT` 对这一层无效，它只是因为实体手柄没有映射才忽略实体手柄。所以脚本里那份 SDL 映射只给 gptokeyb 用（export 后由 gptokeyb 继承），启动游戏进程时**刻意不传** `SDL_GAMECONTROLLERCONFIG`，否则实体手柄会被当成第二个手柄，产生双份输入；
- 每次启动都会重写 `gamedata/control.ini`（以及 `assets/control.ini`），写 `always_keyboard = 0 / always_gamepad = 1`。这一项对手柄导航很关键：设成 0（自动）时十字键在菜单里会失效。想试自动模式，在端口目录放一个空的 `auto_input` 文件即可。游戏实际读取的是 `gamedata/control.ini`
- 光标默认保持游戏原版：`draw_cursor()` 是游戏自己画的指针，需要用鼠标点选时要看到它。如果用手柄时指针仍然碍事，在文件目录放一个空的 `hide_cursor` 文件，启动脚本会把 `STONKS_9800` 里 `draw_cursor` 的函数入口（文件偏移 `0x6a83a0`）改成 `xor eax,eax; ret`，让这个函数直接返回、不再画指针；删掉 `hide_cursor` 后下一次启动会自动还原。

## 长时间运行后按键卡住（输入重同步补丁）

游戏的 Linux 手柄层直接读 `/dev/input/event*`。内核 evdev 缓冲溢出时会往客户端队列里插入 `SYN_DROPPED`，游戏收到后只重读了各轴，**没有重读按键状态**——整个二进制里没有任何 `EVIOCGKEY` 调用。于是溢出那一下松开的按键会永远停在「按下」：表现就是玩十几分钟后概率性地某个键一直触发、指针和手柄互相抢输入。

启动脚本会在 `STONKS_9800` 的 `SYN_DROPPED` 分支上打一个小补丁（文件偏移 `0x2c398b0`，32 字节，会先校验原字节再打）：

```
重读各轴（保留原逻辑）
清空按键缓存（全部当作「松开」）
```

补丁只改这一段，删掉游戏文件重新下载后会自动重打；版本对不上时只打印「未识别的版本」并跳过，不会破坏文件。代价是：如果溢出发生时你正按着某个键，它会被当作已松开，需要重新按一次。

## 指针（模组）

游戏这边的机制：

- 游戏从 X11 读指针位置（`mouse_x` / `window_mouse_get_x`），屏幕上看到的指针是它自己用 `draw_cursor()` 画的；
- **游戏自己从不移动系统指针**：整个二进制里 `display_mouse_set` / `window_mouse_set` / `window_set_cursor` / `cursor_sprite_set` 只被模组桥接函数（`__catspeak_get_gml_interface`）引用，游戏自己的 GML 一次都没调用；
- 游戏画面只占实际桌面的一部分，系统指针可以停在窗口外的黑边上，这时游戏读到的指针坐标就落在画面外。

所以本项目自带的模组 `mods/left_stick_mouse.meow` 在「输入采集前」和「绘制结束前」各检查一次指针，跑出**游戏窗口**（不是整个桌面）就按窗口坐标拉回窗口内。用窗口坐标的原因是：只夹到桌面范围的话，指针可以停在窗口外的黑边上。

启动脚本会把它复制到 `save/.config/STONKS_9800/mods/`，并在 `mods_config.json` 里把它置为启用（这个文件每次启动都重写，避免游戏把它改回禁用）。

可调项（都在模组文件顶部）：

- `MOVE_WITH_STICK = false`：默认关闭。设成 `true` 会让模组自己用左摇杆移动指针 —— **不建议**，游戏本身也在动指针，两者叠加会变成双倍速度，看起来更像“飘”。
- `STICK_AXIS_X` / `STICK_AXIS_Y`：只有上面那项打开时才生效，默认 `0/1`（左摇杆），可改 `2/3`、`4/5`。
- `DEBUG_LOG = false`：默认关闭。改成 `true` 会把指针/窗口/桌面坐标、游戏自己的锁定指针全局（`lock=`，即 `mouse_lock_x/mouse_lock_y`）、是否屏蔽系统指针（`suppress=` = `window_mouse_suppress`）和摇杆值写进 `log.txt` 的 `[pointerguard]` 行（只在变化时写）。如果在项目目录放一个空的 `debug_pointer` 文件，启动脚本会在复制模组时把它打开。
- `DEBUG_EVERY = 30`：调试行的最短间隔（帧）。

改项目目录里的 `mods/left_stick_mouse.meow`（每次启动都会复制到存档目录），改完重启游戏即可。想彻底关掉这个模组：把项目目录里的 `mods/left_stick_mouse.meow` 删掉（`mods_config.json` 每次启动都会被重写，改 JSON 没用）。

| 按键 | 功能 |
|--|--|
| 十字键 / 右摇杆 | 菜单导航 |
| 左摇杆 | 移动鼠标指针（点选存档槽等） |
| A / B | 确认 / 返回 |
| Start | 暂停 / 菜单 |
| Select + Start | 退出端口 |

原版游戏用 `Alt+Enter` 切换全屏（GameMaker 内置快捷键），游戏设置里也有 `fullscreen` 选项。游戏未全屏且掌机没有键盘时，请在游戏内设置菜单里打开全屏。

## 日志

默认只写**精简日志**：`stonks9800/logfilter.awk` 把游戏的输出过一遍再写进 `log.txt`（脚本会打印一行 `[port] 日志模式：精简` 确认）。被过滤掉的都是纯噪音：

- 游戏 Logger 的**双份打印**：每条消息都会先带时间戳打一遍、再原样打一遍，连续的重复只留第一条；
- 每回合 dump 的**状态变量**：`delaydays=[...]`、`human_list_...`、`company_*`、`newsletter="..."` 之类，单条最长能到 400 KB；
- 过程日志：`[diag]`、`alarm/event` 回合流程、`Human generate N`、对话框/窗口调试输出、手柄轴重读（`Joystick : Re-read Axis`）、GLX 扩展列表；
- 反复出现的同类消息：同一种调试消息（数字归一后相同）最多保留 3 条，其余在日志末尾汇总条数。

实测一轮约 2 MB / 11000 行 → **约 20 KB / 300 行**；错误、警告、存档、模组加载、启动和退出信息全部保留。

需要排查问题时，在**项目目录**（`ports/stonks9800/`）里放一个空文件再启动，可叠加：

| 标记文件 | 效果 |
|--|--|
| `debug_log` | 完整日志，完全不过滤（约 2 MB/次） |
| `debug_diag` | 额外保留游戏内部诊断：`[diag]`、`alarm`/`event` 回合日志、各类调试打印 |
| `debug_input` | 额外保留手柄/evdev 噪音：`Joystick : Re-read Axis`、`GAMEPAD: Enumerating`、设备映射探测 |
| `debug_pointer` | 指针保护模组每 30 帧写一行 `[pointerguard]`（坐标、窗口/桌面尺寸、游戏内部指针全局、摇杆值） |

脚本会在日志开头写明当前模式和启动环境，例如：

```
[port] 启动 2026-11-27 10:08:42  CFW=ROCKNIX  aarch64
[port] 日志模式：精简  开关：debug_input debug_pointer
```

这两行会先直接写进 `log.txt`（脚本先把输出接到文件，验证过滤器可用后才切换到过滤管道），所以即使后面出了问题也一定能在日志里看到启动痕迹。如果 `log.txt` 本身不可写（比如上一次是以 root 写的），脚本会尝试取回权限；仍然不行就只输出到控制台并写 `[port] 日志模式：不写文件`，绝不会因为写日志失败而卡住启动。

如果过滤器因为某种原因跑不起来（没有 `awk`、`logfilter.awk` 缺失或损坏、awk 不支持脚本里用到的函数），日志里会看到

```
[port] 日志模式：完整（awk 无法运行 logfilter.awk）
```

后面跟着 awk 的报错，同时游戏照常以完整日志运行——过滤失败绝不会影响启动。

从 Windows 往掌机拷文件时注意保持 **LF** 换行：CRLF 会让设备上的 bash/awk 直接报语法错误（端口启动不了、也没有日志）。仓库里的 `.gitattributes` 已经把这些文件固定成 `eol=lf`；脚本读取 `logfilter.awk` 时也会先去掉 `\r` 兜底。

反馈问题时请附 `log.txt`；如果涉及手柄或指针，加上对应的标记再跑一次。删掉标记文件就回到精简模式。想改过滤规则，直接编辑 `stonks9800/logfilter.awk`（每次启动游戏时都会重新读取）。

## 存档位置

存档被重定向到文件目录：

```
ports/stonks9800/save/.config/STONKS_9800/
```

游戏固定使用 `$HOME/.config/<游戏名>` 所以启动脚本改用软链接：把 `/storage/.config/STONKS_9800` 指向 `save/.config/STONKS_9800`。之后游戏以为自己在写 `/storage`，实际都落在端口目录里。启动脚本是幂等的，已经是软链接时不会再动。想换回系统目录：删掉软链接、把 `.portbak` 改回原名即可。

## 说明

- 存档、`settings.ini` 和模组都在 `ports/stonks9800/save/.config/STONKS_9800/`（见上面「存档位置」）。
- Steam 成就、云存档、创意工坊不可用。Valve 的 `libsteam_api.so` 里 `SteamAPI_RestartAppIfNecessary()` 在非 Steam 环境会返回 true，Steamworks 扩展收到后会直接结束游戏；启动脚本会把这个函数补丁成直接返回 false（首次运行自动处理，原文件备份为 `libsteam_api.so.orig`，重新下载游戏文件后也会自动重打）。
- 游戏通过 Box64 模拟运行，帧率会低于 Steam Deck；1 GB 内存的机器建议开启 swap。
- 如果在某些 CFW 上没有声音，本项目已经把 SDL 切到 ALSA 后端，仍有问题请检查系统的音频输出设置。
- 游戏自带的 mod 系统可以正常使用：把自己的 `.meow` 放进存档目录的 `mods/` 即可。

## 致谢

感谢 TERNOX 制作 STONKS-9800。Box64 包装层是自由软件；游戏本体需要从 Steam 购买，不随移植版本分发。

- [box64](https://github.com/ptitSeb/box64) —— MIT，见 `stonks9800/licenses/box64.LICENSE`
- OpenSSL 1.0.0 库（Linux 构建需要）—— 见 `stonks9800/licenses/OpenSSL.LICENSE`
- `libstdc++.so.6` / `libgcc_s.so.1` —— GCC Runtime Library Exception，见 `stonks9800/licenses/GCC-RUNTIME.txt`
- Westonpack 运行时（`weston_pkg_0.2`）和 gptokeyb2 由 PortMaster 提供。
