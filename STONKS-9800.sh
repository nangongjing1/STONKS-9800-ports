#!/bin/bash

XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}

if [ -d "/opt/system/Tools/PortMaster/" ]; then
  controlfolder="/opt/system/Tools/PortMaster"
elif [ -d "/opt/tools/PortMaster/" ]; then
  controlfolder="/opt/tools/PortMaster"
elif [ -d "$XDG_DATA_HOME/PortMaster/" ]; then
  controlfolder="$XDG_DATA_HOME/PortMaster"
else
  controlfolder="/roms/ports/PortMaster"
fi

source "$controlfolder/control.txt"
[ -f "${controlfolder}/mod_${CFW_NAME}.txt" ] && source "${controlfolder}/mod_${CFW_NAME}.txt"
get_controls

GAMEDIR="/$directory/ports/stonks9800"
DATADIR="$GAMEDIR/gamedata"
CONFDIR="$GAMEDIR/conf"
BINARY="STONKS_9800"

cd "$GAMEDIR" || exit 1

# 日志过滤；
# 过滤器验证通过后再把输出切到「awk 过滤 → 直接追加 log.txt」。
# 默认只写精简日志：logfilter.awk 会过滤掉
#   * 游戏 Logger 的双份打印（每条消息「带时间戳 + 原样」各一遍）；
#   * 每回合 dump 的状态变量（delaydays=... / human_list_... 等，单条能到 400 KB）；
#   * [diag] / alarm / event 之类过程日志；手柄重读、GLX 列表等重复噪音。
# 需要排查问题时在端口目录放一个空文件再启动（可叠加）：
#   debug_log      完整日志，完全不过滤（约 2 MB/次）
#   debug_input    额外保留手柄/evdev 噪音（Re-read Axis、GAMEPAD: Enumerating …）
#   debug_diag     额外保留游戏内部诊断（[diag]、alarm/event 回合日志）
#   debug_pointer  指针保护模组每隔几十帧写一行 [pointerguard] 坐标
# 任何一步不可用（没有 awk、规则文件损坏、awk 不支持某个函数）都会退回完整日志，
> "$GAMEDIR/log.txt" 2>/dev/null
LOG_FILE="$GAMEDIR/log.txt"
if ! ( : >> "$LOG_FILE" ) 2>/dev/null; then
  $ESUDO chmod 666 "$LOG_FILE" 2>/dev/null
  $ESUDO touch "$LOG_FILE" 2>/dev/null
fi
LOGGING=0
if ( : >> "$LOG_FILE" ) 2>/dev/null; then
  LOGGING=1
  exec >> "$LOG_FILE" 2>&1
fi
echo "[port] 启动 $(date '+%Y-%m-%d %H:%M:%S')  CFW=${CFW_NAME:-?}  $(uname -m 2>/dev/null)"
trap 'echo "[port] 脚本已退出"' EXIT

log_ok=0
log_why=""
logflags=""
keep_input=0
keep_diag=0
if [ -f "$GAMEDIR/debug_pointer" ]; then
  logflags="debug_pointer"
fi

if [ -f "$GAMEDIR/debug_log" ]; then
  log_why="debug_log"
elif [ ! -f "$GAMEDIR/logfilter.awk" ]; then
  log_why="缺少 logfilter.awk"
else
  # 这两个开关只在精简模式下有意义
  if [ -f "$GAMEDIR/debug_input" ]; then
    keep_input=1
    logflags="${logflags:+$logflags }debug_input"
  fi
  if [ -f "$GAMEDIR/debug_diag" ]; then
    keep_diag=1
    logflags="${logflags:+$logflags }debug_diag"
  fi
  # 选 awk：优先 awk，没有就用 busybox awk
  LOG_AWK=""
  if command -v awk >/dev/null 2>&1; then
    LOG_AWK="awk"
  elif command -v busybox >/dev/null 2>&1; then
    LOG_AWK="busybox awk"
  fi
  LOG_AWK_FILE=/tmp/stonks-logfilter.awk
  if [ -z "$LOG_AWK" ]; then
    log_why="没有 awk"
  else
    # 去掉可能的 CRLF（文件是从 Windows 复制过来的话会带上），再拿几行样例试跑一遍
    tr -d '\r' < "$GAMEDIR/logfilter.awk" > "$LOG_AWK_FILE" 2>/dev/null
    probe_in='Warning! probe
