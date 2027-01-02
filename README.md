# vps-bench

自包含的 VPS 实测采集脚本（当前 **v2.1.0**）——无第三方依赖，除 `/tmp` 一个唯一临时文件外全程只读，测完即删，输出自动打码本机公网 IPv4 / IPv6。

一个 bash 文件拆成 7 个模块：基本信息、磁盘读写、三网延迟、回程路由、下载测速、上传测速、IP 归属，可单独跑、按预设跑，也可**任意组合**一次跑完。

## 用法

```bash
# 先下载再运行（不做 curl | bash）
curl -fsSL https://vpsguide.dev/tools/vps-bench.sh -o vps-bench.sh

# 预设
bash vps-bench.sh            # 基础版 basic：基本信息 + 三网延迟 + 下载测速（约 1 分钟）
bash vps-bench.sh full       # 完整版：全部 7 个模块（约 3-5 分钟）
bash vps-bench.sh net        # 网络专项：延迟 + 回程 + 上下行 + IP 归属（约 1-3 分钟）
bash vps-bench.sh info       # 只看基本信息（秒出）
bash vps-bench.sh disk       # 只测磁盘（写+读，各 512MB）
bash vps-bench.sh ping       # 只测三网延迟
bash vps-bench.sh route      # 只跑回程路由
bash vps-bench.sh speed      # 只跑下载测速

# 任意模块组合（顺序无所谓，自动按执行顺序去重跑一次）
bash vps-bench.sh info ping disk
bash vps-bench.sh basic ipinfo

# 输出 Markdown 表格（贴工单/论坛）
bash vps-bench.sh full --md

# 帮助与版本
bash vps-bench.sh --help
bash vps-bench.sh --version

# 结果保存
bash vps-bench.sh full 2>&1 | tee bench-$(hostname)-$(date +%m%d).txt
```

模块清单：`info` / `disk` / `ping` / `route` / `speed` / `upload` / `ipinfo`。

不想拼参数？用站上的 [验机命令生成器](https://vpsguide.dev/tools/bench) 勾选模块，自动生成一条可复制的命令，支持纯文本与 Markdown 输出。

## 设计原则

- **只读采集**：唯一的写操作是 `/tmp` 下 `mktemp` 生成的临时文件，`trap` 接管 `EXIT INT TERM`，中途 Ctrl-C 也会清理，不残留含 IP 的结果
- **隐私自动打码**：本机公网 IPv4 / IPv6（含网卡全局 IPv6）在输出里自动替换为 `[IP已打码]`，tracepath 第一跳一并覆盖
- **测速源不失效**：国内镜像源动态解析当前 Debian 版本文件名，解析失败直接跳过并提示，不再回退到已下架的旧 ISO
- **国内视角**：三网（电信/联通/移动）延迟 + 回程路由拆解，电信 163 / 移动 CMI 一眼可辨；每路回程探测带 60 秒超时，不会卡死
- **自适应降级**：`/tmp` 为内存盘（tmpfs）时自动降样本并标注；tracepath 缺失时回落 traceroute
- **可自由组合**：7 个模块独立开关，既能跑预设，也能一次只测你关心的几项

## 数据解读

- 配套教程：[新机验机指南：10 分钟判断这台 VPS 值不值](https://vpsguide.dev/articles/2026-12-22-benchmark)
- [验机命令生成器](https://vpsguide.dev/tools/bench) · [VPS 工具箱](https://vpsguide.dev/tools)
- [泽御云三周年庆：4核4G 香港精品 CN2 拼团 388 元/年，本站实测电信 29ms 回程走 CN2](https://vpsguide.dev/articles/2026-12-25-zeyuyun-3rd-anniversary)
- [恒创科技 2027 新年特惠：海外云服务器 ¥315/14个月，1.5 折口径要看懂](https://vpsguide.dev/articles/2026-12-25-henghost-newyear-sale)
- [RAKsmart 2027 新年活动：VPS $3.99/月起、年付 $49.90 起，圣何塞双 ISP 与 CN2 怎么选](https://vpsguide.dev/articles/2026-12-28-raksmart-newyear-vps)
- [免费 VPS 与试用额度怎么选：永久免费层、绑卡门槛与超量计费避坑](https://vpsguide.dev/articles/2026-12-28-free-vps-guide)
- [CloudCone 圣诞优惠与黑五款对比：XMAS26 不是马甲，但纯 SSD 入门款黑五还更便宜](https://vpsguide.dev/articles/2027-01-01-cloudcone-xmas26-vs-bf26)
- [服务商导航使用指南：30 分钟用商家档案挑到合适的 VPS](https://vpsguide.dev/articles/2027-01-01-provider-navigation-guide)
- 更多 VPS 内容：[VPS推荐指南](https://vpsguide.dev)

## License

MIT
