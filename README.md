# Arc TOPLOONG StoragePanel

**拓普龙 4U 24 盘位机箱 — 动态物理盘位映射、自动热插拔 Remap、SES 在位检测、硬盘兼容性刷新及持久化 DSM 面板。**

[English](README.en.md) · [V3.1 安装、验证及回滚](docs/integration-v31.md) · [发行说明](docs/release-v3.1.0.md) · [技术原理](docs/dts-mapping.md)

## V3.2.0-rc1 — ARC 结构化适配器与 M.2 三槽热补丁

实机已确认前置 24 槽、Internal SSD 25 号位和三块 M.2 同时显示。已有 24+1 布局的用户可单独使用 [DSM 热补丁](toploong_m2_v2.py)，按[检查、应用和回滚步骤](docs/integration-v32.md#m2)操作。热补丁固定显示一行三槽，重建面板后可能需要重新应用。

[安装脚本](toploong_integration_v32.sh) · [安装、验证与回滚](docs/integration-v32.md) · [RC1 发行说明](docs/release-v3.2.0-rc1.md)

V3.2.0-rc1 面向 ARC 4.2.16 / Addons 26.12.02，尝试把原来依赖固定上游归档哈希的安装方式改为运行时结构锚点适配：动态读取 disks 与 StoragePanel addon，零 fuzz 应用 24+1 磁盘补丁，动态发现 Arc Control 的带哈希 UI bundle，并在隔离暂存区执行 V3/V3.1 检查后才提交两个 addon。未知结构会停止，不会强行修改。

- `check` 不修改真实 Addons；`apply` 完成暂存、自检、双归档备份和哈希复核后再提交；`restore` 按安装后哈希保护回滚。
- 目标仍是本项目指定的 X99-CH8 / SA6400 / LSI 9207-8i / TOPLOONG 24-bay / LSI 2U24 0500，不是通用 Arc addon。
- **RC1 尚未完成本机 Build Loader、DSM 冷启动及硬件验收。V3.1 仍是最后一个实机验收通过的稳定版本。** 请先阅读完整文档，不要把 RC1 当作已验收的生产升级包。

## V3.1 / v3.1.0 — 2026-11-29 实机验证版本

推荐当前实测环境升级至 [V3.1](toploong_integration_v31.sh)。保留 V3 自动 ADD 保护，仅修正空盘位验证：使用 SES 配置、状态和附加元素信息关联实际物理盘位，并与 SAS endpoint 交叉核对，不再将残留 PHY 协商速率作为空盘位条件。无需 RC1 手工授权，不重放 udev ADD，不修改原生热插拔规则。

- 实测通过：V3 同盘位自动 Remap；V3.1 DSM 在线补丁、3→4 跨盘位 Remap、旧节点清理、DSM 原生 ADD、Disk id 4、udev SATA；现有阵列成员未观察到变化。随后 Arc 持久化安装、Build Loader、DSM 冷启动验收通过：V3.1 自动部署，三份 DTB 哈希一致且与无测试盘的原冷启动基准相同，14 块 SATA 磁盘映射、阵列成员及面板配置保持正常。
- 适用：下列指定硬件、PCIe 路径、enclosure identity 与 Arc/DSM 版本。SES 格式严格校验，旧槽清理仅限 1–15。不是通用 addon。
- 待验收：不同硬盘更换、16–24 号旧槽清理、多盘并发。不要在线拔出使用中的盘；不保证 RAID 修复或通用数据安全。
- 安装：已有 V3 在 DSM 用 `check/apply/restore`（临时热补丁），或在 Arc Config Mode 用 `arc-check/arc-apply/arc-restore`（持久化，需 Build Loader → Boot DSM）。V2/RC1 先升级 V3；V1/原生环境先按历史前置步骤部署 V2。详见[完整安装文档](docs/integration-v31.md)。
- 冻结脚本：commit `b2a716c59b436175a4487204dab7c882b1006e59`，Git blob SHA-1 `82db7e8cf006d340082ccea49d7b436f750e29aa`。

## 历史版本：V3 RC1（已被 V3/V3.1 取代）
[独立升级脚本](toploong_integration_v3rc1.sh) 仅适用于已经安装 Integration V2 且 disks 归档与 V2 安装备份校验值一致的环境。V2 正式版保持不变。

- 默认保留 V2 add-only 策略。DSM 管理员可临时在 `/run/toploong-v3.allow` 中写入授权的物理槽位（每行一个十进制编号），尝试受限的单事件 remap；重启后授权消失。
- 只允许当前 ADD 磁盘及经验证为空的授权旧 HBA 槽位发生变更；拒绝其他在线映射、重复端口、未知拓扑和非 SATA 节点变更。空槽位清理目前仅随需要重建 DTB 的 ADD 事件执行，且只验证了 1–15 号位的 PHY 关系。
- 延续 `flock` 串行更新，保留锁文件 inode，避免排队进程因删除锁文件而分裂互斥锁。锁本身不代表硬件拓扑稳定；仍需候选检查和提交前复核。
- 计划后续支持多 ADD/REMOVE 事件合并、稳定拓扑快照及统一提交；RC1 尚不支持多个已变化槽位的自动批量 remap。DSM 的在线 syno_slot_mapping 行为仍待验证。不得用于生产阵列修复。

Arc Config Mode 中下载脚本，先运行 `sh toploong_integration_v3rc1.sh check`，通过后才可 `sh toploong_integration_v3rc1.sh apply`，然后 Build Loader → Boot DSM。回滚：Arc Config Mode 下运行 `sh toploong_integration_v3rc1.sh restore` 后重新 Build Loader。

安装前备份引导盘与数据；先空出测试槽位并冷启动核对映射与阵列。优先使用健康、无重要数据的备用盘验证，不创建测试存储池。此脚本的 check 仅验证版本、补丁锚点、语法与内置解析测试，不能代替实机验收。

## Integration V2 — 2026-11-27 实机验收通过

![24+1 布局实机截图（早期 V2 面板验证）](docs/storagepanel.webp)

这不是单纯修改存储管理器外观的补丁。Integration V2 将 Arc disks 与 StoragePanel 两个 addon 的定制逻辑整合起来，并在 Arc Control 中增加可选面板。

- 前置 24 个横置盘位（6 行 × 4 列），编号 1–24；内部 SATA SSD 固定为 Disk 25，M.2 区域保留。
- 根据 SAS bay_identifier 和当前 ata_port_no 动态生成 DTS；无需为每次新增磁盘手工维护静态 DTS。
- 热插拔时等待 SAS 属性就绪（最长 15 秒），只允许安全新增映射，不在线改动已有槽位。
- 通过延时 systemd timer 复用 hdddb.service，更新兼容数据库及运行时状态，不关闭 DSM 硬盘兼容性检查。
- Arc Control 新增 TOPLOONG_24_Bay 及预览；选择 1X1 后保存原生配置，重启自动恢复布局。
- 不修改内核、LKM 或 HBA 驱动，不负责初始化磁盘、组装阵列或迁移存储池。

## 实机环境

| 项目 | 配置 |
| --- | --- |
| 机箱 | TOPLOONG 4U 24-bay，SAS expander |
| 主板 / CPU | HUANANZHI X99 CH8 / Xeon E5-2650 v4 |
| HBA | LSI 9207-8i，SAS2308 IT mode |
| Arc | 4.2.11 |
| DSM | SA6400 / epyc7002 / 7.4.1-90080，Linux 5.10.55+ |
| StorageManager | 1.1.0-2018 |
| M.2 | Intel Optane 16 GB |

已验证冷启动 Disk 1、2、5、25；HGST 热插拔通过在线更新和 udev 属性刷新识别为 Disk 6，手动重启 hdddb.service 后状态由未验证变为良好。随后部署 Integration V2，完成 Arc Control 选项和配置保存；项目维护者确认最后一轮重启、1.5 TB 旧盘全自动热插拔及兼容性更新验收成功。最后一轮没有附原始日志，不据此宣称所有 24 个盘位或其他硬件都已测试。

## 历史 V2 下载与安装

**版本及硬件限制：当前是实机验证版本，不是通用 Arc addon。** 安装包严格匹配指定版本的 Arc 源码，且物理映射包含本次测试机器的 PCIe 路径、SAS enclosure identifier 和板载 SATA 端口。其他机器即使机箱相同也可能不同。请先阅读完整[安装及回滚指南](docs/integration-v2.md)，不要绕过哈希或拓扑检查。

历史 V2 安装顺序（V3.1 前置）：
1. 从已验证的静态 DTS 环境部署 [Dynamic Disks V1](toploong_dynamic_install.sh)。
2. 在 Arc Config Mode 部署 [Integration V2](toploong_integration_v2.sh)，它要求 V1 已安装且静态 DTS 已移除。
3. Build Loader → Boot DSM。在 DSM 启用 Arc Control 补丁服务（如果尚未自动启用），选择 TOPLOONG_24_Bay / 1X1 并 Apply。
4. 检查映射、存储池及面板；重启验证，最后使用无重要数据的硬盘测试热插拔。

已有本项目 V1 的用户可直接从第 2 步开始。不要再次安装已成功部署的 V2。Arc/DSM 升级可能覆盖补丁或造成版本校验失败。

## 文件

| 文件 | 用途 |
| --- | --- |
| [toploong_integration_v2.sh](toploong_integration_v2.sh) | 实机验收的集成安装脚本 |
| [toploong_dynamic_install.sh](toploong_dynamic_install.sh) | V1 安装与回滚，V2 的前置版本 |
| [toploong_dynamic_disks.patch](toploong_dynamic_disks.patch) | V1 逻辑差异补丁 |
| [SHA256SUMS](SHA256SUMS) | 发布安装文件校验 |
| [docs/integration-v2.md](docs/integration-v2.md) | 中英文部署、验证、排障和回滚 |
| [toploong_panel_test_v2.py](toploong_panel_test_v2.py) | 早期独立面板验证脚本 |
| [examples/SA6400.dts](examples/SA6400.dts) | 实机静态 DTS 示例（仅用于前置/历史方案） |
| [generate_dts.py](generate_dts.py) | 早期静态 DTS 生成工具，未单独实机验收 |
| [docs/legacy-static-zh.md](docs/legacy-static-zh.md) | 历史静态 DTS 方案说明 |

## 历史 V2 安全边界及致谢

不建议热拔正在使用的磁盘或在线换位。V2 在线更新只允许新增槽位；改变拓扑时应正常关机并检查重启后的映射。启动阶段未知拓扑可能回退到原生编号，不能将其视为定制映射成功。先备份数据和引导盘，不要在阵列恢复期间安装，不要初始化待迁移旧盘。严格版本检查失败时停止操作。

感谢 [Arc Loader](https://github.com/AuxXxilium/arc) / Arc Control 及 AuxXxilium。安装包内含修改后的 Arc MIT 许可脚本，保留原作者版权声明，见 [第三方许可说明](THIRD_PARTY_NOTICES.md)。不分发 DSM 原始 JavaScript 或系统日志。本项目为独立社区项目，并非 Arc 或 Synology 官方组件。
