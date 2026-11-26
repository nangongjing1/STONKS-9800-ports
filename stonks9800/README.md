# STONKS-9800: Stock Market Simulator —— PortMaster 移植版

这是 **STONKS-9800**（TERNOX，2023）在 PortMaster 掌机上的 ARM Linux 移植包。

游戏是 GameMaker 2026 构建，并且使用了 YoYo Compiler（YYC）：`data.win` 里没有字节码，
所以 GMLoader / GMLoaderNext 无法运行它。本移植改为用 Box64 运行官方的 x86_64 **Linux**
构建，由 Westonpack + gl4es 提供 X11/OpenGL 环境。启动脚本会把 Valve `libsteam_api.so`
里的 Steam 重启检查补丁成直接返回 false，因此没有运行 Steam 也能正常启动。

## 安装

1. 在 Steam 上拥有 STONKS-9800；
2. 用 Steam 客户端控制台 `steam://open/console` 下载 Linux depot：

   ```
   download_depot 1539140 1539142
   ```

3. 把 `Steam/steamapps/content/app_1539140/depot_1539142/` 里的内容复制到
   `ports/stonks9800/gamedata/`。复制完成后应存在 `gamedata/STONKS_9800` 和
   `gamedata/assets/game.unx`；
4. 在 PortMaster 中启动 **STONKS-9800**。首次启动会自动下载 `weston_pkg_0.2`
   运行时。

如果是手动把端口文件夹复制到掌机，先给启动脚本加执行权限：

```
chmod +x ports/stonks9800/STONKS-9800.sh
```

不能使用 Windows 版：它同样是 YYC 构建，没有可供 GameMaker 兼容层执行的字节码。

## 操作

端口让 gptokeyb 完全接管实体手柄：

- gptokeyb 以 Xbox 360 模式读取实体手柄，并创建一个虚拟 Xbox 360 手柄给游戏；
- 游戏进程通过 `SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0x045e/0x028e` 只识别这个虚拟手柄，
  实体手柄不会再产生第二份输入；
- 每次启动都会重写 `gamedata/control.ini`（以及 `assets/control.ini`），强制
  `always_gamepad = 1`，保证游戏始终处于手柄模式。游戏实际读取的是 `gamedata/control.ini`，
  日志里的 `Failed to open file: .../gamedata/control.ini` 就是之前只写了 `assets/` 导致的；
- gptokeyb 监听实际进程 `box64`，按住 Select 再按 Start 退出端口（之前监听 `STONKS_9800`
  时进程名不匹配，所以退出热键无效）；
- 如果系统里有 `swaymsg`（ROCKNIX 的 sway 会话），启动时会把系统指针设置为“1 秒不动就隐藏”，
  避免实体鼠标事件在屏幕上留下指针；
- 游戏自己用 GML 脚本 `draw_cursor()` 绘制鼠标指针（45 个界面对象都会在绘制末尾调用它），
  系统层的游标设置管不到它。启动脚本会把 `STONKS_9800` 里 `draw_cursor` 的函数入口
  （文件偏移 `0x6a83a0`）改成 `xor eax,eax; ret`，让这个函数直接返回、不再画指针；
  手柄导航的高亮由另外的代码绘制，不受影响。校验通过才打补丁，已打过会跳过，
  重新下载游戏文件后会自动重打。

想恢复指针显示，在端口目录（`ports/stonks9800/`）放一个空的 `keep_cursor` 文件即可，
启动脚本会自动把函数序言写回去；也可以手动还原：

```
printf '\125\101\127\101\126\101\125\101\124\123' | dd of=gamedata/STONKS_9800 bs=1 seek=6980512 conv=notrunc
```

| 按键 | 功能 |
|--|--|
| 十字键 / 左摇杆 | 菜单导航 |
| A / B | 确认 / 返回 |
| Start | 暂停 / 菜单 |
| Select + Start | 退出端口 |

原版游戏用 `Alt+Enter` 切换全屏（GameMaker 内置快捷键），游戏设置里也有 `fullscreen`
选项。掌机没有键盘时，请在游戏内设置菜单里打开全屏。

## 说明

- 存档和 `settings.ini` 保存在 `ports/stonks9800/conf/`（`XDG_DATA_HOME`）。
- Steam 成就、云存档、创意工坊不可用。Valve 的 `libsteam_api.so` 里
  `SteamAPI_RestartAppIfNecessary()` 在非 Steam 环境会返回 true，Steamworks 扩展收到后
  会直接结束游戏；启动脚本会把这个函数补丁成直接返回 false（首次运行自动处理，原文件
  备份为 `libsteam_api.so.orig`，重新下载游戏文件后也会自动重打）。
- 游戏通过 Box64 模拟运行，帧率会低于 Steam Deck；1 GB 内存的机器建议开启 swap。
- 如果在 ROCKNIX/AmberELEC 上没有声音，端口已经把 SDL 切到 ALSA 后端，仍有问题请检查
  系统的音频输出设置。
- `mods/` 和游戏内的 mod 菜单可以在游戏自己的存档目录中正常使用。

## 致谢

感谢 TERNOX 制作 STONKS-9800。Box64 包装层是自由软件；游戏本体需要从 Steam 购买，
不随移植版本分发。

- [box64](https://github.com/ptitSeb/box64) —— MIT，见 `stonks9800/licenses/box64.LICENSE`
- OpenSSL 1.0.0 库（Linux 构建需要）—— 见 `stonks9800/licenses/OpenSSL.LICENSE`
- `libstdc++.so.6` / `libgcc_s.so.1` —— GCC Runtime Library Exception，见
  `stonks9800/licenses/GCC-RUNTIME.txt`
- Westonpack 运行时（`weston_pkg_0.2`）和 gptokeyb2 由 PortMaster 提供。
