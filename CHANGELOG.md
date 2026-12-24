# 变更记录

## [0.3.0](https://mooncakes.io/docs/Ryan-1125/moonvhd) · 2026-12-24

运行 `moon add Ryan-1125/moonvhd@0.3.0` 安装。本版包含 0.2.1 的布局修复，独立安装后的六种动态镜像布局验证全部通过。

- 新增 compare、convert 和 expand，以及对应库 API。覆盖跨格式比较、首次差异定位、直接转换、扩容补零和 QEMU 解包验证。

## 0.2.1 · 源码版

- 修复动态头、BAT、数据块物理顺序受限的问题。独立检查区间边界、对齐和重叠，支持 BAT 先于动态头。
- 增加多扇区 BAT、间隙、非法交叠回归，以及六种布局的 QEMU 对照。

## [0.2.0](https://mooncakes.io/docs/Ryan-1125/moonvhd) · 2026-12-24

已正式发布至 Mooncakes。运行 `moon add Ryan-1125/moonvhd@0.2.0` 安装。独立项目通过两项集成测试，覆盖新增接口与原有跨块读写。

- 新增 info、check、compact 命令和对应的 Disk 方法。支持 JSON 元数据、已分配扇区检查和动态磁盘全零块回收。
- 拒绝指向逻辑容量之外的已分配 BAT 项，位图冲突错误附带 LBA。
- 增加 release 性能基准、QEMU 全分配样本对照及 5 GiB 空镜像压缩回归。

## [0.1.0](https://mooncakes.io/docs/Ryan-1125/moonvhd) · 2026-12-23

首个正式版本已发布到 Mooncakes。运行 `moon add Ryan-1125/moonvhd@0.1.0` 即可安装。新项目安装后通过 native 检查、构建及跨块读写与另存测试。

- 加入 fixed / dynamic 的随机访问读取、RAW 流式写入及扇区替换另存。
- 增加 native CLI，支持中文路径、拒绝覆盖已有文件。
- 增加格式损坏、部分末块、稀疏分配及 64 位偏移测试，提供 Node.js 场景测试与可选 QEMU 双向对照。
- 使用 QEMU 11.2.0 实测双向转换，新增 CHS 扩容、跨工具修改、损坏 footer 和 5 GiB 稀疏镜像回归。
- 新增超过 4 GiB 的真实文件读写及全盘比较、损坏元数据与写入失败回归，原生输出检查流错误标记。
- 采用 Apache-2.0，配置 Ryan-1125/moonvhd 0.1.0 原生发布包和归档检查。
