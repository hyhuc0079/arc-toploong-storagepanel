# Integration V3.2.0-rc2 — ARC 结构化适配器

> 状态：Release Candidate。V3.1 仍是最后一个完成实机冷启动验收的稳定版本。V3.2.0-rc2 已完成上游源码结构检查与安装流程设计，尚未完成本机 DSM Build Loader / 冷启动验收。

## 目标与范围

V3.2 将原来依赖固定 ARC Addons 文件哈希的安装方式，改为**运行时读取当前 Addons、按结构锚点适配**。当前源码基线为 ARC 4.2.16 / Addons 26.12.02。

- 不预先写死上游 `disks/all.tgz`、`storagepanel/all.tgz`  的哈希。DSM 端首次生成 24+1 面板仍校验已知 JS 哈希。
- 动态磁盘补丁必须零 fuzz 匹配；关键函数、安装入口和面板注入点必须唯一匹配。
- Arc Control 的带哈希 JS bundle 在 DSM 运行时按文件名及 source map 动态发现。
- 已知结构可自动适配；未知结构、锚点缺失或重复时 fail closed，不尝试猜测式修改。
- V3、V3.1 的磁盘自动 Remap 与 SES 空槽位保护由原有已验证脚本在隔离暂存区执行，随后才生成最终 disks addon。
- 同时处理 disks、StoragePanel 两个 addon，并集成 HDDDB 延迟刷新及 Arc Control 面板入口。

这不是通用 Arc addon。目标硬件仍为 HUANANZHI X99-CH8、SA6400、LSI 9207-8i IT、TOPLOONG 24-bay、LSI 2U24 0500 expander，使用项目已验证的 PCIe 路径和 enclosure identity。

## 安装前提

1. 在 Arc Config Mode 操作，不要在 DSM 运行该安装器。
2. 备份 ARC 引导盘/配置，并确保已有可恢复的引导盘。
3. 移除或确认不存在 `/mnt/p3/users/model.dts`、`/mnt/p3/users/SA6400.dts` 等静态 DTS 覆盖文件。
4. 确保 ARC Config Mode 可用 `curl`、`patch`、`sha256sum`、`tar`、`bash`、`python3` 等工具。依赖脚本也可放在安装器同目录，避免在线下载。
5. 不要在阵列恢复、磁盘初始化或其他存储维护操作期间执行。

## 从 RC1 升级

保留原始 `toploong-integration-backup-v32.latest` 及其指向的目录。安装器核对 RC1 版本、路径、当前归档和备份哈希，再从原始 Addons 重新生成 RC2。无需先恢复 RC1，也无需在 DSM 另跑热补丁。若缺失备份或归档不匹配，停止并检查来源。安装时不要更新 Addons。

## 下载与安装

在 Arc Config Mode 以 root 执行：

```sh
cd /tmp
curl -4 -fL --connect-timeout 10 --max-time 120 \
  https://raw.githubusercontent.com/hyhuc0079/arc-toploong-storagepanel/main/toploong_integration_v32.sh \
  -o toploong_integration_v32.sh

sh /tmp/toploong_integration_v32.sh check
# 只有出现 CHECK OK 才继续
sh /tmp/toploong_integration_v32.sh apply
```

`check` 会将当前两个 addon 解压到临时目录，完成结构锚点、补丁、shell/Python 语法检查，并在隔离的临时 P3 目录中运行 V3 与 V3.1 的 check/apply 自检。它不会修改真实的 Addons 归档。

`apply` 会重新执行完整暂存流程；所有检查通过后，才备份并替换真实的 `disks/all.tgz` 与 `storagepanel/all.tgz`。备份位于：

```
/mnt/p3/toploong-integration-backup-v32-rc2-<addons-version>-<timestamp>/
```

其中包含原始两个归档、原始/新归档 SHA-256、归档路径和安装清单。最新备份目录由 `/mnt/p3/toploong-integration-backup-v32.latest` 指向。

安装成功后回到 ARC 菜单，执行 **Build Loader**，然后 Boot DSM。不要在应用补丁后直接选择 Update Loader 覆盖当前构建。

## DSM 启动验收

V3.2.0-rc2 的静态检查不等于硬件验收。首次启动后至少核对：

```sh
grep -nE '_toploong_v31_parse|_toploong_v31_table|SES and SAS endpoints' /usr/bin/disks.sh
sha256sum /etc/model.dtb /etc.defaults/model.dtb /run/model.dtb
synodisk --enum
cat /proc/mdstat
cat /usr/arc/storagepanel.conf
systemctl status toploong-hdddb-refresh.timer
systemctl status toploong-control-panel.service
```

确认三份 DTB 一致、24+1 盘位映射正确、Disk ID 与更新前一致、现有 md 成员未发生意外变化、面板配置与布局一致（三块 NVMe 从 1X1 扩容时应为 `TOPLOONG_24_Bay-1X3`），并检查 StoragePanel 与 Arc Control UI。完成这些检查之前，不要进行在线换盘或热插拔验收。

