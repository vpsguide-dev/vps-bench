#!/usr/bin/env bash
# vps-bench.sh — VPS 实测采集套件 v2.1（模块化）
# 自包含、无第三方脚本；除 /tmp 一个临时文件外全程只读，测完即删
# 输出自动打码本机公网 IPv4 / IPv6（traceroute 第一跳就是它）
#
# 用法：
#   bash vps-bench.sh                       # 基础版：基本信息 + 三网延迟 + 下载测速（约 1 分钟）
#   bash vps-bench.sh --help                # 查看全部用法
#   bash vps-bench.sh --version             # 查看版本
#
# 预设模式（任选其一）：
#   basic   基本信息 + 三网延迟 + 下载测速（默认，约 1 分钟）
#   full    基础版 + 磁盘读写 + 回程路由 + 上传测速 + IP 归属（约 3-5 分钟）
#   info    只看系统、内核、CPU、内存、虚拟化类型（秒出）
#   disk    只测磁盘（写+读，各 512MB）
#   ping    只测三网延迟
#   route   只跑回程路由
#   speed   只跑下载测速
#   net     网络全家桶：延迟 + 回程 + 上下行 + IP 归属
#
# 自由组合模块（可任意搭配，也可与预设混用）：
#   bash vps-bench.sh info ping disk
#   bash vps-bench.sh basic ipinfo
#   模块名：info | disk | ping | route | speed | upload | ipinfo
#
# 输出格式：
#   --md    以 Markdown 表格输出，方便直接贴工单或论坛
#   bash vps-bench.sh --md full
#
# 结果保存：bash vps-bench.sh full 2>&1 | tee bench-$(hostname)-$(date +%m%d).txt
# 说明：
#   - 延迟探测点显示"不通"= 对方禁 ping，不是机器问题（换探测点再判断）
#   - /tmp 若为内存盘（tmpfs），磁盘模块自动降样本并标注，读测结果参考价值有限
#   - ipinfo 模块查询 ip-api.com（明文 http），只取归属/ISP/ASN 字段，不含本机 IP

set -u
VERSION="2.1.0"
MD=0
PRESETS="basic|full|info|disk|ping|route|speed|net"
MODULES="info|disk|ping|route|speed|upload|ipinfo"
ORDER="info disk ping route speed upload ipinfo"

usage(){
  cat <<EOF
vps-bench.sh v${VERSION} — VPS 实测采集套件（自包含、只读、自动打码本机 IP）

用法:
  bash vps-bench.sh [预设|模块...] [--md] [--help] [--version]

预设（不选则默认 basic）:
  basic  基本信息 + 三网延迟 + 下载测速（约 1 分钟）
  full   基本信息 + 磁盘 + 三网延迟 + 回程路由 + 下载/上传测速 + IP 归属（约 3-5 分钟）
  net    三网延迟 + 回程路由 + 下载/上传测速 + IP 归属（约 1-3 分钟）
  info   仅基本信息（秒出）
  disk   仅磁盘读写（几十秒）
  ping   仅三网延迟（几秒到半分钟）
  route  仅回程路由（半分钟左右）
  speed  仅下载测速（半分钟到 1 分钟）

模块（可自由组合，也可与预设混用）:
  ${ORDER}

选项:
  --md      输出 Markdown 表格（贴工单/论坛更方便）
  -h, --help    显示本帮助
  -V, --version 显示版本号

示例:
  bash vps-bench.sh
  bash vps-bench.sh full --md
  bash vps-bench.sh info ping disk
  bash vps-bench.sh basic ipinfo
  bash vps-bench.sh full 2>&1 | tee bench-\$(hostname)-\$(date +%m%d).txt
EOF
}

