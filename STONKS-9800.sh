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
> "$GAMEDIR/log.txt" && exec > >(tee "$GAMEDIR/log.txt") 2>&1

# 本移植只提供兼容层，游戏文件由玩家自己提供。
if [ ! -f "$DATADIR/$BINARY" ] || [ ! -f "$DATADIR/assets/game.unx" ]; then
  pm_message "Copy the Linux version of STONKS-9800 into ports/stonks9800/gamedata/ and launch again."
  sleep 5
  pm_finish
  exit 1
fi

mkdir -p "$CONFDIR"
$ESUDO chmod +x "$GAMEDIR/box64" "$DATADIR/$BINARY"

# Valve 的 SteamAPI_RestartAppIfNecessary() 在没有 Steam 时会返回 true，Steamworks 扩展收到后会直接结束游戏。这里把该函数补丁成 return false（xor eax,eax; ret），首次运行或重新下载游戏文件后会自动重打。
STEAM_LIB="$DATADIR/assets/libsteam_api.so"
STEAM_PATCH_OFFSET=174016  # 0x2a7c0，SteamAPI_RestartAppIfNecessary 的函数入口
if [ -f "$STEAM_LIB" ]; then
  steam_bytes=$(dd if="$STEAM_LIB" bs=1 skip=$STEAM_PATCH_OFFSET count=3 2>/dev/null | od -An -tx1 | tr -d ' \n')
  if [ "$steam_bytes" = "415741" ]; then
    [ -f "$STEAM_LIB.orig" ] || cp "$STEAM_LIB" "$STEAM_LIB.orig"
    printf '\061\300\303' | dd of="$STEAM_LIB" bs=1 seek=$STEAM_PATCH_OFFSET conv=notrunc 2>/dev/null
    steam_bytes=$(dd if="$STEAM_LIB" bs=1 skip=$STEAM_PATCH_OFFSET count=3 2>/dev/null | od -An -tx1 | tr -d ' \n')
    if [ "$steam_bytes" = "31c0c3" ]; then
      echo "已修补 libsteam_api.so：SteamAPI_RestartAppIfNecessary -> false"
    else
      pm_message "Failed to patch libsteam_api.so. Are the game files read-only?"
    fi
  elif [ "$steam_bytes" != "31c0c3" ]; then
    pm_message "Unknown libsteam_api.so build; cannot skip the Steam restart check."
  fi
fi

rm -f "$DATADIR/steam_appid.txt"

# 游戏自己用 GML 脚本 draw_cursor() 绘制鼠标指针，45 个界面对象都会在绘制末尾调用它。
# 手柄模式下这个指针会跟着方向键乱冒、挡住界面，而系统层的游标设置对它无效。
# 这里把 draw_cursor 的函数入口改成「xor eax,eax; ret」，让它直接返回、不再画指针。
# 手柄导航的高亮由另外的代码绘制，不受影响。函数序言是 55 41 57 41 56 41 55 41 54 53，
# 校验通过才打补丁，已打过则跳过；游戏文件重新下载后会自动重打。
# 在目录放一个空的 keep_cursor 文件即可每次都还原成原版、显示指针。
CURSOR_PATCH_OFFSET=6980512  # 0x6a83a0，gml_Script_draw_cursor 的函数入口
CURSOR_PATCH_ORIG=55415741564155415453
CURSOR_PATCH_NEW=31c0c390909090909090
cursor_bytes=$(head -c $((CURSOR_PATCH_OFFSET + 10)) "$DATADIR/$BINARY" | tail -c 10 | od -An -tx1 | tr -d ' \n')
if [ -f "$GAMEDIR/keep_cursor" ]; then
  if [ "$cursor_bytes" = "$CURSOR_PATCH_NEW" ]; then
    printf '\125\101\127\101\126\101\125\101\124\123' | dd of="$DATADIR/$BINARY" bs=1 seek=$CURSOR_PATCH_OFFSET conv=notrunc 2>/dev/null
    echo "检测到 keep_cursor，已还原 draw_cursor()，游戏会显示鼠标指针"
  fi