Warning! probe
[diag] probe
keep me'
    if [ ! -s "$LOG_AWK_FILE" ]; then
      log_why="logfilter.awk 读取失败"
    elif printf '%s\n' "$probe_in" | $LOG_AWK -v keep_input=0 -v keep_diag=0 -f "$LOG_AWK_FILE" 2>/dev/null | grep -qx 'keep me'; then
      log_ok=1
    else
      sed 's/^[[:space:]]*fflush();[[:space:]]*$/;/' "$LOG_AWK_FILE" > "$LOG_AWK_FILE.nf" 2>/dev/null
      if printf '%s\n' "$probe_in" | $LOG_AWK -v keep_input=0 -v keep_diag=0 -f "$LOG_AWK_FILE.nf" 2>/dev/null | grep -qx 'keep me'; then
        LOG_AWK_FILE="$LOG_AWK_FILE.nf"
        log_ok=1
      else
        log_why="$LOG_AWK 无法运行 logfilter.awk"
        # 把 awk 的报错也留在日志里，方便远程排查
        printf '%s\n' "$probe_in" | $LOG_AWK -v keep_input=0 -v keep_diag=0 -f "$LOG_AWK_FILE" 2>&1 | head -n 3
        printf '%s\n' "$probe_in" | $LOG_AWK -v keep_input=0 -v keep_diag=0 -f "$LOG_AWK_FILE.nf" 2>&1 | head -n 3
      fi
    fi
  fi
fi

if [ "$log_ok" = 1 ] && [ "$LOGGING" = 1 ]; then
  # 只有这里一个写日志的进程：awk 直接把结果追加到 log.txt。
  exec > >($LOG_AWK -v keep_input=$keep_input -v keep_diag=$keep_diag \
    -f "$LOG_AWK_FILE" >> "$LOG_FILE") 2>&1
  echo "[port] 日志模式：精简${logflags:+  开关：$logflags}"
elif [ "$LOGGING" = 0 ]; then
  echo "[port] 日志模式：不写文件（log.txt 不可写，只输出到控制台）"
else
  echo "[port] 日志模式：完整（${log_why:-未启用}）${logflags:+  开关：$logflags}"
fi

# 本移植只提供兼容层，游戏文件由玩家自己提供。
if [ ! -f "$DATADIR/$BINARY" ] || [ ! -f "$DATADIR/assets/game.unx" ]; then
  pm_message "Copy the Linux version of STONKS-9800 into ports/stonks9800/gamedata/ and launch again."
  sleep 5
  pm_finish
  exit 1
fi

mkdir -p "$CONFDIR"
$ESUDO chmod +x "$GAMEDIR/box64" "$DATADIR/$BINARY"

# Valve 的 SteamAPI_RestartAppIfNecessary() 在没有 Steam 时会返回 true，Steamworks 扩展收到后会直接结束游戏。
# 这里把该函数修补成 return false（xor eax,eax; ret），首次运行或重新下载游戏文件后会自动重打。
STEAM_LIB="$DATADIR/assets/libsteam_api.so"
STEAM_PATCH_OFFSET=174016  # 0x2a7c0，SteamAPI_RestartAppIfNecessary 的函数入口
if [ -f "$STEAM_LIB" ]; then
  steam_bytes=$(dd if="$STEAM_LIB" bs=1 skip=$STEAM_PATCH_OFFSET count=3 2>/dev/null | od -An -tx1 | tr -d ' \n')
  if [ "$steam_bytes" = "415741" ]; then
    [ -f "$STEAM_LIB.orig" ] || cp "$STEAM_LIB" "$STEAM_LIB.orig"
    printf '\061\300\303' | dd of="$STEAM_LIB" bs=1 seek=$STEAM_PATCH_OFFSET conv=notrunc 2>/dev/null
    steam_bytes=$(dd if="$STEAM_LIB" bs=1 skip=$STEAM_PATCH_OFFSET count=3 2>/dev/null | od -An -tx1 | tr -d ' \n')
    if [ "$steam_bytes" = "31c0c3" ]; then
      echo "[port] 已修补 libsteam_api.so：SteamAPI_RestartAppIfNecessary -> false"
    else
      pm_message "Failed to patch libsteam_api.so. Are the game files read-only?"
    fi
  elif [ "$steam_bytes" != "31c0c3" ]; then
    pm_message "Unknown libsteam_api.so build; cannot skip the Steam restart check."
  fi