# ---------- 参数解析 ----------
SELECTED=""
MODE_LABEL=""
for arg in "$@"; do
  case "$arg" in
    -h|--help)    usage; exit 0 ;;
    -V|--version) echo "vps-bench.sh v${VERSION}"; exit 0 ;;
    --md)         MD=1 ;;
    basic)        SELECTED="$SELECTED info ping speed"; MODE_LABEL="basic" ;;
    full)         SELECTED="$SELECTED info disk ping route speed upload ipinfo"; MODE_LABEL="full" ;;
    net)          SELECTED="$SELECTED ping route speed upload ipinfo"; MODE_LABEL="net" ;;
    info|disk|ping|route|speed|upload|ipinfo)
                  SELECTED="$SELECTED $arg"
                  [ -z "$MODE_LABEL" ] && MODE_LABEL="$arg" ;;
    *) echo "未知参数: $arg" >&2; echo "运行 bash vps-bench.sh --help 查看用法" >&2; exit 1 ;;
  esac
done
if [ -z "$SELECTED" ]; then
  SELECTED=" info ping speed"
  MODE_LABEL="basic"
fi
# 按固定顺序执行、去重；组合时把模式名标为各模块之和
RUN_LIST=""
for m in $ORDER; do
  case " $SELECTED " in
    *" $m "*) RUN_LIST="$RUN_LIST $m" ;;
  esac
done
MODULE_COUNT=$(echo "$RUN_LIST" | wc -w | tr -d ' ')
if [ "$MODULE_COUNT" -gt 1 ]; then
  MODE_LABEL=$(echo "${RUN_LIST# }" | tr ' ' '+')
fi
RUN_MODE="$MODE_LABEL"

OUT=$(mktemp)
TESTFILE=$(mktemp /tmp/.bench.dd.XXXXXX)
rm -f "$TESTFILE"
trap 'rm -f "$TESTFILE" "$OUT"' EXIT INT TERM

MD_HEADER=0
section(){
  if [ "$MD" = "1" ]; then
    echo; echo "## $1"; echo
    MD_HEADER=0
  else
    echo; echo "======== $1 ========"
  fi
}
kv(){
  if [ "$MD" = "1" ]; then
    if [ "$MD_HEADER" = "0" ]; then
      echo "| 项目 | 结果 |"
      echo "| --- | --- |"
      MD_HEADER=1
    fi
    echo "| $1 | $2 |"
  else
    printf '%s: %s\n' "$1" "${2//<br>/$'\n'}"
  fi
}
raw_block(){
  if [ "$MD" = "1" ]; then
    echo '```text'
    cat
    echo '```'
  else
    cat
  fi
}

# ---------- 模块：基本信息 ----------
mod_info(){
  section "基本信息"
  kv "采集时间" "$(date '+%Y-%m-%d %H:%M %Z')"
  kv "模式" "$RUN_MODE"
  kv "脚本版本" "$VERSION"
  [ -r /etc/os-release ] && { . /etc/os-release; kv "系统" "${PRETTY_NAME:-未知}"; }
  kv "内核" "$(uname -r) ($(uname -m))"
  kv "CPU 型号" "$(grep -m1 -E 'model name|Model' /proc/cpuinfo || echo '未见（ARM 或精简 /proc）')"
  kv "CPU 核数" "$(nproc 2>/dev/null || echo '未知')"
  kv "内存" "$(command -v free >/dev/null 2>&1 && free -h | awk 'NR<=2{printf "%s%s", $0, (NR==1?"<br>":"")}' || echo '未知')"
  kv "磁盘" "$(command -v df >/dev/null 2>&1 && df -h / | awk 'NR<=2{printf "%s%s", $0, (NR==1?"<br>":"")}' || echo '未知')"
  kv "虚拟化" "$(systemd-detect-virt 2>/dev/null || echo '未知')"
  if command -v uptime >/dev/null 2>&1; then
    kv "已运行" "$(uptime -p 2>/dev/null || uptime)"
    kv "负载" "$(uptime | awk -F'load average:' '{print $2}')"
  else
    kv "已运行" "未知（系统无 uptime 命令）"
  fi
}

