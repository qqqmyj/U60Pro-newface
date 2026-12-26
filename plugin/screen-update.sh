#!/bin/sh
# U60Pro新面孔 · 屏幕端「一键更新」桥  (v0.3.8.11：分块+断点续传下载)
#
# 为什么需要它：屏幕「关于本机」页最下面的「一键更新屏幕」按钮，是自定义 act
# （act:nfup:go / act:nfup:local）。官方/自编译屏幕程序都不认识这个 act，
# 但它会把点击连同 act 串写进 /tmp/u60pro-devui.log（"tap: click x,y page=... act=..."）。
# 本脚本盯着这份日志，一看到就真去执行更新，再把进度/结果「烙」回 sys.html。
#
# 流程（在线）：
#   1) 拉 latest.json（多源回退）→ 比版本号
#   2) 下载安装包（明文 tar.gz）→ 与清单 sha 比对
#   3) 校验：gzip -t / tar 解包 / 必需文件 / SHA256SUMS
#   4) 调包内 install.sh --update（无授权码，直接安装）
#   5) 重烙页面 → 显示新版本号
#
# 流程（本机）：从 /sdcard/Download 或 /data/local/tmp 里找最新的
#   U60Pro-newface-*.tar.gz / U60Pro新面孔-*.tar.gz，走同一套校验后安装
#
# 用法： sh screen-update.sh start|stop|status|bake|check|online|local
set -u
D=/data/plugins/u60pro-devui
PAGE="$D/ui/subpages/sys.html"
# ── 【低功耗联动】息屏（背光=0）且无任何无线/USB 客户端 ──
# 任一条件读不到 / 命令缺失一律返回「非空闲」(1)，异常时保持原行为。
nf_idle() {
    _nf_b=$(cat /sys/class/leds/led:lcd/brightness 2>/dev/null | tr -dc '0-9')
    case "$_nf_b" in ''|*[!0-9]*) return 1 ;; esac
    [ "$_nf_b" -eq 0 ] || return 1
    _nf_iw=/usr/sbin/iw
    [ -x "$_nf_iw" ] || _nf_iw=$(which iw 2>/dev/null)
    [ -n "$_nf_iw" ] || return 1
    for _nf_w in wlan0 wlan1 wlan2 wlan3; do
        [ -d "/sys/class/net/$_nf_w" ] || continue
        "$_nf_iw" dev "$_nf_w" station dump 2>/dev/null | grep -q '^Station' && return 1
    done
    for _nf_n in rndis0 ecm0; do
        [ "$(cat "/sys/class/net/$_nf_n/carrier" 2>/dev/null)" = "1" ] && return 1
    done
    return 0
}