fi

rm -f "$DATADIR/steam_appid.txt"

# 游戏自己用 GML 脚本 draw_cursor() 绘制鼠标指针，45 个界面对象都会在绘制末尾调用它。
# 默认保持原版：左摇杆鼠标（见下面安装的模组）需要看到指针才能点存档槽。
# 如果指针在用手柄时还是碍事，在目录里放一个空的 hide_cursor 文件，
# 脚本会把 draw_cursor 的函数入口改成「xor eax,eax; ret」，让它直接返回、不再画指针；
# 删掉 hide_cursor 后下一次启动会自动还原。函数序言是 55 41 57 41 56 41 55 41 54 53，
# 校验通过才打补丁，游戏文件重新下载后会自动重打。
CURSOR_PATCH_OFFSET=6980512  # 0x6a83a0，gml_Script_draw_cursor 的函数入口
CURSOR_PATCH_ORIG=55415741564155415453
CURSOR_PATCH_NEW=31c0c390909090909090
cursor_bytes=$(head -c $((CURSOR_PATCH_OFFSET + 10)) "$DATADIR/$BINARY" | tail -c 10 | od -An -tx1 | tr -d ' \n')
if [ -f "$GAMEDIR/hide_cursor" ]; then
  if [ "$cursor_bytes" = "$CURSOR_PATCH_ORIG" ]; then
    printf '\061\300\303\220\220\220\220\220\220\220' | dd of="$DATADIR/$BINARY" bs=1 seek=$CURSOR_PATCH_OFFSET conv=notrunc 2>/dev/null
    echo "[port] 检测到 hide_cursor，已修补 $BINARY：draw_cursor() 不再绘制鼠标指针"
  fi
elif [ "$cursor_bytes" = "$CURSOR_PATCH_NEW" ]; then
  printf '\125\101\127\101\126\101\125\101\124\123' | dd of="$DATADIR/$BINARY" bs=1 seek=$CURSOR_PATCH_OFFSET conv=notrunc 2>/dev/null
  echo "[port] 已还原 draw_cursor()：游戏会显示鼠标指针"
elif [ "$cursor_bytes" != "$CURSOR_PATCH_ORIG" ]; then
  echo "[port] 未识别的 $BINARY 版本，跳过鼠标指针补丁（原字节：$cursor_bytes）"
fi