<a id="m2"></a>
## RC2 面板行为

- SA6400 检测到 25 个内置槽时优先使用拓普龙布局。显式指定的其他 HDD 布局仍走 Arc 原有流程。
- 启动时比较已保存布局、Arc 自动检测容量和 Linux NVMe 控制器数量。保留足够大的已保存布局，不会因为临时掉盘而自动缩小。新增控制器在下次面板生成时生效。控制器数不保证等同于可用盘数。
- Arc Control 手选正整数布局立即优先，最多 16 槽。不要选 1X0。手选容量不足时下次自动生成会扩容。7 槽等非菜单尺寸可能无法在 Arc Control 中回显。
- 只调整内置 M.2 区域。已识别的拓普龙 JS 和 gzip 分别修改，写入前备份到 `/root/toploong-panel-rc2/`。首次从普通面板生成时仍校验已知版本，未知差异会停止。
- Arc Control 注入服务执行失败时每隔 15 秒重试，180 秒内最多启动 5 次。服务未被触发或套件稍后覆盖文件时仍需手工检查。未自动清理浏览器缓存。

### RC1 旧版在线热补丁记录（RC2 跳过）

2026-12-13 实机记录：DSM 设备列表已识别三块 M.2，面板只显示一槽。应用 [Hotfix V2](../toploong_m2_v2.py) 后，换用另一浏览器观察到 M.2 1、2、3 横向排列，前置 24 槽和 Internal SSD 25 号位仍在。此项仅验证显示，未验证重启持久性、逐盘点击映射或完整阵列状态。

#### 仅适用于仍在使用 RC1 的 24+1 布局

在 DSM 上将脚本放到管理员控制的目录，以 root 在该目录运行。先执行 `python3 toploong_m2_v2.py check`。确认输出包含 `CHECK OK`、预期目标文件及 `native: 1X1` 后再应用。若已是 1X3，跳过应用。

```sh
python3 toploong_m2_v2.py apply
python3 toploong_m2_v2.py check
```

脚本分别检查 JS 和 gzip 解压内容，只改已识别的拓普龙版本中的内置 M.2 列数。实机两份内容相差 155 字节。保留 `/root/toploong-m2-1x3-v2/` 中的原始备份。需要撤销时执行 `python3 toploong_m2_v2.py rollback`，若校验失败请保留备份并检查套件版本。

热补丁固定为 1X3，不改 DTS、磁盘或 Arc 配置。RC1 安装器的拓普龙模式仍限定 1X1，不能在 Arc Control 中提交 1X3。重启、重新生成面板或更新套件后先重新检查，避免覆盖新版文件。

### 下拉列表缺少 TOPLOONG_24_Bay 时

先查看 `cat /usr/arc/storagepanel.conf`。如果配置仍是 `TOPLOONG_24_Bay-1X1`，不要保存界面回退的 TOWER 默认值。以 root 检查 Arc Control 前端，检查成功才恢复选项：

```sh
python3 /usr/bin/toploong-control-panel.py check &&
  python3 /usr/bin/toploong-control-panel.py apply
grep -l TOPLOONG_24_Bay /var/packages/arc-control/target/app/ui/arc-control.*.js
```

此操作只恢复下拉选项和预览图。可用 `python3 /usr/bin/toploong-control-panel.py restore` 单独撤销。若文件已更新而页面仍旧，先用全新浏览器会话复核。在开发者工具 Network 中确认实际响应包含 `TOPLOONG_24_Bay`。启动时未注入的原因尚未确认。

## Arc 归档回滚

归档回滚不会重置 DSM 内的面板配置。如果准备回到 RC1，请先在仍运行 RC2 的 DSM 中使用 Arc Control 选择 TOPLOONG_24_Bay 和 1X1，确认保存成功。RC1 仍可能因自动检测到多个槽而拒绝生成面板。

在 Arc Config Mode、Build Loader 之前执行：

```sh
sh /tmp/toploong_integration_v32.sh restore
```

回滚会先核对当前两个归档与 V3.2 安装后的哈希，再恢复对应备份中的原始归档。若当前归档已被其他更新或手工操作改变，回滚会拒绝执行。从 RC1 升级后首次 restore 回到 RC1，第二次 restore 才回到原始 Addons。全新安装仅需一次。恢复至目标版本后重新 Build Loader，再启动 DSM。

## 兼容策略与限制

- ARC 4.2.16 / Addons 26.12.02 是当前结构检查基线。
- 后续 ARC/Addons 版本只有在所有补丁区块、安装入口和 StoragePanel 注入锚点仍匹配时才会自动适配。
- 新版改变文件结构或锚点时，安装器会停止；需要先更新适配规则，不能绕过检查。
- 项目自有依赖通过 Git blob SHA-1 固定到已验证提交；这与不固定上游 Addons 哈希并不矛盾。
- 当前尚未完成本机 Build Loader、DSM 冷启动、24 盘位、mdstat、HDDDB timer、Arc Control UI 与 PWM 联动验收。V3.1 保持稳定版地位。