# ── 【休眠断网】按屏幕「省电 > WiFi 休眠」(devui.conf wifi_sleep_min 分钟) 执行 ──
# 屏幕程序只把这个值存进 devui.conf、从来没人执行；这里补上官方语义：
#   息屏且没有任何 WiFi/USB 客户端持续到设定分钟数 → 关 WiFi 总开关 + 关移动数据；
#   亮屏（背光>0）或 USB 网卡接入 → 立即恢复。
# 状态文件 /data/.nf-wifisleep 记录「哪些是我们关的」：只恢复自己关的，用户手动关的不碰。
# 放 /data 且不在 $D 里面：既扛「休眠中重启/断电」，也躲开 install.sh 更新时整目录切换把它删掉。
# 关闭/打开沿用屏幕程序与后台插件同一套接口：
#   WiFi  : uci wireless.zte_mbb.wifi_onoff(0/1) + uci commit wireless + ubus zwrt_wlan reload
#   数据  : ubus zwrt_data set_wwaniface {"enable":0/1,"source_module":"WEBUI","cid":1}
NFWS_STATE=/data/.nf-wifisleep
NFWS_SINCE=0
nf_sleep_min() {   # 分钟；没写按屏幕程序默认 30；0 = 从不休眠
    _nf_m=$(sed -n 's/^wifi_sleep_min=//p' "$D/devui.conf" 2>/dev/null | head -1 | tr -dc '0-9')
    [ -n "$_nf_m" ] || _nf_m=30
    echo "$_nf_m"
}
nf_wifi_cur() {    # WiFi 总开关当前值（1/0/空），兼容两代 uci 键名
    _nf_c=$(uci -q get wireless.zte_mbb.wifi_onoff 2>/dev/null)
    [ -n "$_nf_c" ] || _nf_c=$(uci -q get zte_mbb.wifi.wifi_onoff 2>/dev/null)
    echo "$_nf_c"
}
nf_wifi_set() {    # $1=1 开 / 0 关；reload 放后台，不挡 1 秒轮询
    if uci -q get wireless.zte_mbb.wifi_onoff >/dev/null 2>&1; then
        uci set wireless.zte_mbb.wifi_onoff=$1 2>/dev/null || return 1
        uci -q get wireless.zte_mbb.wifi_onoff_by_user >/dev/null 2>&1 \
            && uci set wireless.zte_mbb.wifi_onoff_by_user=$1 2>/dev/null
        _nf_cfg=wireless
    elif uci -q get zte_mbb.wifi.wifi_onoff >/dev/null 2>&1; then
        uci set zte_mbb.wifi.wifi_onoff=$1 2>/dev/null || return 1
        _nf_cfg=zte_mbb
    else
        return 1
    fi
    uci commit $_nf_cfg 2>/dev/null
    ( ubus call zwrt_wlan reload '{}' >/dev/null 2>&1 & )
    return 0
}
nf_data_cur() {    # 移动数据开关：1/0；get_wwaniface 读不出字段时按有无默认路由退化判断
    _nf_j=$(ubus -t 3 call zwrt_data get_wwaniface '{"source_module":"WEBUI","cid":1}' 2>/dev/null)
    _nf_d=$(printf '%s' "$_nf_j" | tr -d ' \t\r\n' | grep -o '"enable":[01]' | head -1 | tr -dc '01')
    if [ -z "$_nf_d" ]; then
        if ip route 2>/dev/null | grep -q '^default .*rmnet'; then _nf_d=1; else _nf_d=0; fi
    fi
    echo "$_nf_d"
}
nf_data_set() {    # $1=1 开 / 0 关
    ubus -t 10 call zwrt_data set_wwaniface "{\"enable\":$1,\"source_module\":\"WEBUI\",\"cid\":1}" >/dev/null 2>&1
}
nf_ws_wakecheck() {   # 0=该唤醒（亮屏 / USB 网卡接入）；背光读不到也按唤醒，不能一直睡着
    _nf_b=$(cat /sys/class/leds/led:lcd/brightness 2>/dev/null | tr -dc '0-9')
    case "$_nf_b" in ''|*[!0-9]*) return 0 ;; esac
    [ "$_nf_b" -gt 0 ] && return 0
    for _nf_n in rndis0 ecm0; do
        [ "$(cat /sys/class/net/$_nf_n/carrier 2>/dev/null)" = "1" ] && return 0
    done
    return 1
}
nf_ws_enter() {    # 进休眠：关 WiFi + 关移动数据，记下「哪些是我们关的」
    _nf_w=$(nf_wifi_cur); _nf_wm=0
    if [ "$_nf_w" = "1" ]; then nf_wifi_set 0 && _nf_wm=1; fi
    _nf_d=$(nf_data_cur); _nf_dm=0
    if [ "$_nf_d" = "1" ]; then nf_data_set 0 && _nf_dm=1; fi
    if [ "$_nf_wm" = 1 ] || [ "$_nf_dm" = 1 ]; then
        printf 'NFWS_WIFI=%s\nNFWS_DATA=%s\n' "$_nf_wm" "$_nf_dm" > "$NFWS_STATE" 2>/dev/null
        say "wifi-sleep: enter wifi=$_nf_wm data=$_nf_dm"
    else
        say "wifi-sleep: nothing to switch (wifi=${_nf_w:--} data=${_nf_d:--})"
    fi
    NFWS_SINCE=0
}
nf_ws_wake() {     # 唤醒：只恢复我们关掉的那部分
    _nf_ww=$(sed -n 's/^NFWS_WIFI=//p' "$NFWS_STATE" 2>/dev/null | tr -dc '01')
    _nf_dd=$(sed -n 's/^NFWS_DATA=//p' "$NFWS_STATE" 2>/dev/null | tr -dc '01')
    rm -f "$NFWS_STATE" 2>/dev/null
    [ "${_nf_ww:-0}" = 1 ] && nf_wifi_set 1
    [ "${_nf_dd:-0}" = 1 ] && nf_data_set 1
    NFWS_SINCE=0
    say "wifi-sleep: wake wifi=${_nf_ww:-0} data=${_nf_dd:-0}"
}
nf_ws_boot() {    # 开机/进程重启：上次休眠还没唤醒（断电/重启）就把 WiFi/数据还回去
    if [ -f "$NFWS_STATE" ]; then
        say "wifi-sleep: left-over state found, recover"
        nf_ws_wake
    fi
}
nf_ws_tick() {
    if [ -f "$NFWS_STATE" ]; then
        if nf_ws_wakecheck; then nf_ws_wake; fi
        return 0
    fi
    if [ "${_idle_on:-0}" != 1 ]; then NFWS_SINCE=0; return 0; fi
    _nf_now=$(date +%s)
    # 首次进入空闲记起点；系统时间回拨（NTP 校时）时重记，避免永远等不到
    [ "${NFWS_SINCE:-0}" -gt 0 ] || NFWS_SINCE=$_nf_now
    [ "$NFWS_SINCE" -gt "$_nf_now" ] && NFWS_SINCE=$_nf_now
    _nf_lim=$(nf_sleep_min)
    if [ "$_nf_lim" -gt 0 ] && [ $((_nf_now - NFWS_SINCE)) -ge $((_nf_lim * 60)) ]; then
        nf_ws_enter
    fi
}

LOG=/tmp/u60pro-devui.log
PID=/tmp/u60pro-nfupd.pid
SELF=/tmp/u60pro-nfupd.sh
PLOG=/tmp/u60pro-nfupd.log
ST=/tmp/u60pro-nfupd.state
WORK=/tmp/nfupd
# 更新源（逗号分隔，按顺序回退）。与面板「在线安装 / 更新」同源。
# v0.3.8.16：分发站优先——跨境直连源站常被掐在 0.1MB 不动（实测），
#  当前服务器稳得多；源站 + 路由器本机地址保留作兜底，挂掉也能更新。
# v0.3.8.55 patch: 旧源全部下线，只保留当前服务器。
# 公开源（无需授权码）：GitHub 仓库源码归档 + jsDelivr 版本文件
NF_GH_OWNER_REPO="qqqmyj/U60Pro-newface"
NF_GH_BRANCH="main"
NF_VERSION_URLS="https://fastly.jsdelivr.net/gh/${NF_GH_OWNER_REPO}@${NF_GH_BRANCH}/VERSION https://cdn.jsdelivr.net/gh/${NF_GH_OWNER_REPO}@${NF_GH_BRANCH}/VERSION https://raw.githubusercontent.com/${NF_GH_OWNER_REPO}/${NF_GH_BRANCH}/VERSION"
NF_ARCHIVE_URLS="https://codeload.github.com/${NF_GH_OWNER_REPO}/tar.gz/refs/heads/${NF_GH_BRANCH} https://gh-proxy.com/https://github.com/${NF_GH_OWNER_REPO}/archive/refs/heads/${NF_GH_BRANCH}.tar.gz https://cdn.gh-proxy.com/https://github.com/${NF_GH_OWNER_REPO}/archive/refs/heads/${NF_GH_BRANCH}.tar.gz"
SRC_LIST="${NFUPD_SRC:-http://192.168.0.1:8898}"
NF_PKG_FALLBACK_PASS="${NF_PKG_FALLBACK_PASS:-UaL0xT5X3guUNekWqvRhU7OQ0rVB}"

