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
- 游戏进程通过 `SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0x045e/0x028e` 只识别这个虚拟手柄，实体手柄不会再产生第二份输入；
- 每次启动都会重写 `gamedata/control.ini`（以及 `assets/control.ini`），写 `always_keyboard = 0 / always_gamepad = 1`。这一项对手柄导航很关键：设成 0（自动）时十字键在菜单里会失效。想试自动模式，在端口目录放一个空的 `auto_input` 文件即可。游戏实际读取的是 `gamedata/control.ini`
- 光标默认保持游戏原版：`draw_cursor()` 是游戏自己画的指针，需要用鼠标点选时要看到它。如果用手柄时指针仍然碍事，在文件目录放一个空的 `hide_cursor` 文件，启动脚本会把 `STONKS_9800` 里 `draw_cursor` 的函数入口（文件偏移 `0x6a83a0`）改成 `xor eax,eax; ret`，让这个函数直接返回、不再画指针；删掉 `hide_cursor` 后下一次启动会自动还原。

## 指针保护（模组）

先说结论：**游戏自己就会用左摇杆移动屏幕上的指针**，不需要模组代劳。问题在于它的指针逻辑会把光标推出画面外（日志里 `SYN_DROPPED` 上千次时最明显：输入事件被大量丢弃，指针会顺着最后一次的方向一直滑），一旦出界就找不回来。

所以端口自带的模组 `mods/left_stick_mouse.meow` 默认只做一件事：每帧检查系统指针坐标，越出屏幕就拉回边界内。启动脚本会把它复制到 `save/.config/STONKS_9800/mods/`，并在 `mods_config.json` 里把它置为启用（这个文件每次启动都重写，避免游戏把它改回禁用）。

可调项（都在模组文件顶部）：

- `MOVE_WITH_STICK = false`：默认关闭。设成 `true` 会让模组自己用左摇杆移动指针 —— **不建议**，游戏本身也在动指针，两者叠加会变成双倍速度，看起来更像“飘”。
- `STICK_AXIS_X` / `STICK_AXIS_Y`：只有上面那项打开时才生效，默认 `0/1`（左摇杆），可改 `2/3`、`4/5`。
- `DEBUG_LOG = false`：默认关闭。改成 `true` 会把指针坐标写进 `log.txt` 的 `[pointerguard]` 行（只在变化时写），用来确认指针是否被推到界外。

改端口目录里的 `mods/left_stick_mouse.meow`（每次启动都会复制到存档目录），改完重启游戏即可。想彻底关掉这个模组：把端口目录里的 `mods/left_stick_mouse.meow` 删掉（`mods_config.json` 每次启动都会被重写，改 JSON 没用）。

| 按键 | 功能 |
|--|--|
| 十字键 / 右摇杆 | 菜单导航 |
| 左摇杆 | 移动鼠标指针（点选存档槽等） |
| A / B | 确认 / 返回 |
| Start | 暂停 / 菜单 |
| Select + Start | 退出端口 |

原版游戏用 `Alt+Enter` 切换全屏（GameMaker 内置快捷键），游戏设置里也有 `fullscreen` 选项。游戏未全屏且掌机没有键盘时，请在游戏内设置菜单里打开全屏。

## 存档位置

存档被重定向到文件目录：

```
ports/stonks9800/save/.config/STONKS_9800/
```

游戏固定使用 `$HOME/.config/<游戏名>`所以启动脚本改用软链接：把 `/storage/.config/STONKS_9800` 指向 `save/.config/STONKS_9800`。之后游戏以为自己在写 `/storage`，实际都落在端口目录里。启动脚本是幂等的，已经是软链接时不会再动。想换回系统目录：删掉软链接、把 `.portbak` 改回原名即可。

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
