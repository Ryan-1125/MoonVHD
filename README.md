# MoonVHD

经典 VHD 库原型。local/moonvhd 是临时模块名。当前仅提供 checksum_valid 与 sector_present，校验和通过不能证明结构有效。使用 MoonBit 工具链（本地 moon 0.1.20261020）在仓库根目录运行以下命令复现测试。

```sh
moon check --target native
moon build --target native
moon test --target native
```

[调研与验收计划](PLAN.md)