# ---------- 模块：磁盘读写 ----------
mod_disk(){
  section "磁盘读写（dd 直写/直读）"
  local cnt=512 fs
  fs=$(df -T /tmp 2>/dev/null | awk 'NR==2{print $2}')
  if [ "$fs" = "tmpfs" ]; then
    cnt=256
    kv "提示" "/tmp 为内存盘 tmpfs，样本降为 256MB，结果仅供参考"
  fi
  local w r
  w=$(dd if=/dev/zero of="$TESTFILE" bs=1M count=$cnt oflag=direct 2>&1 | tail -1)
  if echo "$w" | grep -q copied; then
    kv "写(direct)" "$w"
  else
    w=$(dd if=/dev/zero of="$TESTFILE" bs=1M count=$cnt conv=fdatasync 2>&1 | tail -1)
    kv "写(fdatasync 降级，可能受页缓存影响)" "$w"
  fi
  if [ -f "$TESTFILE" ]; then
    r=$(dd if="$TESTFILE" of=/dev/null bs=1M iflag=direct 2>&1 | tail -1)
    if echo "$r" | grep -q copied; then
      kv "读(direct)" "$r"
    else
      r=$(dd if="$TESTFILE" of=/dev/null bs=1M 2>&1 | tail -1)
      kv "读(降级，页缓存可能抬高数值)" "$r"
    fi
  fi
}

