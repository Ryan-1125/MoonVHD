# MoonVHD 选题核实与工程计划

## 2026-12-22 线上复查

逐项运行 moon search "关键词"（默认上限 20）。vhd 仅两个 CodeMirror 模块的 VHDL，vhdx 无结果，virtual hard disk 两个 openseek，virtual disk 六项包括 moonfs、moon-qcow、两个 openseek、moon-lander-config、games。moonvhd 匹配 ClickHouse 驱动 moonchdb。qcow2 与 apfs 分别命中 [xlyyyyyy112/moon-qcow 0.1.4](https://mooncakes.io/docs/xlyyyyyy112/moon-qcow) 和 [mwqcodex/apfsquarry 0.4.0](https://mooncakes.io/docs/mwqcodex/apfsquarry)。QCOW2 是另一种磁盘容器，APFS 属于文件系统。建议继续做经典 VHD。检索有索引和关键词局限，不能排除未发布项目，申报前复查。

## 技术依据和许可边界

- [微软概述](https://learn.microsoft.com/en-us/windows/win32/vstor/about-vhd)与[高校托管的格式规范副本](https://stluc.manta.uqcloud.net/comp3301/public/2024/comp3301-vhd-spec.pdf)中 Data Block 和 Mapping 相关段落。独立实现，发布前再核对微软原版及适用条款，不分发规范。
- [QEMU vpc.c](https://github.com/qemu/qemu/blob/master/block/vpc.c) 文件头为 MIT 式许可，不能据此给整个 QEMU 定性。观察其整块位图置一和直接读取数据区行为。qemu-img 只作外部测试工具，不能单独验证位序。
- [libvhdi](https://github.com/libyal/libvhdi/blob/main/README) 自述 LGPL-3.0-or-later，可作第二读取参考。按已有核实记录，Dissect hypervisor 为 AGPLv3。均不移植代码。项目 OSI 许可待选。

## 开发与验收记录

| 范围 | 本地证据 | 尚待验证 |
|---|---|---|
| Footer、header、BAT、位图 | 8 项 MoonBit 测试覆盖校验、位序、篡改、偏移、短读和写入失败等 | 更多独立厂商样本 |
| 固定与动态镜像 | 16 MiB 样本，LBA 0、7、8、4095、4096、32767 为非零，QEMU 双向逐字节比对通过 | 其他 QEMU 版本 |
| 提取与另存 | 跨 4095/4096 读取、改写、还原和源文件不变检查通过，拒绝目标已存在、截断及 BAT 重叠 | 中断、磁盘满、Unix 发布路径 |
| 大文件 | 模拟 fixed 数据源和 QEMU 生成的 5 GiB dynamic 镜像，高偏移非零读取通过 | 超过 4 GiB 的真实文件系统 I/O |

### 2026-12-22 Windows 互操作实测

使用 [Windows QEMU 构建](https://qemu.weilnetz.de/w64/2026/qemu-w64-setup-20261218.exe)，安装包 SHA-512 与 [Scoop 清单](https://github.com/ScoopInstaller/Main/blob/master/bucket/qemu.json) 当日记录一致。qemu-img 11.2.0 (v11.2.0-12142-g6a538989ad)。复现命令见 [README](README.md)，样本由 [验证脚本](scripts/verify.mjs) 临时生成。

- 两种格式分别测试 MoonVHD 写入后 QEMU 解包、QEMU 写入后 MoonVHD 解包，以及 QEMU 生成 → MoonVHD 在 LBA 4095 跨块修改 → QEMU 解包。对照完整 RAW 并检查源文件未变化。篡改 QEMU 镜像尾部校验和后，CLI 拒绝解包且无残留输出。
- 末块仅一个有效扇区的样本，force_size=on 时保持 4097 扇区，默认 CHS 模式实测为 4148 扇区。两种读取器均保留原数据，新增 51 扇区全零。回归以工具报告的容量为准，同时限制扩容量并比较全部补零。
- qemu-img 创建 5 GiB 动态镜像，qemu-io 在 LBA 8388608 和 10485759 写入 0xA7 和 0x6D。MoonVHD 验证写入前的零值、写入后的标记、相邻零扇区及越界拒绝。该稀疏文件的物理长度小于 4 GiB。
- Linux CI 已配置相同测试，尚无远程运行记录。

## 参赛及发布前检查

- 所提供指南第 3.2 节写“每位参赛者原则上提交三个参赛项目”。问卷提交次数为另一项约束。MoonVHD 作为第四个开发项目能否同赛期申报待确认。
- 目标为 12 月新生态项目。尚无审核邮件、批准范围、截止时间或仓库快照时间的证据。申报前复查 Mooncakes，核对相关包的最新 API 和维护状态。
- 本地 moonc 0.10.16，低于指南引用的那次群通知中的 1.0.0-rc1。确认当期要求，按适用版本重跑全部测试。
- 由参赛者人工撰写一页 Markdown，结合 README 的三个场景说明输入、操作、预期输出和边界。不要将本文件视作申报书。
- 发布前确定 OSI 许可、模块命名空间及仓库地址，核对公开 GitHub 提交、CI 运行链接、Mooncakes 版本和新项目安装。当前成果仅在本地。