# 输入状态重同步补丁。
# 游戏的 Linux 手柄层自己读 /dev/input/event*。内核 evdev 缓冲溢出时会给客户端插入 SYN_DROPPED，
# 游戏收到后只重读了各轴，但整个二进制里没有任何读取按键状态的 ioctl（EVIOCGKEY），所以溢出期间松开的按键会永远停在「按下」。
# 这就是运行一段时间后「某个键一直触发、指针和手柄互相抢输入」的来源。
# 这里把 SYN_DROPPED 分支改成「重读各轴 + 清空按键缓存」，之后再按键会让状态重新对齐。
#
# 原指令（32 字节）：
#   cmp eax,3            ; EV_SYN + SYN_DROPPED?
#   jne loop_end
#   mov edi,"Event SYN_DROPPED detected" / call puts
#   mov rdi,rbx / call resync_axes
#   jmp loop_end
# 新指令：
#   cmp al,3
#   jne skip                              ; 跳到原有的 jmp loop_end
#   mov rdi,rbx / call resync_axes        ; 保留原有的各轴重读
#   mov rdi,[rbx+0x778]                   ; 按键数组
#   movzx ecx,[rbx+0x32]                  ; 按键数量
#   xor eax,eax / rep stosb               ; 全部清成「松开」
#   jmp skip
# 注意：这段只有 32 字节，原来的 puts("Event SYN_DROPPED detected") 被覆盖掉了，
# 所以打完补丁后日志里不会再有这一行（各轴重读的 "Joystick : Re-read Axis" 还在）。
# 地址换算：ET_EXEC 且第一个 LOAD 段把文件偏移 0 映射到 0x400000，所以文件偏移 = 0x30398b0 - 0x400000。
PAD_RESYNC_OFFSET=$((0x2c398b0))  # 0x30398b0 - 0x400000
PAD_RESYNC_ORIG=83f8030f8527010000bf50c56e03e8dd733dfd4889dfe855010000e910010000
PAD_RESYNC_NEW=3c0375e94889dfe864010000488bbb780700000fb64b3231c0f3aaebd0909090
pad_bytes=$(head -c $((PAD_RESYNC_OFFSET + 32)) "$DATADIR/$BINARY" | tail -c 32 | od -An -tx1 | tr -d ' \n')
if [ "$pad_bytes" = "$PAD_RESYNC_ORIG" ]; then
  printf '\074\003\165\351\110\211\337\350\144\001\000\000\110\213\273\170\007\000\000\017\266\113\062\061\300\363\252\353\320\220\220\220' \
    | dd of="$DATADIR/$BINARY" bs=1 seek=$PAD_RESYNC_OFFSET conv=notrunc 2>/dev/null
  pad_bytes=$(head -c $((PAD_RESYNC_OFFSET + 32)) "$DATADIR/$BINARY" | tail -c 32 | od -An -tx1 | tr -d ' \n')
  if [ "$pad_bytes" = "$PAD_RESYNC_NEW" ]; then
    echo "[port] 已修补 $BINARY：evdev 缓冲溢出（SYN_DROPPED）后重读各轴并清空按键缓存"
  else
    pm_message "Failed to patch $BINARY (input resync). Are the game files read-only?"
  fi
elif [ "$pad_bytes" = "$PAD_RESYNC_NEW" ]; then
  echo "[port] 输入重同步补丁已存在，跳过"
else
  echo "[port] 未识别的 $BINARY 版本，跳过输入重同步补丁（原字节：$pad_bytes）"
fi

# 存档重定向到端口的 save/ 目录。
# 游戏固定用 $HOME/.config/<游戏名>，把这个目录换成指向 save/ 的软链接。
# 注意：游戏的实际家目录是 /storage，而脚本自己的 $HOME 不一定是它（可能是 /root），所以优先用 /storage。
SAVEDIR="$GAMEDIR/save"
NEW_SAVE="$SAVEDIR/.config/STONKS_9800"
if [ -d "/storage/.config" ]; then
  REAL_SAVE="/storage/.config/STONKS_9800"
else
  REAL_SAVE="$HOME/.config/STONKS_9800"
fi
echo "[port] 存档目录：$REAL_SAVE -> $NEW_SAVE"
mkdir -p "$NEW_SAVE"
if [ -L "$REAL_SAVE" ]; then
  echo "[port] 软链接已存在：$(readlink "$REAL_SAVE" 2>/dev/null)"
else
  if [ -d "$REAL_SAVE" ]; then
    # 第一次：旧存档先整份搬进 save/，旧目录改名留作备份
    if cp -R "$REAL_SAVE/." "$NEW_SAVE/" 2>/dev/null; then
      mv "$REAL_SAVE" "$REAL_SAVE.portbak" 2>/dev/null || $ESUDO mv "$REAL_SAVE" "$REAL_SAVE.portbak" 2>/dev/null || rm -rf "$REAL_SAVE" 2>/dev/null
    else
      echo "[port] 复制旧存档失败，跳过软链接"
    fi
  fi
  if [ -e "$REAL_SAVE" ]; then
    echo "[port] 存档软链接没建成：$REAL_SAVE 仍然存在"
  elif ln -s "$NEW_SAVE" "$REAL_SAVE" 2>/dev/null || $ESUDO ln -s "$NEW_SAVE" "$REAL_SAVE" 2>/dev/null; then
    echo "[port] 已建立软链接：$REAL_SAVE -> $NEW_SAVE"
  else
    echo "[port] 创建存档软链接失败：$REAL_SAVE -> $NEW_SAVE"
  fi