# ---------- 模块：三网延迟 ----------
mod_ping(){
  section "三网延迟（ping 各 4 包取平均）"
  local t name ip line
  for t in "北京电信:219.141.136.12" "上海电信:202.96.209.133" "广州电信:113.108.209.1" \
           "北京联通:202.106.50.1" "广州移动:120.196.165.24"; do
    name=${t%%:*}; ip=${t##*:}
    line=$(ping -c 4 -W 2 -q "$ip" 2>/dev/null | tail -1)
    kv "$name ($ip)" "${line:-不通（对方禁 ping 或本机无 ICMP 权限）}"
  done
}

# ---------- 模块：回程路由 ----------
run_trace(){
  if command -v timeout >/dev/null 2>&1; then
    timeout 60 "$@" 2>/dev/null | head -22
  else
    "$@" 2>/dev/null | head -22
  fi
}
mod_route(){
  section "回程路由（各 20 跳，每路 60 秒超时）"
  local t name ip
  if command -v tracepath >/dev/null 2>&1; then
    for t in "北京电信:219.141.136.12" "上海电信:202.96.209.133" "广州移动:120.196.165.24"; do
      name=${t%%:*}; ip=${t##*:}
      echo "--- $name -> $ip ---" | raw_block
      run_trace tracepath -n -m 20 "$ip" | raw_block
    done
  elif command -v traceroute >/dev/null 2>&1; then
    for t in "北京电信:219.141.136.12" "上海电信:202.96.209.133" "广州移动:120.196.165.24"; do
      name=${t%%:*}; ip=${t##*:}
      echo "--- $name -> $ip ---" | raw_block
      run_trace traceroute -n -m 20 -w 2 "$ip" | raw_block
    done
  else
    kv "提示" "无 tracepath/traceroute。安装：apt install traceroute 或 yum install traceroute"
  fi
}

# ---------- 模块：下载测速 ----------
pick_iso(){
  curl -s -m 10 "$1" 2>/dev/null \
    | grep -oE 'debian-[0-9][0-9.]*-amd64-netinst\.iso' \
    | sort | tail -1
}
speed_one(){
  local sp
  sp=$(curl -sL --max-time 25 -r 0-52428799 -o /dev/null -w '%{speed_download}' "$2" 2>/dev/null)
  if [ -n "$sp" ]; then
    awk -v v="$sp" -v n="$1" 'BEGIN{ if (v+0>0) printf "%s: %.1f MB/s（%.0f Mbps）\n", n, v/1048576, v*8/1000000; else print n": 失败/源不可达" }'
  else
    echo "$1: 失败/源不可达"
  fi
}
mod_speed(){
  section "下载测速（50MB 样本，25 秒封顶）"
  # 动态解析国内镜像当前的 Debian netinst 文件名；解析不到则跳过该源，不回退到已下架版本
  local ALIYUN_ISO TX_ISO
  ALIYUN_ISO=$(pick_iso "https://mirrors.aliyun.com/debian-cd/current/amd64/iso-cd/")
  TX_ISO=$(pick_iso "https://mirrors.cloud.tencent.com/debian-cd/current/amd64/iso-cd/")
  kv "Cloudflare-全球" "$(speed_one "Cloudflare-全球" "https://speed.cloudflare.com/__down?bytes=52428800")"
  if [ -n "$ALIYUN_ISO" ]; then
    kv "阿里云镜像-杭州" "$(speed_one "阿里云镜像-杭州" "https://mirrors.aliyun.com/debian-cd/current/amd64/iso-cd/${ALIYUN_ISO}")"
  else
    kv "阿里云镜像-杭州" "失败/目录文件名解析不到，已跳过（不代表机器网络差）"
  fi
  if [ -n "$TX_ISO" ]; then
    kv "腾讯云镜像-国内" "$(speed_one "腾讯云镜像-国内" "https://mirrors.cloud.tencent.com/debian-cd/current/amd64/iso-cd/${TX_ISO}")"
  else
    kv "腾讯云镜像-国内" "失败/目录文件名解析不到，已跳过（不代表机器网络差）"
  fi
}

# ---------- 模块：上传测速 ----------
mod_upload(){
  section "上传测速（25MB 样本，25 秒封顶）"
  local up
  up=$(dd if=/dev/zero bs=1M count=25 2>/dev/null | curl -s --max-time 25 -o /dev/null -w '%{speed_upload}' --data-binary @- "https://speed.cloudflare.com/__up" 2>/dev/null)
  if [ -n "$up" ]; then
    awk -v v="$up" 'BEGIN{ if (v+0>0) printf "Cloudflare-全球: %.1f MB/s（%.0f Mbps）\n", v/1048576, v*8/1000000; else print "上传测速失败（部分网络禁大 POST，可忽略）" }'
  else
    echo "上传测速失败（部分网络禁大 POST，可忽略）"
  fi
}

# ---------- 模块：IP 归属 ----------
mod_ipinfo(){
  section "IP 归属 / ISP / ASN（字段不含本机 IP）"
  local r
  r=$(curl -s -m 10 "https://ip-api.com/json/?lang=zh-CN&fields=status,country,regionName,city,isp,org,as" 2>/dev/null)
  echo "${r:-查询失败（ip-api.com 不可达，不影响其他模块）}" | raw_block
}

# ---------- 打码：收集本机公网 IPv4 / IPv6 ----------
collect_own_ips(){
  local ip4 ip6
  ip4=$(curl -s -m 5 -4 https://api.ip.sb/ip 2>/dev/null || curl -s -m 5 -4 https://api.ipify.org 2>/dev/null || true)
  ip6=$(curl -s -m 5 -6 https://api.ip.sb/ip 2>/dev/null || true)
  if command -v ip >/dev/null 2>&1; then
    ip6="$ip6 $(ip -6 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1)"
  fi
  OWN_IPS="$(echo "$ip4 $ip6" | tr ' ' '\n' | grep -E '^[0-9a-fA-F.:]+$' | sort -u | tr '\n' ' ')"
}

# ---------- 调度（输出统一进临时文件，末尾统一打码）----------
{
for m in $RUN_LIST; do
  case "$m" in
    info)   mod_info ;;
    disk)   mod_disk ;;
    ping)   mod_ping ;;
    route)  mod_route ;;
    speed)  mod_speed ;;
    upload) mod_upload ;;
    ipinfo) mod_ipinfo ;;
  esac
done
} > "$OUT" 2>&1

collect_own_ips
if [ -n "$OWN_IPS" ]; then
  SED_EXPR=""
  for ip in $OWN_IPS; do
    esc=$(printf '%s' "$ip" | sed 's/[.[\*^$()+?{|\\]/\\&/g')
    SED_EXPR="${SED_EXPR}s|${esc}|[IP已打码]|g;"
  done
  sed "$SED_EXPR" "$OUT"
  if [ "$MD" = "1" ]; then
    echo
    echo "> 本机公网 IP 已自动打码；如仍有残留请手动处理后发出"
  else
    echo "（本机公网 IP 已自动打码；如仍有残留请手动处理后发出）"
  fi
else
  cat "$OUT"
  echo "⚠️ 自动获取公网 IP 失败，未打码！发出前请手动把本机 IP 和路由第一跳替换掉。"
fi
