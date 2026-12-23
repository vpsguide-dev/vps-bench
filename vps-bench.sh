#!/usr/bin/env bash
# vps-bench.sh — VPS 实测采集套件 v2（模块化）
# 自包含、无第三方脚本；除 /tmp 一个临时文件外全程只读，测完即删
# 输出自动打码本机公网 IP（traceroute 第一跳就是它）
#
# 用法（任选其一）：
#   bash vps-bench.sh            # 基础版：基本信息 + 三网延迟 + 下载测速（约 1 分钟）
#   bash vps-bench.sh basic      # 同上，显式基础版
#   bash vps-bench.sh full       # 完整版：基础版 + 磁盘读写 + 回程路由 + 上传测速 + IP 归属（约 3-5 分钟）
#   bash vps-bench.sh info       # 只看基本信息（秒出）
#   bash vps-bench.sh disk       # 只测磁盘（写+读，各 512MB）
#   bash vps-bench.sh ping       # 只测三网延迟
#   bash vps-bench.sh route      # 只跑回程路由
#   bash vps-bench.sh speed      # 只跑下载测速
#   bash vps-bench.sh net        # 网络全家桶：延迟 + 回程 + 上下行测速 + IP 归属
#
# 结果保存：bash vps-bench.sh full 2>&1 | tee bench-$(hostname)-$(date +%m%d).txt
# 说明：
#   - 延迟探测点显示"不通"= 对方禁 ping，不是机器问题（换探测点再判断）
#   - /tmp 若为内存盘（tmpfs），磁盘模块自动降样本并标注，读测结果参考价值有限
#   - ipinfo 模块查询 ip-api.com（明文 http），只取归属/ISP/ASN 字段，不含本机 IP

set -u
MODE="${1:-basic}"
OUT=$(mktemp)
TESTFILE=/tmp/.bench.dd
trap 'rm -f "$TESTFILE"' EXIT

section(){ echo; echo "======== $1 ========"; }

# ---------- 模块：基本信息 ----------
mod_info(){
  section "基本信息"
  echo "采集时间: $(date '+%Y-%m-%d %H:%M %Z') | 模式: $MODE"
  [ -r /etc/os-release ] && { . /etc/os-release; echo "系统: ${PRETTY_NAME:-未知}"; }
  echo "内核: $(uname -r) ($(uname -m))"
  grep -m1 -E 'model name|Model' /proc/cpuinfo || echo "CPU 型号: 未见（ARM 或精简 /proc）"
  echo "CPU 核数: $(nproc)"
  free -h | awk 'NR<=2{print}'
  df -h / | awk 'NR<=2{print}'
  echo "虚拟化: $(systemd-detect-virt 2>/dev/null || echo 未知)"
  echo "已运行: $(uptime -p 2>/dev/null || uptime)"
  echo "负载: $(uptime | awk -F'load average:' '{print $2}')"
}

# ---------- 模块：磁盘读写 ----------
mod_disk(){
  section "磁盘读写（dd 直写/直读）"
  local cnt=512 fs
  fs=$(df -T /tmp 2>/dev/null | awk 'NR==2{print $2}')
  if [ "$fs" = "tmpfs" ]; then
    cnt=256
    echo "（/tmp 为内存盘 tmpfs，样本降为 256MB，结果仅供参考）"
  fi
  local w r
  w=$(dd if=/dev/zero of="$TESTFILE" bs=1M count=$cnt oflag=direct 2>&1 | tail -1)
  if echo "$w" | grep -q copied; then
    echo "写(direct): $w"
  else
    w=$(dd if=/dev/zero of="$TESTFILE" bs=1M count=$cnt conv=fdatasync 2>&1 | tail -1)
    echo "写(fdatasync 降级，可能受页缓存影响): $w"
  fi
  if [ -f "$TESTFILE" ]; then
    r=$(dd if="$TESTFILE" of=/dev/null bs=1M iflag=direct 2>&1 | tail -1)
    if echo "$r" | grep -q copied; then
      echo "读(direct): $r"
    else
      r=$(dd if="$TESTFILE" of=/dev/null bs=1M 2>&1 | tail -1)
      echo "读(降级，页缓存可能抬高数值): $r"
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
    echo "$name ($ip): ${line:-不通（对方禁 ping 或本机无 ICMP 权限）}"
  done
}