say() { echo "[$(date '+%F %T')] $*" >> "$PLOG" 2>/dev/null; }

# ── 状态存盘：供页面显示 / 防止重启后丢进度 ─────────────────────────────
st_set() {   # $1=阶段 $2=文案
    printf '%s\n%s\n' "$1" "$2" > "$ST.$$" 2>/dev/null && mv -f "$ST.$$" "$ST" 2>/dev/null
}
st_phase() { sed -n '1p' "$ST" 2>/dev/null; }
st_msg()   { sed -n '2p' "$ST" 2>/dev/null; }
st_busy() {
    case "$(st_phase)" in
        dl|verify|install) return 0 ;;
    esac
    return 1
}

# ── 把状态烙进关于本机页（死文本，屏幕程序不认任何令牌也能显示）──────────
bake() {
    [ -f "$PAGE" ] || return 1
    _msg=$(st_msg); [ -n "${_msg:-}" ] || _msg="点下方按钮检查并更新屏幕程序"
    # 「最新」一栏 = max(远端清单版本, 本机已装版本)。
    # 只显示远端会有个坑：更新服务器上还是旧号（比如 8.4m）时，页面会写「当前 8.5 /
    # 最新 8.4m」，看着像装了个次新版；只显示本机又永远「已是最新」看不出版本推进。
    # 取两者较大值，语义就是「这台设备可用的最新版本」。
    _cur_v=$(cat "$D/VERSION" 2>/dev/null)
    _rmt_v=$(cat /tmp/u60pro-nfupd.remote 2>/dev/null)
    _last="$_cur_v"
    if [ -n "${_rmt_v:-}" ] && ver_newer "$_rmt_v" "${_cur_v:-}"; then _last="$_rmt_v"; fi
    [ -n "${_last:-}" ] || _last="--"
    _tmp="$PAGE.nfupd.$$"
    # 【v0.3.8.53】恢复出厂「二次确认」窗口判定：交给 shell 算，awk 里没有 systime()
    _frarm=0
    if [ -f "$FR_FLAG" ]; then
        _ft=$(cat "$FR_FLAG" 2>/dev/null)
        case "${_ft:-}" in ''|*[!0-9]*) _ft=0 ;; esac
        if [ "$_ft" -gt 0 ] && [ $(( $(date +%s) - _ft )) -le 30 ]; then _frarm=1; fi
    fi
    # 整块重写「NFUPD-BEGIN … NFUPD-END」之间的卡片。
    # 不能用「按行替换内联标记」那套：标记与 HTML 同行时会把该行其余内容吃掉，
    # 真机上实测直接把「最新」行和两个按钮吞掉（页面只剩「当前」）。整块重建最稳。
    awk -v msg="$_msg" -v last="$_last" -v frarm="$_frarm" '
        /<!--NFUPD-BEGIN-->/ {
            inblk=1
            print "  <!--NFUPD-BEGIN-->"
            print "  <div class=\"card abup\" id=\"nfupcard\">"
            print "    <div class=\"k abt\">屏幕更新</div>"
            print "    <div class=\"nfuprow\"><span class=\"k\">当前</span><span class=\"v n\" id=\"nfupnow\">{{ABDEVUI}}</span></div>"
            print "    <div class=\"nfuprow\"><span class=\"k\">最新</span><span class=\"v n\" id=\"nfuplast\">" last "</span></div>"
            print "    <div class=\"nfupmsg\" id=\"nfupmsg\">" msg "</div>"
            print "    <div class=\"nfupbtns\">"
            print "      <a href=\"act:nfup:go\" class=\"bsbtn abupd\" id=\"nfupgo\">一键更新</a>"
            print "      <a href=\"act:nfup:local\" class=\"bsbtn abupd ghost\" id=\"nfuplc\">本机更新</a>"
            print "    </div>"
            print "  </div>"
            next
        }
        /<!--NFUPD-END-->/ {
            inblk=0
            print "  <!--NFUPD-END-->"
            next
        }
        # 【v0.3.8.53】恢复出厂卡片：独立标记块，同样整块重写（保证全页只有一份）。
        # 若正处于「二次确认」窗口就不重写，否则每 20 秒的 bake 会把「再点一次」
        # 的提示冲回默认文案，用户永远点不成。
        /<!--NFFR-BEGIN-->/ {
            inblk=1
            print "  <!--NFFR-BEGIN-->"
            if (frarm != 1) {
                print "  <div class=\"card abfr\" id=\"nffrcard\">"
                print "    <div class=\"k abt\">恢复出厂设置</div>"
                print "    <div class=\"abfrtip\">清除全部设置与已安装的软件，设备将重启。此操作不可撤销，请提前备份。</div>"
                print "    <div class=\"nfupbtns\">"
                print "      <a href=\"act:nfreset:confirm\" class=\"bsbtn abfrc\" id=\"nffrgo\">恢复出厂设置</a>"
                print "    </div>"
                print "    <div class=\"nfupmsg\" id=\"nffrmsg\">点上方按钮进入二次确认</div>"
                print "  </div>"
            }
            next
        }
        /<!--NFFR-END-->/ { inblk=0; print "  <!--NFFR-END-->"; next }
        { if (!inblk) print }
    ' "$PAGE" > "$_tmp" 2>/dev/null
    if [ -s "$_tmp" ]; then
        mv -f "$_tmp" "$PAGE" 2>/dev/null || rm -f "$_tmp"
    else
        rm -f "$_tmp" 2>/dev/null
    fi
}
ver_norm() { printf '%s' "$1" | tr -d ' \r\n\t' | sed 's/^[vV]//'; }
# 远程比本机新吗？（只比数字段，后缀字母忽略；不同则视为不同版本）
ver_newer() {
    _a=$(ver_norm "$1"); _b=$(ver_norm "$2")
    [ -z "$_a" ] && return 1
    [ "$_a" = "$_b" ] && return 1
    _an=$(printf '%s' "$_a" | sed 's/[^0-9.].*$//')
    _bn=$(printf '%s' "$_b" | sed 's/[^0-9.].*$//')
    [ -z "$_an" ] && return 1
    [ -z "$_bn" ] && return 0
    _i=1
    while [ $_i -le 4 ]; do
        _x=$(printf '%s' "$_an" | cut -d. -f$_i); [ -n "$_x" ] || _x=0
        _y=$(printf '%s' "$_bn" | cut -d. -f$_i); [ -n "$_y" ] || _y=0
        [ "$_x" -gt "$_y" ] 2>/dev/null && return 0
        [ "$_x" -lt "$_y" ] 2>/dev/null && return 1
        _i=$((_i+1))
    done
    return 1
}

