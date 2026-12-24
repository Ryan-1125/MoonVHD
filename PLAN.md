# MoonVHD 选题核实与工程计划

## 2026-12-22 线上复查

逐项运行 moon search "关键词"（默认上限 20）。vhd 仅两个 CodeMirror 模块的 VHDL，vhdx 无结果，virtual hard disk 两个 openseek，virtual disk 六项包括 moonfs、moon-qcow、两个 openseek、moon-lander-config、games。moonvhd 匹配 ClickHouse 驱动 moonchdb。qcow2 与 apfs 分别命中 [xlyyyyyy112/moon-qcow 0.1.4](https://mooncakes.io/docs/xlyyyyyy112/moon-qcow) 和 [mwqcodex/apfsquarry 0.4.0](https://mooncakes.io/docs/mwqcodex/apfsquarry)。QCOW2 是另一种磁盘容器，APFS 属于文件系统。建议继续做经典 VHD。检索有索引和关键词局限，不能排除未发布项目，申报前复查。

## 技术依据和许可边界

- [微软概述](https://learn.microsoft.com/en-us/windows/win32/vstor/about-vhd)与[高校托管的格式规范副本](https://stluc.manta.uqcloud.net/comp3301/public/2024/comp3301-vhd-spec.pdf)中 Data Block 和 Mapping 相关段落。独立实现，不分发规范。
- [QEMU vpc.c](https://github.com/qemu/qemu/blob/master/block/vpc.c) 文件头为 MIT 式许可，不能据此给整个 QEMU 定性。观察其整块位图置一和直接读取数据区行为。qemu-img 只作外部测试工具，不能单独验证位序。
- [libvhdi](https://github.com/libyal/libvhdi/blob/main/README) 自述 LGPL-3.0-or-later，可作第二读取参考。按已有核实记录，[Dissect hypervisor](https://github.com/fox-it/dissect.hypervisor) 为 AGPLv3，仅作选型调研。均不移植代码。MoonVHD 原创代码采用 [Apache-2.0](LICENSE)。

## 开发与验收记录

| 范围 | 验证证据 | 尚待验证 |
|---|---|---|
| Footer、header、BAT、位图 | 10 项 MoonBit 测试覆盖校验、位序、篡改、偏移、短读和写入失败等 | 更多独立厂商样本 |
| 固定与动态镜像 | 16 MiB 样本，LBA 0、7、8、4095、4096、32767 为非零，QEMU 双向逐字节比对通过 | 其他 QEMU 版本 |
| 提取与另存 | 跨 4095/4096 读取、改写、还原和源文件不变检查通过，拒绝目标已存在、截断及 BAT 重叠 | 进程中断、实际磁盘满 |
| 大文件 | Windows 和 Linux 均完成超过 4 GiB 的真实文件读写与全盘比较 | 不同文件系统的兼容性 |

### 2026-12-22 Windows 互操作实测

使用 [Windows QEMU 构建](https://qemu.weilnetz.de/w64/2026/qemu-w64-setup-20261218.exe)，安装包 SHA-512 与 [Scoop 清单](https://github.com/ScoopInstaller/Main/blob/master/bucket/qemu.json) 当日记录一致。qemu-img 11.2.0 (v11.2.0-12142-g6a538989ad)。复现命令见 [README](README.md)，样本由 [验证脚本](scripts/verify.mjs) 临时生成。

- 两种格式分别测试 MoonVHD 写入后 QEMU 解包、QEMU 写入后 MoonVHD 解包，以及 QEMU 生成 → MoonVHD 在 LBA 4095 跨块修改 → QEMU 解包。对照完整 RAW 并检查源文件未变化。篡改 QEMU 镜像尾部校验和后，CLI 拒绝解包且无残留输出。
- 末块仅一个有效扇区的样本，force_size=on 时保持 4097 扇区，默认 CHS 模式实测为 4148 扇区。两种读取器均保留原数据，新增 51 扇区全零。回归以工具报告的容量为准，同时限制扩容量并比较全部补零。
- qemu-img 创建 5 GiB 动态镜像，qemu-io 在 LBA 8388608 和 10485759 写入 0xA7 和 0x6D。MoonVHD 验证写入前的零值、写入后的标记、相邻零扇区及越界拒绝。该稀疏文件的物理长度小于 4 GiB。
- [Linux CI 手动验证](https://github.com/Ryan-1125/MoonVHD/actions/runs/51240249553) 使用 moonc 1.0.0-rc2 和 QEMU 10.2.1，通过检查、构建、10 项测试、双向互操作及超过 4 GiB 的真实文件读写。

### Windows 真实大文件验证

[大文件测试](scripts/physical.mjs) 逐块写入 4 GiB + 2 MiB + 1536 字节 RAW。fixed 文件为 4297066496 字节，高位标记在偏移 4297064960。dynamic 文件为 4300221952 字节，高位标记在偏移 4298124800。两类镜像均通过跨界读取、末尾数据、低位数据及 QEMU 11.2.0 全盘比较。动态镜像创建的七个写入阶段分别注入短写错误，验证立即停止。导出至 14 MiB 后遇到位图损坏时，验证临时输出被清理。

### Mooncakes 0.3.0 发布验证

[Ryan-1125/moonvhd 0.3.0](https://mooncakes.io/docs/Ryan-1125/moonvhd) 的安装命令为 `moon add Ryan-1125/moonvhd@0.3.0`。运行 `node scripts/registry.mjs`，在仓库外创建新项目并安装指定版本。测试按 BHD、BDH、HDB、DBH、DHB、HBD 排列动态头 H、块分配表 B 和数据区 D，每份样本均包含两个已分配扇区和一个稀疏扇区。对每种排列检查数据、转换为固定镜像、比较逻辑内容，再扩容并核对首个差异扇区和补零结果。

2026-12-24 发布后，Windows 独立项目实际下载 0.3.0，native 检查和构建成功，三项集成测试全部通过。六种布局均逐项通过，含 BAT 在动态头之前的 BHD、BDH、DBH。扩容测试的首个差异为 LBA 3，新增扇区全部为零。

### Mooncakes 0.2.0 发布验证

[Ryan-1125/moonvhd 0.2.0](https://mooncakes.io/docs/Ryan-1125/moonvhd) 的安装命令为 `moon add Ryan-1125/moonvhd@0.2.0`。运行 [独立项目测试](scripts/registry.mjs) 可验证跨块读写、镜像信息、损坏检测和全零块回收。[源码 CI](https://github.com/Ryan-1125/MoonVHD/actions/runs/51390843107) 已通过 13 项测试、QEMU 互操作、性能基准和大文件验证。

2026-12-24 正式发布后，新项目从 Mooncakes 下载 0.2.0，native 检查、构建与两项集成测试通过。info 报告一个已分配块，compact 将全零动态镜像从 2,100,224 字节缩至 2,560 字节，逻辑容量和全部 4,096 个扇区保持一致。check 接受有效镜像并拒绝位图标空但含非零数据的扇区。

### Mooncakes 0.1.0 发布验证

2026-12-23，[Ryan-1125/moonvhd 0.1.0](https://mooncakes.io/docs/Ryan-1125/moonvhd) 正式发布。注册表检索命中该版本，[发布前 CI](https://github.com/Ryan-1125/MoonVHD/actions/runs/51345391873) 已通过归档检查。

当时在系统临时目录创建项目，运行 `moon add Ryan-1125/moonvhd@0.1.0`，确认依赖来自注册表，下载包的模块名、版本和 Apache-2.0 许可证与发布配置一致。native 检查、构建及 1 项集成测试全部通过。

测试对 fixed 和 dynamic 各创建一个 4,097 扇区的镜像。连续读取 LBA 4095 和 4096，分别核对 0x11 和 0x22，再用 0x4D 覆盖两个扇区并另存。重新打开副本后，两个扇区均为 0x4D，原镜像仍保留原值。

## 参赛验收检查

- [README](README.md) 提供源码运行方法、三个 CLI 实例和库调用示例。核心格式逻辑由 MoonBit 实现，C 适配层处理本地文件操作。
- [GitHub Actions](https://github.com/Ryan-1125/MoonVHD/actions/workflows/ci.yml) 每次推送检查源码、构建、测试、QEMU 双向转换和压缩包内容。手动运行还验证真实大文件和 Mooncakes 已发布版本。

- 所提供指南第 3.2 节写“每位参赛者原则上提交三个参赛项目”。问卷提交次数为另一项约束。MoonVHD 作为第四个开发项目能否同赛期申报待确认。
- 目标为 12 月新生态项目。尚无审核邮件、批准范围、截止时间或仓库快照时间的证据。申报前复查 Mooncakes，核对相关包的最新 API 和维护状态。
- Linux CI 的编译器满足指南所引通知的 1.0.0-rc1 下限。Windows 本地为 0.10.16，交付以 CI 记录为据。
- 由参赛者人工撰写一页 Markdown，结合 README 的三个场景说明输入、操作、预期输出和边界。不要将本文件视作申报书。
- [公开仓库](https://github.com/Ryan-1125/MoonVHD) 保留开发历史。验收前按赛事通知核对快照时间和对应的公开提交。
