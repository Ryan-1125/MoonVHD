# MoonVHD

用 MoonBit 读取和生成经典 fixed / dynamic VHD 镜像。可以把镜像接入自己的随机访问存储，也可以通过 CLI 转换 RAW、提取扇区、另存修改后的镜像。无需挂载或启动虚拟机。

## 镜像转换、比较与扩容（0.3.0）

GitHub 源码提供以下命令。先运行下文场景 1 创建 4 MiB 的 demo.vhd。

```sh
moon run cmd --target native -- convert demo.vhd fixed copy.vhd
moon run cmd --target native -- compare demo.vhd copy.vhd
moon run cmd --target native -- expand demo.vhd 16384 larger.vhd
moon run cmd --target native -- compare demo.vhd larger.vhd
```

- **convert** 直接在 fixed 和 dynamic 之间转换。第二个参数指定目标格式，`Disk::convert` 将结果写入独立输出。
- **compare** 按逻辑扇区比较镜像。上例第一次输出 `identical`，第二次输出 `first difference at LBA 8192`。比较成功时退出码为 0，读取或解析失败时为 1。`Disk::first_difference` 返回首个差异 LBA，内容与容量均一致时返回 None。
- **expand** 将虚拟磁盘扩展至指定的总扇区数。上例将 4 MiB 扩到 8 MiB，保留原有扇区及分区表内容，新增区域读回全零。`Disk::expand` 的容量参数使用字节，按 512 字节对齐。

## 动态镜像布局兼容性

读取器从 footer 的 Data Offset 定位动态头，从动态头的 Table Offset 定位块分配表（BAT），再从 BAT 的绝对扇区号定位块位图和数据。BAT 可以位于动态头之前或之后，数据块也可以位于两者之前或之间。各区域可相邻或留有间隙，必须按扇区对齐、位于首尾 footer 之间且互不重叠。校验范围包括 BAT 填充与块位图。另存时重建布局，保留逻辑扇区内容。

在本仓库运行以下命令复现。第二条需要 Node.js 和支持 VPC 的 qemu-img。

```sh
moon test --target native
node scripts/verify.mjs --qemu
```

[单元测试](disk_wbtest.mbt) 覆盖 BAT 位于动态头之前、129 个表项跨两扇区、间隙与非法交叠。[对照测试](scripts/verify.mjs) 将动态头 H、BAT B 和数据区 D 排列为 BHD、BDH、HDB、DBH、DHB、HBD，逐一重算偏移和校验和，分别使用 MoonVHD 与 QEMU 解包并与 16 MiB RAW 逐字节比较。BHD 样本的 BAT、动态头、数据区依次从字节 512、1024、2048 开始，另验证跨块修改与压缩另存。

## 0.2.0 镜像管理

以下命令使用 GitHub 源码版。可先按下文场景 1 生成 demo.vhd。使用库时可直接安装 Mooncakes 0.2.0。

```sh
moon run cmd --target native -- info demo.vhd
moon run cmd --target native -- check demo.vhd
moon run cmd --target native -- compact demo.vhd smaller.vhd
moon run cmd --target native -- check smaller.vhd
```

- **info** 对应 `Disk::info()`，只读元数据并输出 JSON。format 和 uuid 标识类型与镜像，virtual_size、file_size、block_size 分别表示逻辑容量、文件长度和块大小，单位为字节。动态镜像的块分配率为 allocated_blocks / total_blocks。固定镜像的块大小及两个块计数均为 0。
- **check** 对应 `Disk::check()`。打开时验证元数据及 BAT，之后每次读取最多 2 MiB，扫描逻辑范围内已分配的数据，跳过空洞。位图标空但内容非零时报告 LBA。成功打印 OK，失败返回非零退出码。使用 compare 可进一步与基准镜像核对扇区内容。
- **compact** 对应 `Disk::compact(write)`。将动态镜像按 2 MiB 重新分块到独立空输出，跳过全零块，保留逻辑容量并生成新 UUID。库返回输出字节数，CLI 拒绝覆盖已有文件。删除文件后残留的非零数据仍会保留。源块较小或已紧凑时，输出可能等大或更大。

