# vps-bench

自包含的 VPS 实测采集脚本——无第三方依赖，除 `/tmp` 一个临时文件外全程只读，测完即删，输出自动打码本机公网 IP。

一个 bash 文件拆成模块：磁盘读写、三网延迟、回程路由、上下行测速、IP 归属，按需单独跑或整套跑。

## 用法

```bash
bash vps-bench.sh            # 基础版：基本信息 + 三网延迟 + 下载测速（约 1 分钟）
bash vps-bench.sh full       # 完整版：基础版 + 磁盘读写 + 回程路由 + 上传测速 + IP 归属（约 3-5 分钟）
bash vps-bench.sh info       # 只看基本信息（秒出）
bash vps-bench.sh disk       # 只测磁盘（写+读，各 512MB）
bash vps-bench.sh ping       # 只测三网延迟
bash vps-bench.sh route      # 只跑回程路由
bash vps-bench.sh speed      # 只跑下载测速
bash vps-bench.sh net        # 网络全家桶：延迟 + 回程 + 上下行测速 + IP 归属

# 结果保存
bash vps-bench.sh full 2>&1 | tee bench-$(hostname)-$(date +%m%d).txt
```

## 设计原则

- **只读采集**：唯一的写操作是 /tmp 下一个临时文件，trap 兜底，中断也会清理
- **隐私自动打码**：本机公网 IP 在输出里自动替换为 `[IP已打码]`，tracepath 第一跳一并覆盖，结果直接发帖不用手动遮
- **测速源不失效**：国内镜像源动态解析当前 Debian 版本文件名（旧脚本写死 CentOS 7 ISO，停服下架后测速就挂了）
- **国内视角**：三网（电信/联通/移动）延迟 + 回程路由拆解，电信 163 / 移动 CMI 一眼可辨
- **自适应降级**：/tmp 为内存盘（tmpfs）时自动降样本并标注；tracepath 缺失时回落 traceroute

## 数据解读

- 配套教程：[新机验机指南：10 分钟判断这台 VPS 值不值](https://vpsguide.dev/articles/2026-12-22-benchmark)
- [泽御云三周年庆：4核4G 香港精品 CN2 拼团 388 元/年，本站实测电信 29ms 回程走 CN2](https://vpsguide.dev/articles/2026-12-25-zeyuyun-3rd-anniversary)
- [恒创科技 2027 新年特惠：海外云服务器 ¥315/14个月，1.5 折口径要看懂](https://vpsguide.dev/articles/2026-12-25-henghost-newyear-sale)
- 更多 VPS 内容：[VPS推荐指南](https://vpsguide.dev)

## License

MIT