elif [ "$cursor_bytes" = "$CURSOR_PATCH_ORIG" ]; then
  printf '\061\300\303\220\220\220\220\220\220\220' | dd of="$DATADIR/$BINARY" bs=1 seek=$CURSOR_PATCH_OFFSET conv=notrunc 2>/dev/null
  echo "已修补 $BINARY：draw_cursor() 不再绘制鼠标指针"
elif [ "$cursor_bytes" != "$CURSOR_PATCH_NEW" ]; then
  echo "未识别的 $BINARY 版本，跳过鼠标指针补丁（原字节：$cursor_bytes）"
fi

# 每次启动都强制游戏使用手柄模式。
# 游戏实际用 buffer_load("control.ini") 从 gamedata 根目录读取（日志里的
# "Failed to open file: .../gamedata/control.ini" 就是之前只写了 assets/ 导致的），
# 所以两个位置都写一份。
for f in "$DATADIR/control.ini" "$DATADIR/assets/control.ini"; do
  cat > "$f" <<'EOF'
[control]
always_keyboard = 0
always_gamepad = 1
EOF
done

export SDL_GAMECONTROLLERCONFIG="$sdl_controllerconfig"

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
# rocknix_mode 也要通过 env 传进去：sudo 会清理掉 shell 里 export 的变量。
port_env=()
if [[ "$CFW_NAME" = "ROCKNIX" ]] || [[ "$CFW_NAME" = "AmberELEC" ]]; then
  port_env+=(SDL_AUDIODRIVER=alsa)
fi
if [[ "$CFW_NAME" = "ROCKNIX" ]]; then
  port_env+=(rocknix_mode=1)
fi

# 让 gptokeyb 完全接管实体手柄：它创建虚拟 Xbox 360 手柄给游戏用，
# 同时独占处理 Select+Start 退出。这里监听实际进程 box64，
# 因为 killall/pidof 匹配的是进程名，而不是 ./STONKS_9800 这个参数。
$ESUDO chmod 666 /dev/uinput
if [[ "$CFW_NAME" = "muOS" ]]; then
  $GPTOKEYB2 "box64" -x -X &
else
  $GPTOKEYB "box64" xbox360 &
fi

# 等 gptokeyb 把虚拟 Xbox 360 手柄创建出来（最多等 5 秒）。
for _ in 1 2 3 4 5; do
  grep -q "Microsoft X-Box 360 pad" /proc/bus/input/devices && break
  sleep 1
done

# 游戏只认这个虚拟手柄（045e:028e），忽略实体手柄，避免实体和虚拟同时输入。
if grep -q "Microsoft X-Box 360 pad" /proc/bus/input/devices; then
  port_env+=(SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0x045e/0x028e)
else
  echo "未检测到 gptokeyb 的虚拟手柄，保留实体手柄输入"
fi

# ROCKNIX 用 sway：1 秒没有鼠标移动就隐藏系统指针。
# 这不会影响游戏自己画的手柄光标；如果系统没有 swaymsg 就跳过。
if command -v swaymsg >/dev/null 2>&1; then
  swaymsg seat - hide_cursor 1000 >/dev/null 2>&1 || true
fi

pm_platform_helper "$GAMEDIR/box64"

cd "$DATADIR" || exit 1
# libsteam_api.so 已被补丁为跳过 Steam 重启检查，没有 Steam 也能继续运行。
$ESUDO env "${port_env[@]}" LC_ALL= LC_NUMERIC=C \
  BOX64_LD_LIBRARY_PATH="$GAMEDIR/box64-x86_64-linux-gnu:$DATADIR/assets" \
  "$weston_dir/westonwrap.sh" headless noop kiosk crusty_glx_gl4es \
  XDG_DATA_HOME="$CONFDIR" XDG_CONFIG_HOME="$CONFDIR" \
  "$GAMEDIR/box64" "./$BINARY"

$ESUDO "$weston_dir/westonwrap.sh" cleanup
if [[ "$PM_CAN_MOUNT" != "N" ]]; then
  $ESUDO umount "$weston_dir" 2>/dev/null || true
fi

pm_finish
