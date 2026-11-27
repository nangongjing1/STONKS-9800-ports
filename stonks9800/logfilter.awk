# STONKS-9800 移植：日志精简过滤器
#
# 游戏的 Logger 会把每条消息打印两遍（带时间戳的一遍 + 原样一遍），
# 另外每回合还会 dump 一堆状态变量（delaydays=... / human_list_... / company_* 等，
# 单条就有 400 KB），正常游玩时完全没必要写进 log.txt。
#
# 这个过滤器按行处理标准输入：
#   * 去掉时间戳/等级前缀后比较，连续的重复行只保留第一条（带时间戳的那条）；
#   * 丢掉已知的调试噪音（见下面每条规则）；
#   * 出错、警告、存档、启动/退出等消息原样保留。
#
# 开关（由启动脚本通过 -v 传入，1 = 保留该类噪音）：
#   keep_input=1  保留手柄/evdev 噪音（Re-read Axis、Joystick has ...、GAMEPAD: Enumerating）
#   keep_diag=1   保留游戏内部诊断（[diag]、alarm/event 回合日志、状态变量 dump 之外的过程日志）
#
# 只用 POSIX awk 语法，busybox awk 也能跑。

function strip_prefix(s) {
  sub(/^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9] \[[a-z ]+\]\[[A-Za-z]+\] /, "", s)
  return s
}

function trim(s) {
  sub(/^[ \t]+/, "", s)
  sub(/[\r \t]+$/, "", s)
  return s
}

# 把数字统一成 #，用来判断「同一条消息又打了一遍」。
function shape(s) {
  gsub(/[0-9]+/, "#", s)
  return s
}

BEGIN {
  prev = "\001"
  spam_sound = 0
  spam_glyph = 0
  kept = 0
  dropped = 0
  repeat_total = 0
  repeat_cap = 3
  if (keep_input == "") keep_input = 0
  if (keep_diag == "") keep_diag = 0
}

{
  raw = trim($0)
  body = strip_prefix(raw)
  prefixed = (raw != body) ? 1 : 0

  # 1) 连续重复（Logger 双份打印）
  if (body == prev) {
    dropped++
    next
  }
  prev = body

  # 2) 状态变量 dump：name=value / 数组 / JSON 片段
  if (body ~ /^[A-Za-z_][A-Za-z0-9_]*=/ ||
      body ~ /^\[ \[/ || body ~ /^\[ "/ ||
      body == "[" || body == "]" || body == "{" || body == "}" ||
      body ~ /^"(success|parse_error|error)":/) {
    dropped++
    next
  }

  # 3) 游戏内部诊断（默认丢弃）
  if (keep_diag == 0) {
    if (body ~ /\[diag\]/ ||
        body ~ /^Human generate [0-9]+$/ ||
        body ~ /^alarm [0-9]+, level [0-9]+$/ ||
        body ~ /^event [0-9]+/ ||
        body ~ /^level predictions/ ||
        body ~ /^Start: [0-9]+$/ ||
        body ~ /^[0-9]+: / ||
        body ~ /^global\./ ||
        body ~ /^text_height: / ||
        body == "test window q" ||
        body ~ /^add_message/ ||
        body ~ /^add_log/ ||
        body ~ /^add question type/ ||
        body ~ /^==WINDOW OPEN==/ ||
        body == "Today is no delay action" ||
        body ~ /^\[ \[ /) {
      dropped++
      next
    }
  }

  # 4) 手柄/evdev 噪音（默认丢弃）
  if (keep_input == 0) {
    if (body ~ /^Joystick : Re-read Axis/ ||
        body ~ /^Joystick has / ||
        body ~ /^Values = \{/ ||
        body ~ /^looks like a joystick/ ||
        body ~ /^GAMEPAD: Enumerating/ ||
        body ~ /^Joystick: / ||
        body ~ /^GAMEPAD: Initialising/ ||
        body ~ /^Attempting to set gamepadcount/ ||
        body ~ /^Unable to find mapping for device/ ||
        body ~ /^!!!!!Hmmmm/ ||
        body ~ /^Event SYN_DROPPED/) {
      dropped++
      next
    }
  }

  # 5) 图形后端噪音（每次重建窗口都会整段重打）
  if (body ~ /^GLX_/ ||
      body ~ /GLX Extensions/ ||
      body == "Checking for GLX_EXT_swap_control" ||
      body ~ /^sync = / ||
      body ~ /^Vsync: / ||
      body ~ /^Setting dimensions to / ||
      body ~ /^Attempting to fullscreen app_id=/ ||
      body ~ /^sway\.service/ ||
      body == "Failed, waiting to try again") {
    dropped++
    next
  }

  # 6) 反复出现的无害警告：只保留第一条，最后再汇总条数
  if (body ~ /^Warning! - gml_Script_play_sound/) {
    spam_sound++
    if (spam_sound > 1) {
      dropped++
      next
    }
  }
  if (body ~ /^Failed to load audio_music\.dat$/) {
    spam_glyph++
    if (spam_glyph > 1) {
      dropped++
      next
    }
  }

  # 7) 游戏 Logger 的调试消息：同一种消息（数字归一后相同）最多保留 repeat_cap 条，
  #    剩下的在末尾汇总。像每天每家公司都打一遍的占位通知，几十条会缩成几条。
  if (prefixed && keep_diag == 0) {
    s = shape(body)
    seen[s]++
    if (seen[s] > repeat_cap) {
      dropped++
      repeats[s]++
      repeat_total++
      next
    }
  }

  # 8) 其它空白行
  if (body == "") {
    dropped++
    next
  }

  kept++
  print
  fflush();
}

END {
  if (spam_sound > 1) {
    printf("[log] 另有 %d 条完全相同的 play_sound 警告已省略（放 debug_log 文件可看全部）\n", spam_sound - 1)
  }
  if (spam_glyph > 1) {
    printf("[log] 另有 %d 条 Failed to load audio_music.dat 已省略（放 debug_log 文件可看全部）\n", spam_glyph - 1)
  }
  if (repeat_total > 0) {
    printf("[log] 另有 %d 条重复出现的游戏调试消息已省略（同类最多保留 %d 条，放 debug_diag/debug_log 可看全部）\n",
           repeat_total, repeat_cap)
    shown = 0
    for (k in repeats) {
      if (shown >= 5) break
      # 只列出纯 ASCII 的样例，避免把 UTF-8 字符截断
      if (k ~ /[^ -~]/) continue
      printf("[log]   省略 %d 条：%s\n", repeats[k], substr(k, 1, 78))
      shown++
    }
  }
  printf("[log] 本轮共 %d 行，输出 %d 行，省略 %d 行\n", kept + dropped, kept, dropped)
}