fi

# 安装指针保护模组（默认只把跑出屏幕的光标拉回边界内；可选左摇杆移动指针）。
# 模组要放进游戏实际读取的存档目录，也就是上面重定向后的 save/.config/STONKS_9800
MOD_SRC="$GAMEDIR/mods/left_stick_mouse.meow"
if [ -f "$MOD_SRC" ]; then
  for save_mod_dir in "$NEW_SAVE" "$NEW_SAVE/default"; do
    mkdir -p "$save_mod_dir/mods" 2>/dev/null || $ESUDO mkdir -p "$save_mod_dir/mods" 2>/dev/null
    if cp -f "$MOD_SRC" "$save_mod_dir/mods/" 2>/dev/null; then
      echo "[port] 已安装指针保护模组到 $save_mod_dir/mods/"
    fi
    # 游戏的模组默认是「禁用」，启用状态存在 mods/mods_config.json。
    # 这里每次启动都重写一份，保证模组处于启用状态（游戏自己也会改写这个文件）。
    mods_cfg="$save_mod_dir/mods/mods_config.json"
    cat > "$mods_cfg" <<EOF
{
  "schema_version": 5,
  "mods": [
    { "name": "指针保护", "path": "left_stick_mouse.meow", "enabled": true, "mod_struct": {} },
    { "name": "指针保护", "path": "mods/left_stick_mouse.meow", "enabled": true, "mod_struct": {} },
    { "name": "指针保护", "path": "$save_mod_dir/mods/left_stick_mouse.meow", "enabled": true, "mod_struct": {} }
  ]
}
EOF
    echo "[port] 已写入模组配置 $mods_cfg（启用指针保护）"
    # debug_pointer：把模组里的 DEBUG_LOG 打开，日志里就会出现 [pointerguard] 坐标行。
    if [ -f "$GAMEDIR/debug_pointer" ] && [ -f "$save_mod_dir/mods/left_stick_mouse.meow" ]; then
      sed -i 's/^DEBUG_LOG = false;$/DEBUG_LOG = true;/' "$save_mod_dir/mods/left_stick_mouse.meow" 2>/dev/null
    fi
  done
else
  echo "[port] 未找到 $MOD_SRC，跳过指针保护模组"
fi

# 输入模式：强制手柄。
# 这一项对游戏的手柄导航很关键——设成 0（自动）时十字键在菜单里会失效，
# 所以默认写 always_gamepad = 1。想试自动模式（手柄/鼠标混用）就在项目目录放空 auto_input 文件。
if [ -f "$GAMEDIR/auto_input" ]; then
  control_gamepad=0
  echo "[port] 检测到 auto_input，输入模式改为自动"
else
  control_gamepad=1
fi
# 游戏实际用 buffer_load("control.ini") 从 gamedata 根目录读取
for f in "$DATADIR/control.ini" "$DATADIR/assets/control.ini"; do
  cat > "$f" <<EOF
[control]
always_keyboard = 0
always_gamepad = $control_gamepad
EOF
done

# 修正 H700 手柄的 SDL 映射
SDL_H700_FIXUP="1900f6a24b480000df14000000010000,H700 Gamepad,a:b1,b:b0,dpdown:b14,guide:b10,dpleft:b15,leftshoulder:b4,leftstick:b11,lefttrigger:b6,dpright:b16,rightshoulder:b5,rightstick:b12,righttrigger:b7,back:b8,start:b9,dpup:b13,x:b3,y:b2,leftx:a0,lefty:a1,rightx:a3,righty:a4,platform:Linux,"
export SDL_GAMECONTROLLERCONFIG="${sdl_controllerconfig}
${SDL_H700_FIXUP}"
# 这个变量只在当前 shell 里 export，gptokeyb 会继承它；游戏进程那边刻意不传
echo "[port] SDL 手柄映射（仅 gptokeyb 使用）："
echo "$SDL_GAMECONTROLLERCONFIG"