# ---------- 模块：回程路由 ----------
mod_route(){
  section "回程路由（各 20 跳）"
  local t name ip
  if command -v tracepath >/dev/null 2>&1; then
    for t in "北京电信:219.141.136.12" "上海电信:202.96.209.133" "广州移动:120.196.165.24"; do
      name=${t%%:*}; ip=${t##*:}
      echo "--- $name -> $ip ---"
      tracepath -n -m 20 "$ip" 2>/dev/null | head -22
    done
  elif command -v traceroute >/dev/null 2>&1; then
    for t in "北京电信:219.141.136.12" "上海电信:202.96.209.133" "广州移动:120.196.165.24"; do
      name=${t%%:*}; ip=${t##*:}
      echo "--- $name -> $ip ---"
      traceroute -n -m 20 -w 2 "$ip" 2>/dev/null | head -22
    done
  else
    echo "无 tracepath/traceroute。安装：apt install traceroute 或 yum install traceroute"
  fi
}

# ---------- 模块：下载测速 ----------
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
  # 动态解析国内镜像当前的 Debian netinst 文件名（旧 CentOS 7 ISO 已随停服下架）
  local ALIYUN_ISO TX_ISO
  ALIYUN_ISO=$(curl -s -m 10 https://mirrors.aliyun.com/debian-cd/current/amd64/iso-cd/ 2>/dev/null | grep -o 'debian-[0-9.]*-amd64-netinst\.iso' | head -1)
  TX_ISO=$(curl -s -m 10 https://mirrors.cloud.tencent.com/debian-cd/current/amd64/iso-cd/ 2>/dev/null | grep -o 'debian-[0-9.]*-amd64-netinst\.iso' | head -1)
  speed_one "Cloudflare-全球" "https://speed.cloudflare.com/__down?bytes=52428800"
  speed_one "阿里云镜像-杭州" "https://mirrors.aliyun.com/debian-cd/current/amd64/iso-cd/${ALIYUN_ISO:-debian-12.9.0-amd64-netinst.iso}"
  speed_one "腾讯云镜像-国内" "https://mirrors.cloud.tencent.com/debian-cd/current/amd64/iso-cd/${TX_ISO:-debian-12.9.0-amd64-netinst.iso}"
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
  r=$(curl -s -m 10 "http://ip-api.com/json/?lang=zh-CN&fields=status,country,regionName,city,isp,org,as" 2>/dev/null)
  echo "${r:-查询失败（ip-api.com 不可达，不影响其他模块）}"
}

# ---------- 调度（输出统一进临时文件，末尾统一打码）----------
{
case "$MODE" in
  basic)  mod_info; mod_ping; mod_speed ;;
  full)   mod_info; mod_disk; mod_ping; mod_route; mod_speed; mod_upload; mod_ipinfo ;;
  info)   mod_info ;;
  disk)   mod_disk ;;
  ping)   mod_ping ;;
  route)  mod_route ;;
  speed)  mod_speed ;;
  net)    mod_ping; mod_route; mod_speed; mod_upload; mod_ipinfo ;;
  *) echo "未知模式: $MODE"; echo "可用: basic | full | info | disk | ping | route | speed | net"; exit 1 ;;
esac
} > "$OUT" 2>&1

# ---------- 自动打码本机公网 IP ----------
OWN_IP=$(curl -s -m 5 -4 https://api.ip.sb/ip || curl -s -m 5 -4 https://api.ipify.org 2>/dev/null || true)
OWN_IP=$(echo "$OWN_IP" | tr -d '[:space:]')
if [ -n "$OWN_IP" ]; then
  ESC=$(printf '%s' "$OWN_IP" | sed 's/\./\\./g')
  sed "s/${ESC}/[IP已打码]/g" "$OUT"
  echo "（本机公网 IP 已自动打码；如仍有残留请手动处理后发出）"
else
  cat "$OUT"
  echo "⚠️ 自动获取公网 IP 失败，未打码！发出前请手动把本机 IP 和路由第一跳替换掉。"
fi
rm -f "$OUT"