# JSON 取字段（单行/多行都能取，只认字符串与数字）
jget() {
    tr -d '\n\r' < "$1" 2>/dev/null | sed -n 's/.*"'"$2"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1
}
jgetn() {
    tr -d '\n\r' < "$1" 2>/dev/null | sed -n 's/.*"'"$2"'"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' | head -n1
}

# 无授权码：下载不再需要签名，直接用明文链接。
nf_dl_url() {   # $1=基址 $2=文件名
    printf '%s/%s' "$1" "$2"
}

# ── 安装包解包：明文 .tar.gz 与加密 .nfenc 都支持 ─────────────────────────
# 加密包格式："NFENC1\n" + AES-256-CBC(PBKDF2/HMAC-SHA256,10000 轮) 密文。
# 口令只写在本机已装的 install.sh（NF_PKG_PASS）里，所以包离了这台设备的安装器
# 就打不开；解开后仍是标准 tarball，继续走 gzip/tar/SHA256SUMS 三段校验。
unpack_pkg() {   # $1=包路径 $2=目标目录
    _pk="$1"; _dst="$2"
    rm -rf "$_dst"; mkdir -p "$_dst" || return 1
    if head -c 16 "$_pk" 2>/dev/null | grep -q 'NFENC1'; then
        _pw=""
        for _pf in "$D/install.sh" /data/plugins/u60pro-devui/install.sh; do
            [ -f "$_pf" ] || continue
            _pw=$(sed -n "s/^NF_PKG_PASS='\([^']*\)'.*/\1/p" "$_pf" 2>/dev/null | head -n1)
            [ -n "${_pw:-}" ] && break
        done
        # 【v0.3.8.8 修复】老设备的 install.sh（v0.3.8.8 之前所有版本）里并没有
        # NF_PKG_PASS 这一行，只看本机安装器就会误报「没有口令」而拒绝安装。
        # 这里保留本机口令为首选，再回落到当前发布口令，任一能解开即可。
        _ok=0
        for _try in "${_pw:-}" "${NF_PKG_FALLBACK_PASS:-}"; do
            [ -n "$_try" ] || continue
            # 头部 'NFENC1\n' 占 7 字节，密文从第 8 字节起
            tail -c +8 "$_pk" \
                | openssl enc -d -aes-256-cbc -pbkdf2 -iter 10000 -md sha256 \
                          -pass "pass:$_try" 2>/dev/null \
                | tar -xzf - -C "$_dst" 2>/dev/null && { _ok=1; break; }
            rm -rf "$_dst"; mkdir -p "$_dst"
        done
        [ "$_ok" = 1 ] || { st_set err "加密包无法解开（本机安装器没有口令，或包已损坏）"; return 1; }
    else
        tar -xzf "$_pk" -C "$_dst" 2>/dev/null || return 1
    fi
    _top=$(ls "$_dst" 2>/dev/null | head -n1)
    if [ -n "${_top:-}" ] && [ -d "$_dst/$_top" ] && [ ! -f "$_dst/install.sh" ]; then
        mv "$_dst/$_top"/* "$_dst"/ 2>/dev/null
        rmdir "$_dst/$_top" 2>/dev/null
    fi
    [ -f "$_dst/install.sh" ] && [ -d "$_dst/plugin" ]
}

pkg_check() {   # $1=解包后的目录
    _d="$1"
    [ -f "$_d/install.sh" ] || { st_set err "包不完整（缺 install.sh）"; return 1; }
    [ -d "$_d/plugin" ] || { st_set err "包不完整（缺 plugin/）"; return 1; }
    # 存在性用 -f 就够：tar 包里的执行位不一定带（不同打包工具/网盘下载都可能丢），
    # 判 -x 会把「包明明是好的」误判成坏包（真机踩过，面板同款问题）。
    # v0.3.8.16：屏幕程序改为「可选」。精准增量包按设计不含 plugin/u60pro-devui
    # （装了会让安装器认定二进制不同而触发整装、覆盖 UI），这里若强求存在，
    # 增量包一律被拒成「包不完整（缺屏幕程序）」。是否整装/增量由 install.sh 内部判定。
    if [ ! -f "$_d/plugin/u60pro-devui" ]; then
        # 没有屏幕程序 => 必须是增量包形态：至少有 UI 与面板主体，否则才是真残缺
        if [ ! -d "$_d/plugin/ui" ] && [ ! -d "$_d/plugin/tools" ]; then
            st_set err "包不完整（既无屏幕程序也无 UI/工具目录）"; return 1
        fi
        say "pkg_check: 无屏幕程序（增量包形态），跳过二进制校验"
    fi
    if [ -f "$_d/SHA256SUMS" ]; then
        ( cd "$_d" && sha256sum -c SHA256SUMS >/dev/null 2>&1 ) || {
            st_set err "内容校验失败（SHA256SUMS 不匹配）"; return 1; }
    fi
    return 0
}

# 从下载目录里挑要装的包
#   · 版本高的优先；
#   · 同名版本时取修改时间最新的 —— 以前只比版本号，同版本时按通配符顺序取，
#     会把用户目录里的旧包装进去，表现为「页面反而退回旧版」，真机踩过。
pick_local() {
    _best=""; _bv=""; _bt=0
    for _f in /sdcard/Download/U60Pro-newface-*.tar.gz /sdcard/Download/U60Pro-newface-*.nfenc \
              /sdcard/Download/U60Pro新面孔-*.tar.gz /sdcard/Download/U60Pro新面孔-*.nfenc \
              /data/local/tmp/U60Pro-newface-*.tar.gz /data/local/tmp/U60Pro-newface-*.nfenc \
              /data/local/tmp/U60Pro新面孔-*.tar.gz /data/local/tmp/U60Pro新面孔-*.nfenc; do
        [ -f "$_f" ] || continue
        _v=$(basename "$_f" | sed -n 's/.*-\([vV][0-9][0-9.]*[a-z0-9]*\)\.\(tar\.gz\|nfenc\)$/\1/p')
        [ -n "${_v:-}" ] || continue
        _t=$(stat -c %Y "$_f" 2>/dev/null || echo 0)
        if [ -z "$_bv" ]; then
            _bv="$_v"; _best="$_f"; _bt="$_t"
        elif ver_newer "$_v" "$_bv"; then
            _bv="$_v"; _best="$_f"; _bt="$_t"
        elif [ "$_v" = "$_bv" ] && [ "$_t" -gt "$_bt" ] 2>/dev/null; then
            _bv="$_v"; _best="$_f"; _bt="$_t"
        fi
    done
    [ -n "$_best" ] && printf '%s' "$_best"
}

do_install() {   # $1=解包后的目录
    _d="$1"
    st_set install "正在安装…"
    bake
    say "install from $_d"
    _log=/tmp/nfupd-install.log
    : > "$_log"
    ( cd "$_d" && sh install.sh --update > "$_log" 2>&1 )
    # 结论判定（无授权码版本）：
    #   · install.sh 出 INSTALL-OK       → 完全成功
    #   · INSTALL-WARN 或 WARN: 屏幕程序仍未运行 → 文件已装好，只差屏幕重启
    #   · 其它视为失败
    if grep -q 'INSTALL-OK' "$_log" 2>/dev/null; then
        _nv=$(cat "$D/VERSION" 2>/dev/null)
        st_set ok "已更新到 ${_nv:-新版本}"
        say "install ok -> $_nv"
        return 0
    fi
    if ! grep -q 'FATAL' "$_log" 2>/dev/null && grep -q -e 'INSTALL-WARN' -e 'WARN:' "$_log" 2>/dev/null; then
        _nv=$(cat "$D/VERSION" 2>/dev/null)
        st_set ok "已更新到 ${_nv:-新版本}（屏幕程序需重启后生效）"
        say "install done with WARN -> $_nv"
        return 0
    fi
    _why=$(grep -m1 -e 'FATAL' "$_log" 2>/dev/null | cut -c1-60)
    st_set err "安装失败：${_why:-见设备日志}"
    say "install fail: $_why"
    return 1
}

# ── 分块 + 断点续传下载（v0.3.8.10）─────────────────────────────────────
# 为什么不用整包单连接：联通/电信等移动网络会在跨境明文 HTTP 长连接中途掐断
# （服务器日志实测大量「200 只吐 5MB / 9.8MB 就结束」），设备端表现为下到 92%
# 卡死后 curl rc=28。整包 + 失败从 0 重来，在这种网络下永远下不完。
# 这里改成 512KB 一段的 Range 请求：单段失败重试 8 次，连续失败自动缩块到 32KB，
# 已下部分保留续传（再点一次就是接着下，不是从头来），下完由调用方做 SHA256。
dl_chunked() {   # $1=url $2=out $3=total(可空) $4=文案前缀(可空)
    _u=$1; _o=$2; _t=${3:-0}; _tag=${4:-正在下载}
    case "$_t" in ''|*[!0-9]*) _t=0 ;; esac
    if [ "$_t" -le 0 ]; then
        _h=$(curl -skSLI -m 25 "$_u" 2>/dev/null | tr -d '\r' \
             | awk 'tolower($1)=="content-length:"{print $2}' | tail -1)
        case "$_h" in ''|*[!0-9]*) _h=0 ;; esac
        _t=$_h
    fi
    [ "$_t" -gt 0 ] || return 2
    _seg=524288
    _have=$(stat -c %s "$_o" 2>/dev/null || echo 0)
    case "$_have" in ''|*[!0-9]*) _have=0 ;; esac
    if [ "$_have" -gt "$_t" ]; then rm -f "$_o"; _have=0; fi
    _q=25
    while [ "$_have" -lt "$_t" ]; do
        _end=$((_have + _seg - 1))
        [ "$_end" -ge "$_t" ] && _end=$((_t - 1))
        _want=$((_end - _have + 1))
        _try=0; _ok=0
        while [ "$_try" -lt 8 ]; do
            _try=$((_try + 1))
            rm -f "$_o.part"
            curl -skSL --connect-timeout 10 -m 90 -r "$_have-$_end" \
                 -o "$_o.part" "$_u" 2>/dev/null
            _ps=$(stat -c %s "$_o.part" 2>/dev/null || echo 0)
            case "$_ps" in ''|*[!0-9]*) _ps=0 ;; esac
            if [ "$_ps" = "$_want" ]; then _ok=1; break; fi
            # 服务器忽略 Range 且从 0 开始：直接落整包，交给下面的长度校验
            if [ "$_have" = "0" ] && [ "$_ps" = "$_t" ]; then
                mv -f "$_o.part" "$_o"; _have=$_t; _ok=1; break
            fi
            if [ "$_try" -ge 2 ] && [ "$_seg" -gt 32768 ]; then
                _seg=$((_seg / 2)); [ "$_seg" -lt 32768 ] && _seg=32768
                _end=$((_have + _seg - 1)); [ "$_end" -ge "$_t" ] && _end=$((_t - 1))
                _want=$((_end - _have + 1))
            fi
            if [ "$_try" -gt 3 ]; then sleep 2; else sleep 1; fi
        done
        [ "$_ok" = "1" ] || { rm -f "$_o.part"; return 7; }
        if [ -f "$_o.part" ]; then
            cat "$_o.part" >> "$_o" 2>/dev/null || { rm -f "$_o.part"; return 7; }
            rm -f "$_o.part"
        fi
        _have=$(stat -c %s "$_o" 2>/dev/null || echo 0)
        case "$_have" in ''|*[!0-9]*) _have=0 ;; esac
        # 每过 25% 烙一次进度，屏幕上看得到在动（bake 本身较重，别每段都烙）
        _pct=$((_have * 100 / _t))
        if [ "$_pct" -ge "$_q" ] && [ "$_q" -le 75 ]; then
            st_set dl "$_tag ${_pct}%（$((_have / 1048576)).$(( (_have % 1048576) * 10 / 1048576 ))MB / $((_t / 1048576))MB）"
            bake
            _q=$((_q + 25))
        fi
    done
    return 0
}

online_update() {
    if st_busy; then say "busy"; return 0; fi
    rm -rf "$WORK"; mkdir -p "$WORK" || { st_set err "临时目录不可写"; bake; return 1; }
    st_set dl "正在检查更新…"; bake
    # 1) 取远端版本号（公开源，无需授权）
    # 【多源汇总取最高】各源缓存节奏不同（jsDelivr 的 @main 分支缓存最长 12h），只认第一个
    # 成功的源会在它滞后时误报「已是最新」。这里每个源都查，取版本号最大的那个。
    _rv=""
    for _u in $NF_VERSION_URLS; do
        _v=$(curl -skL --connect-timeout 10 --max-time 25 "$_u?t=$(date +%s)" 2>/dev/null | head -c 64 | tr -d ' \r\n\t')
        case "${_v:-}" in
            v[0-9]*)
                if [ -z "$_rv" ] || ver_newer "$_v" "$_rv"; then _rv="$_v"; fi
                ;;
        esac
    done
    if [ -z "${_rv:-}" ]; then
        st_set err "连不上公开更新源，请检查网络"; bake; return 1
    fi
    printf '%s' "$_rv" > /tmp/u60pro-nfupd.remote 2>/dev/null
    _cur=$(cat "$D/VERSION" 2>/dev/null); [ -n "${_cur:-}" ] || _cur="--"
    if ! ver_newer "$_rv" "$_cur"; then
        st_set ok "已是最新版本（$_cur）"; bake; return 0
    fi
    st_set dl "正在下载 $_rv…"; bake
    rm -f "$WORK/pkg"
    # 2) 从公开归档地址下载（多源回退，分块续传）
    _dlrc=1
    for _u in $NF_ARCHIVE_URLS; do
        rm -f "$WORK/pkg"
        dl_chunked "$_u" "$WORK/pkg" "" "正在下载 $_rv"
        _dlrc=$?
        _sz=$(stat -c %s "$WORK/pkg" 2>/dev/null || echo 0)
        if [ "$_dlrc" = "0" ] && [ "$_sz" -gt 100000 ]; then break; fi
    done
    _sz=$(stat -c %s "$WORK/pkg" 2>/dev/null || echo 0)
    if [ "$_sz" -lt 100000 ]; then
        st_set err "下载失败（已收 ${_sz} 字节），请检查网络后重试"; bake; return 1
    fi
    st_set verify "正在解包…"; bake
    if ! unpack_pkg "$WORK/pkg" "$WORK/stage"; then
        st_set err "安装包无法解开（包损坏或格式不对）"; bake; return 1
    fi
    pkg_check "$WORK/stage" || { bake; return 1; }
    do_install "$WORK/stage"
    _rc=$?
    rm -rf "$WORK"
    bake
    return $_rc
}

local_update() {
    if st_busy; then say "busy"; return 0; fi
    _f=$(pick_local)
    if [ -z "${_f:-}" ]; then
        st_set err "本机下载目录里没有安装包（U60Pro-newface-*.tar.gz）"; bake; return 1
    fi
    say "pick local: $_f size=$(stat -c %s "$_f" 2>/dev/null || echo 0) mtime=$(date -r "$_f" '+%F %T' 2>/dev/null || echo -)"
    st_set verify "正在解包 $(basename "$_f")…"; bake
    rm -rf "$WORK"; mkdir -p "$WORK"
    if ! unpack_pkg "$_f" "$WORK/stage"; then
        st_set err "安装包无法解开（包损坏或格式不对）"; bake; return 1
    fi
    pkg_check "$WORK/stage" || { bake; return 1; }
    do_install "$WORK/stage"
    _rc=$?
    rm -rf "$WORK"
    bake
    return $_rc
}

# ── 恢复出厂设置（v0.3.8.53）────────────────────────────────────────────
# 屏幕程序不认任何自定义 act，点击只会被写进 /tmp/u60pro-devui.log，
# 所以和「一键更新」一样由本脚本监听日志来真正执行。
# 二次确认：第一次点 -> 只把卡片文案换成「再点一次」并记下时间戳；
#           30 秒内再点一次才执行，超时自动撤销。避免误触把设备清了。
FR_FLAG=/tmp/u60pro-nfreset.arm
fr_bake() {   # $1=提示文案 $2=按钮文字
    [ -f "$PAGE" ] || return 1
    _tmp="$PAGE.nffr.$$"
    awk -v msg="$1" -v btn="$2" '
        /id="nffrmsg"/ {
            sub(/>[^<]*</, ">" msg "<")
        }
        /id="nffrgo"/ {
            sub(/>[^<]*</, ">" btn "<")
        }
        { print }
    ' "$PAGE" > "$_tmp" 2>/dev/null
    [ -s "$_tmp" ] && mv -f "$_tmp" "$PAGE" 2>/dev/null || rm -f "$_tmp" 2>/dev/null
}

factory_reset_click() {
    _now=$(date +%s)
    _arm=0
    if [ -f "$FR_FLAG" ]; then
        _t=$(cat "$FR_FLAG" 2>/dev/null)
        case "${_t:-}" in ''|*[!0-9]*) _t=0 ;; esac
        # 30 秒有效窗口
        if [ "$_t" -gt 0 ] && [ $(( _now - _t )) -le 30 ]; then _arm=1; fi
    fi
    if [ "$_arm" != "1" ]; then
        printf '%s' "$_now" > "$FR_FLAG" 2>/dev/null
        fr_bake "⚠ 再点一次确认恢复出厂，30 秒内有效" "确认恢复出厂"
        say "factory: armed"
        return 0
    fi
    rm -f "$FR_FLAG" 2>/dev/null
    say "factory: CONFIRMED, wiping"
    fr_bake "正在清除数据并重启，请勿断电…" "正在恢复…"
    # 先把界面刷出来再动手
    sync
    # 停掉自己的守护，避免清理过程中被它再拉起
    [ -f "$PID" ] && kill "$(cat "$PID" 2>/dev/null)" 2>/dev/null
    # 标准 OpenWrt 恢复出厂：擦除 overlay 并重启
    # -y 免交互；-r 立即重启
    if command -v firstboot >/dev/null 2>&1; then
        ( sleep 2; firstboot -y -r ) >/dev/null 2>&1 &
    else
        ( sleep 2; jffs2reset -y -r ) >/dev/null 2>&1 &
    fi
    return 0
}

# ── 重启至 OpenWrt（原厂系统 → /data/openwrt-custom 的 OpenWrt）──────────────
# 长按电源菜单里的「重启至 OpenWrt」按钮 href=act:owrt:go；屏幕程序只把点击写进
# /tmp/u60pro-devui.log，由本脚本监听到后执行（与 openwrt-Mu5250 的
# `u60-bootctl persistent && reboot` 等价）。没装 OpenWrt 时（找不到 bootctl）只记日志，不动设备。
OWRT_CTL=/data/openwrt-custom/bin/u60-bootctl
OWRT_BASE=/data/openwrt-custom
owrt_switch() {
    if [ ! -x "$OWRT_CTL" ]; then
        say "owrt: $OWRT_CTL not found, skip"
        return 0
    fi
    say "owrt: persistent + reboot"
    if ! "$OWRT_CTL" persistent >> "$PLOG" 2>&1; then
        # 与 native-screen stock_hook.c 的兜底一致：bootctl 异常时直接写状态文件
        rm -f "$OWRT_BASE/DISABLE" "$OWRT_BASE/state/poweroff_charger_once" 2>/dev/null
        mkdir -p "$OWRT_BASE/state" 2>/dev/null
        echo 0 > "$OWRT_BASE/state/boot_fail_count" 2>/dev/null
        echo persistent > "$OWRT_BASE/state/boot_mode" 2>/dev/null
        say "owrt: bootctl failed, wrote state directly"
    fi
    sync
    ( sleep 1; /sbin/reboot 2>/dev/null || reboot 2>/dev/null || /sbin/reboot -f ) >/dev/null 2>&1 &
}

# ── 菜单按钮按需显示 ──────────────────────────────────────────────────────
# 没装 OpenWrt（/data/openwrt-custom/bin/u60-bootctl 不存在/不可执行）时，长按电源菜单
# 里不显示「重启至 OpenWrt」整行，避免点了毫无反应被当成按钮坏了；装了以后自动补回。
# 幂等：文件状态已正确就不写盘，避免屏幕反复刷新。
OWRT_MENU="$D/ui/menu.html"
OWRT_MENU_LINE='    <div class="pwo"><a class="owrt" href="act:owrt:go">重启至 OpenWrt</a></div>'
nf_owrt_menu() {
    [ -f "$OWRT_MENU" ] || return 0
    if [ -x "$OWRT_CTL" ]; then
        grep -q 'act:owrt:go' "$OWRT_MENU" 2>/dev/null && return 0
        # 已装 OpenWrt 但页面没按钮：在 {{QBMENU}} 行前补回（用 index() 避开 awk 正则转义坑）
        awk -v line="$OWRT_MENU_LINE" \
            'index($0,"{{QBMENU}}") && !done { print line; done=1 } { print }' \
            "$OWRT_MENU" > "$OWRT_MENU.nfowrt.$$" 2>/dev/null \
            && mv -f "$OWRT_MENU.nfowrt.$$" "$OWRT_MENU" 2>/dev/null \
            && say "owrt-ui: show button"
    else
        grep -q 'act:owrt:go' "$OWRT_MENU" 2>/dev/null || return 0
        grep -v 'act:owrt:go' "$OWRT_MENU" > "$OWRT_MENU.nfowrt.$$" 2>/dev/null \
            && mv -f "$OWRT_MENU.nfowrt.$$" "$OWRT_MENU" 2>/dev/null \
            && say "owrt-ui: hide button"
    fi
    return 0
}

quick_check() {
    [ -f "$ST" ] || return 0
    _age=$(( $(date +%s) - $(stat -c %Y "$ST" 2>/dev/null || echo 0) ))
    [ "$_age" -lt 600 ] && return 0
    st_busy && return 0
    printf 'idle\n点下方按钮检查并更新屏幕程序\n' > "$ST" 2>/dev/null
}

run() {
    echo $$ > "$PID"
    say "start pid=$$"
    nf_ws_boot
    nf_owrt_menu
    bake
    off=0
    [ -f "$LOG" ] && off=$(wc -c < "$LOG" 2>/dev/null)
    [ -n "${off:-}" ] || off=0
    i=0
    _idle_n=0
    _idle_on=0
    while :; do
        # 【低功耗联动】息屏且无客户端：降到 3 秒轮询（每 3 轮复核一次，避免频繁调 iw）
        if [ "$_idle_n" -le 0 ]; then
            if nf_idle; then _idle_on=1; else _idle_on=0; fi
            _idle_n=3
        fi
        _idle_n=$((_idle_n - 1))
        if [ "$_idle_on" = 1 ]; then sleep 3; else sleep 1; fi
        i=$((i + 1))
        nf_ws_tick     # 【休眠断网】到点关 WiFi/移动数据；亮屏立即恢复
        if [ -f "$LOG" ]; then
            sz=$(wc -c < "$LOG" 2>/dev/null); [ -n "${sz:-}" ] || sz=0
            if [ "$sz" -lt "$off" ]; then off=0; fi
            if [ "$sz" -gt "$off" ]; then
                # 注意两个坑（与 adblock-bridge.sh 同源）：
                #  1) BusyBox grep 不支持 BRE 的 \| 交替，必须多个 -e
                #  2) 日志里是 act=act:nfup:go（act= 前缀 + href 原值）
                # v0.3.8.53：同时匹配 act:nfup:* 与 act:nfreset:*
                hit=$(tail -c +$((off + 1)) "$LOG" 2>/dev/null \
                      | grep -o -e 'act:nfup:[a-z]*' -e 'act:nfreset:[a-z]*' -e 'act:owrt:[a-z]*' | tail -n 1)
                off=$sz
                case "${hit:-}" in
                    act:nfup:go)         say "tap go";    online_update ;;
                    act:nfup:local)      say "tap local"; local_update ;;
                    act:nfreset:confirm) say "tap factory"; factory_reset_click ;;
                    act:owrt:go)         say "tap owrt";   owrt_switch ;;
                    *) : ;;
                esac
            fi
        fi
        # 每 20 秒刷新一次页面状态（下载/安装可能跑很久，让用户看到进度）
        if [ $((i % 20)) -eq 0 ]; then bake; nf_owrt_menu; fi
    done
}

case "${1:-run}" in
    start)
        if [ -f "$PID" ]; then
            p=$(cat "$PID" 2>/dev/null)
            if [ -n "${p:-}" ] && kill -0 "$p" 2>/dev/null; then echo "nfupd 已在运行 (pid=$p)"; exit 0; fi
        fi
        cp -f "$0" "$SELF" 2>/dev/null || SELF="$0"
        nohup sh "$SELF" run >/dev/null 2>&1 </dev/null &
        echo "nfupd started"
        ;;
    stop)
        [ -f "$PID" ] && kill "$(cat "$PID" 2>/dev/null)" 2>/dev/null
        rm -f "$PID" 2>/dev/null
        echo "nfupd stopped"
        ;;
    bake)
        bake && echo "nfupd bake ok" || echo "nfupd bake fail"
        ;;
    check)   quick_check ;;
    # 调试入口：手动走一次在线/本机更新，便于不点屏幕也能验证下载/校验链路
    online)  online_update ;;
    local)   local_update ;;
    status)
        echo "pid=$(cat "$PID" 2>/dev/null || echo -) phase=$(st_phase) msg=$(st_msg)"
        ;;
    *)
        run
        ;;
esac