### 性能基准与外部对照

运行 `node scripts/bench.mjs` 构建 native release，模拟 32 MiB 动态镜像中 16 个已分配块有 8 个被覆零的场景。每项预热一次并计时五次，包含进程启动和文件读写，排除编译、造样及最终逐字节验证。

Windows 本地一次实测中位数为 info 32.84 ms、check 53.52 ms、compact 71.74 ms。文件从 33,565,184 字节缩至 16,783,872 字节。结果受机器和缓存影响，CI 只校验数据与空间回收，不设耗时门槛。

运行 `node scripts/verify.mjs --qemu --qemu-io` 可用 QEMU 的 -S 0 生成全分配镜像，交叉核对容量、压缩前后逻辑数据、RAW 还原结果与源文件完整性。16 MiB 样本从 8 块缩到 3 块。

## 从 Mooncakes 安装

[MoonVHD 0.2.0](https://mooncakes.io/docs/Ryan-1125/moonvhd) 已正式发布。灵活布局与新增命令见 GitHub 0.3.0 源码。安装 0.2.0 时，在使用该库的项目根目录运行以下命令。

```sh
moon add Ryan-1125/moonvhd@0.2.0
```

在调用包的 `moon.pkg` 中添加 `import { "Ryan-1125/moonvhd" }`，即可通过 `@moonvhd` 调用[库接口](#库接口)。

运行 `node scripts/registry.mjs` 可在独立临时项目中从 Mooncakes 安装该版本，执行 native 检查、构建和集成测试。0.2.0 发布后两项测试均通过，覆盖 info、check、compact，并分别创建 fixed 和 dynamic 镜像，跨块读取并替换两个扇区，重新打开副本后确认补丁生效，原镜像数据保持不变。

## 从源码运行

准备 MoonBit 工具链、系统 C 编译器和 Node.js 22（生成样本和集成测试）。Windows 本地使用 moon 0.1.20261020、moonc 0.10.16。Linux CI 已使用 moonc 1.0.0-rc2 通过验证。在本仓库根目录运行以下命令。

```sh
moon check --target native
moon build --target native
moon test --target native
node scripts/verify.mjs
```

最后两行应分别报告 fixed 和 dynamic 各验证 32768 个扇区。测试在 _build 下创建独立临时目录并清理。若已安装支持 vpc 和 force_size 的 qemu-img，运行 `node scripts/verify.mjs --qemu`，可额外验证 QEMU 生成的两类镜像，并让 QEMU 反解本库生成及修改后的镜像。Linux CI 还使用 qemu-io 写入大偏移测试数据。QEMU 仅用于对照测试。

### QEMU 互操作回归

工具位于 PATH 时运行 `node scripts/verify.mjs --qemu --qemu-io`。如使用本地便携版，可用 PowerShell 指定可执行文件路径。

```powershell
$env:QEMU_IMG = "_build/qemu/bin/qemu-img.exe"
$env:QEMU_IO = "_build/qemu/bin/qemu-io.exe"
node scripts/verify.mjs --qemu --qemu-io
```

Windows 上使用 QEMU 11.2.0 验证了 fixed 和 dynamic 的双向转换、跨块修改另存、非整块末尾及 5 GiB 稀疏镜像的高位逻辑扇区。测试会核对 qemu-img info 的虚拟容量，并比较实际字节。需要精确保留 RAW 长度时，使用 `qemu-img convert -f raw -O vpc -o subformat=dynamic,force_size=on in.raw out.vhd`。省略 force_size 时，QEMU 可能按 CHS 扩容，解包后会包含末尾补零。

### 真实文件偏移超过 4 GiB 的测试

完成 native 构建后运行 `node scripts/physical.mjs --qemu`。脚本要求 _build 所在文件系统至少有 10 GiB 可用空间，并支持超过 4 GiB 的单文件。脚本逐块写满 RAW，依次生成 fixed 和 dynamic 文件，从 BAT 计算动态数据的实际位置，核对文件尾、跨界读取、高位标记和低位数据，再调用 qemu-img compare 比较整盘。测试结束自动清理临时文件。省略 --qemu 可仅运行本地检查。GitHub Actions 手动触发时包含该项。

常规集成测试还覆盖校验和有效但字段损坏的动态头、越界及重叠 BAT、后段位图与数据不符、已有临时文件和输出冲突。Linux 上额外限制子进程文件大小以触发写入失败。

## 三个可复现场景

以下命令在项目根目录依次运行。先确保没有同名样本，CLI 会拒绝覆盖已有输出。

### 1. 备份 RAW 并还原

生成一个 4 MiB 样本，仅第 4095 号扇区填入 0x41。分别生成两类镜像，将动态镜像还原后与原件逐字节比较。

```sh
node -e "require('fs').writeFileSync('demo.raw',Buffer.alloc(4194304).fill(65,4095*512,4096*512),{flag:'wx'})"
moon run cmd --target native -- fixed demo.raw demo-fixed.vhd
moon run cmd --target native -- dynamic demo.raw demo.vhd
moon run cmd --target native -- raw demo.vhd restored.raw
node -e "const f=require('fs');require('assert')(f.readFileSync('restored.raw').equals(f.readFileSync('demo.raw')))"
```

固定镜像为 4194816 字节。动态镜像跳过全零的第二块，大小为 2100224 字节。

### 2. 提取跨块扇区

从零起算的 LBA 4095 开始读取两扇区。输出共 1024 字节，前半为 0x41，后半为零。

```sh
moon run cmd --target native -- read demo.vhd 4095 2 pair.raw
node -e "require('assert')(require('fs').readFileSync('pair.raw').equals(Buffer.alloc(1024).fill(65,0,512)))"
```

### 3. 将提取结果写到新位置并另存

把上述两扇区复制到 LBA 4096 开始的位置，重新读取并核对。原始 demo.vhd 保持不变。

```sh
moon run cmd --target native -- patch demo.vhd 4096 pair.raw changed.vhd
moon run cmd --target native -- read changed.vhd 4096 2 copied.raw
node -e "const f=require('fs');require('assert')(f.readFileSync('copied.raw').equals(f.readFileSync('pair.raw')))"
```

## 库接口

从内存镜像读取一个逻辑扇区时，底层回调参数为字节偏移和字节数。

```moonbit
fn sector(image : Bytes, lba : Int64) -> Bytes raise {
  let disk = @moonvhd.open_disk(image.length().to_int64(), (pos, n) => {
    let p = pos.to_int()
    image[p:p+n].to_owned()
  })
  disk.read_sectors(lba, 1)
}
```

- `open_disk` 检查元数据、BAT 范围和物理块重叠。读取回调须返回恰好指定长度，且源在使用期间不可变化。文件后端请保持 Int64 偏移。
- `create_disk` 接收 RAW 字节长度、格式、读取及写入回调。写入回调须支持随机定位，每次完整写入或抛错。
- `Disk::write_sectors` 重建同类型镜像并生成新 UUID。两种写入接口均要求独立空输出，返回物理长度，失败后丢弃输出。详见[公开接口](pkg.generated.mbti)和[测试](disk_wbtest.mbt)。

## 数据格式与操作参数

- 非空、512 字节对齐，容量上限 2 TiB 减 512 字节。单次库读取 1 至 4096 扇区。CLI 分批导出，patch 输入最多 16 MiB。稀疏镜像展开时请预留完整逻辑容量。
- 动态块大小为 512 字节至 32 MiB 的二次幂，写出固定使用 2 MiB。BAT 最多 16 MiB，偏移排序另需内存。要求首尾 footer 一致，读取遇到位图标空但存在非零数据时返回错误。
- 镜像修改采用独立输出，按逻辑扇区生成新布局和 UUID，保留源文件。
- 格式逻辑由 MoonBit 实现。native CLI 的 [C 适配层](cmd/files.c) 负责文件操作和失败退出。请使用可信本地目录。临时文件名为目标名追加 .moonvhd.tmp，刷新并检查长度和 VHD 元数据后关闭发布。Unix 需要硬链接支持。意外中断后请先核对临时文件再重试。

[调研、参考范围与验证状态](PLAN.md) · [变更记录](CHANGELOG.md) · [Apache-2.0 许可证](LICENSE)
