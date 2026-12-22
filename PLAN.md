# MoonVHD 选题核实与工程计划

## 2026-12-22 线上复查

逐项运行 moon search "关键词"（默认上限 20）。vhd 仅两个 CodeMirror 模块的 VHDL，vhdx 无结果，virtual hard disk 两个 openseek，virtual disk 六项包括 moonfs、moon-qcow、两个 openseek、moon-lander-config、games。moonvhd 匹配 ClickHouse 驱动 moonchdb。qcow2 与 apfs 分别命中 xlyyyyyy112/moon-qcow 0.1.4 和 mwqcodex/apfsquarry 0.4.0。QCOW2 是另一种磁盘容器，APFS 属于文件系统。建议继续做经典 VHD。检索有索引和关键词局限，不能排除未发布项目，申报前复查。

## 技术依据和许可边界

- [微软概述](https://learn.microsoft.com/en-us/windows/win32/vstor/about-vhd)与[高校托管的格式规范副本](https://stluc.manta.uqcloud.net/comp3301/public/2024/comp3301-vhd-spec.pdf)中 Data Block 和 Mapping 相关段落。独立实现，发布前再核对微软原版及适用条款，不分发规范。
- [QEMU vpc.c](https://github.com/qemu/qemu/blob/master/block/vpc.c) 文件头为 MIT 式许可，不能据此给整个 QEMU 定性。观察其整块位图置一和直接读取数据区行为。qemu-img 只作外部测试工具，不能单独验证位序。
- [libvhdi](https://github.com/libyal/libvhdi/blob/main/README) 自述 LGPL-3.0-or-later，可作第二读取参考。按已有核实记录，Dissect hypervisor 为 AGPLv3。均不移植代码。项目 OSI 许可待选。

## 分阶段验收

1. 当前已实现纯 MoonBit 大端反码校验验证和位图查询。下一步解码 512 字节 conectix footer 与 1024 字节 cxsparse header，校验版本、类型、容量、两份 footer、BAT 范围与物理块重叠。拒绝截断、冲突、异常块大小和父链。仅支持类型 2、3，排除 VHDX、旧式 511 字节尾部和文件系统。
2. 实现随机访问接口与 native 文件适配器。偏移用 Int64，先检查范围再乘加，BAT 项按无符号大端扩展。实测超过 4 GiB 的位置读写。初拟 BAT 上限 16 MiB、块上限 32 MiB、流式缓冲 1 MiB，超限明确报错。暂不承诺 JS/Wasm 文件能力。
3. read_sectors 与 CLI read 从指定 LBA 导出 count 个扇区。fixed 直接定位。dynamic 每块 S 个 512 字节扇区，BAT[LBA/S] 为 0xffffffff 时补零，否则它指向位图起始绝对扇区。块内 i=LBA%S，掩码 128 >> (i%8)，数据扇区为 BAT 项 + ceil(S/4096) + i。跨块重新定位。位为零时返回零，严格检查要求底层对应 512 字节全零，异常报损坏。
4. write_sectors、convert 与 patch。RAW 按扇区对齐，流式往返 fixed/dynamic，默认 2 MiB 块，跳过全零块。修改时重建到同目录新临时文件，未写区域实际读回须为零。先写数据和位图，再完善 BAT、末尾 footer 与头部副本，刷新关闭、重开核验后无覆盖改名。扩块必须将尾部移至新 EOF。注入短写和中断验证源文件不变，不承诺原地更新或断电原子性。
5. 双向互操作。在隔离测试目录生成 16 MiB 零 RAW，在 LBA 0、4095、4096、32767 写不同模式，保留完整空块。分别执行下列命令（第二轮改为 fixed），用库读取每个扇区与源比较。再由库生成两种 VHD，用最后一条命令反解库输出。记录工具版本、CHS 与 current size，容量差异单独判定，不静默截短。

```sh
qemu-img convert -f raw -O vpc -o subformat=dynamic,force_size=on source.raw reference.vhd
qemu-img info -f vpc reference.vhd
qemu-img convert -f vpc -O raw library.vhd decoded.raw
```

另测跨 4095/4096 修改两扇区输出新镜像，反解后逐扇区比对预期副本，原件哈希保持不变。手造部分置位、坏校验、越界 BAT、截尾样本独立测试。本机 PATH 未找到 qemu-img，上述互操作尚未执行。

## 参赛准备

按用户提供章程，先确认一人一项目资格和截止日期。公开 GitHub、连续提交、CI check/build/test、README 安装与三个可复现场景、核心测试、OSI 许可与来源、Mooncakes 发布均为交付检查项。用户人工撰写一页 Markdown 申报书，可围绕转换、扇区提取、修改另存三个场景组织输入、操作和验证证据。支持为 300 元 MoonBit365 Token 额度及 500 元验收奖励。发布与提交申报另行授权。