weston_dir=/tmp/weston
weston_runtime="weston_pkg_0.2"
if [ ! -f "$controlfolder/libs/${weston_runtime}.squashfs" ]; then
  if [ ! -f "$controlfolder/harbourmaster" ]; then
    pm_message "This port requires the latest PortMaster to run, please go to https://portmaster.games/ for more info."
    sleep 5
    pm_finish
    exit 1
  fi
  $ESUDO "$controlfolder/harbourmaster" --quiet --no-check runtime_check "${weston_runtime}.squashfs"
fi

$ESUDO mkdir -p "$weston_dir"
if [[ "$PM_CAN_MOUNT" != "N" ]]; then
  $ESUDO umount "$weston_dir" 2>/dev/null || true
fi
$ESUDO mount "$controlfolder/libs/${weston_runtime}.squashfs" "$weston_dir"

# 部分 CFW 上 SDL 使用 ALSA 后端更稳定。
port_env=()
if [[ "$CFW_NAME" = "ROCKNIX" ]] || [[ "$CFW_NAME" = "AmberELEC" ]]; then
  port_env+=(SDL_AUDIODRIVER=alsa)
fi
if [[ "$CFW_NAME" = "ROCKNIX" ]]; then
  port_env+=(rocknix_mode=1)
fi

# 让 gptokeyb 完全接管实体手柄
$ESUDO chmod 666 /dev/uinput
if [[ "$CFW_NAME" = "muOS" ]]; then
  $GPTOKEYB2 "box64" -x -X &
else
  $GPTOKEYB "box64" xbox360 &
fi

# 等 gptokeyb 把虚拟 Xbox 360 手柄创建出来
for _ in 1 2 3 4 5; do
  grep -q "Microsoft X-Box 360 pad" /proc/bus/input/devices && break
  sleep 1
done

# 游戏只认这个虚拟手柄（045e:028e），忽略实体手柄，避免实体和虚拟同时输入。
# 注意：这个 SDL 提示只对 SDL 层有效。游戏的 GameMaker 手柄层是自己扫 /dev/input/event* 的
# 不认这个变量；它是靠「实体手柄没有映射」来忽略它的，
# 所以不把 SDL_GAMECONTROLLERCONFIG 传给游戏进程，否则实体手柄会被当成第二个手柄。
if grep -q "Microsoft X-Box 360 pad" /proc/bus/input/devices; then
  port_env+=(SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0x045e/0x028e)
else
  echo "[port] 未检测到 gptokeyb 的虚拟手柄，保留实体手柄输入"
fi

if command -v swaymsg >/dev/null 2>&1; then
  swaymsg seat - hide_cursor 1000 >/dev/null 2>&1 || true
fi

pm_platform_helper "$GAMEDIR/box64"

cd "$DATADIR" || exit 1
# libsteam_api.so 已被修补为跳过 Steam 重启检查，没有 Steam 也能继续运行。
$ESUDO env "${port_env[@]}" LC_ALL= LC_NUMERIC=C \
  BOX64_LD_LIBRARY_PATH="$GAMEDIR/box64-x86_64-linux-gnu:$DATADIR/assets" \
  "$weston_dir/westonwrap.sh" headless noop kiosk crusty_glx_gl4es \
  XDG_DATA_HOME="$CONFDIR" XDG_CONFIG_HOME="$CONFDIR" \
  "$GAMEDIR/box64" "./$BINARY"

$ESUDO "$weston_dir/westonwrap.sh" cleanup
# 游戏退出后把存档目录的实际状态打进日志。
echo "[port] 存档链接检查：$(ls -ld "$REAL_SAVE" 2>&1)"
echo "[port] 端口 save 目录内容："
ls -a "$NEW_SAVE" 2>&1 | head -30
if [[ "$PM_CAN_MOUNT" != "N" ]]; then
  $ESUDO umount "$weston_dir" 2>/dev/null || true
fi

pm_finish
