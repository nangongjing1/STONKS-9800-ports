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
    echo "检测到 hide_cursor，已修补 $BINARY：draw_cursor() 不再绘制鼠标指针"
  fi
elif [ "$cursor_bytes" = "$CURSOR_PATCH_NEW" ]; then
  printf '\125\101\127\101\126\101\125\101\124\123' | dd of="$DATADIR/$BINARY" bs=1 seek=$CURSOR_PATCH_OFFSET conv=notrunc 2>/dev/null
  echo "已还原 draw_cursor()：游戏会显示鼠标指针"
elif [ "$cursor_bytes" != "$CURSOR_PATCH_ORIG" ]; then
  echo "未识别的 $BINARY 版本，跳过鼠标指针补丁（原字节：$cursor_bytes）"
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
      echo "已安装指针保护模组到 $save_mod_dir/mods/"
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
    echo "已写入模组配置 $mods_cfg（启用指针保护）"
  done
else
  echo "未找到 $MOD_SRC，跳过指针保护模组"
fi

# 输入模式：强制手柄。
# 这一项对游戏的手柄导航很关键——设成 0（自动）时十字键在菜单里会失效，
# 所以默认写 always_gamepad = 1。想试自动模式（手柄/鼠标混用）就在端口目录放空 auto_input 文件。
if [ -f "$GAMEDIR/auto_input" ]; then
  control_gamepad=0
  echo "检测到 auto_input，输入模式改为自动"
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

# 修正 H700 手柄的 SDL 映射：系统给的那份把右摇杆写成 a2/a3，
# 但这块手柄的右摇杆实际在 a3/a4（a2/a5 是常驻 -32768 的扳机轴）。。
# 映射错了的话，gptokeyb 转发给虚拟手柄的左摇杆会一直报「推到底」，
# 游戏里的光标就会自己往角落飘。同一个 GUID 后加入的映射会覆盖前面的，所以直接追加。
SDL_H700_FIXUP="1900f6a24b480000df14000000010000,H700 Gamepad,a:b1,b:b0,dpdown:b14,guide:b10,dpleft:b15,leftshoulder:b4,leftstick:b11,lefttrigger:b6,dpright:b16,rightshoulder:b5,rightstick:b12,righttrigger:b7,back:b8,start:b9,dpup:b13,x:b3,y:b2,leftx:a0,lefty:a1,rightx:a3,righty:a4,platform:Linux,"
export SDL_GAMECONTROLLERCONFIG="${sdl_controllerconfig}
${SDL_H700_FIXUP}"
# 记下实际使用的映射，方便对照日志。
echo "SDL 手柄映射："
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
if grep -q "Microsoft X-Box 360 pad" /proc/bus/input/devices; then
  port_env+=(SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0x045e/0x028e)
else
  echo "未检测到 gptokeyb 的虚拟手柄，保留实体手柄输入"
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
