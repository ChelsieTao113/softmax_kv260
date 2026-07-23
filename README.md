# Llama3-8B Attention：FPGA bf16 Softmax 加速器

a project for FPT competition, track B

这是面向 AMD Kria KV260、可在连接 FPGA 板卡前独立验证的 Softmax 子工程。它接收按行流入、已经完成 `1/sqrt(d_k)` 缩放的 bf16 QK score，输出 bf16 Softmax 概率，供 AV 矩阵乘使用。

## 目录

```text
rtl/          可综合 SystemVerilog
model/        位精确 Python 黄金模型与随机回归
tb/           自检 testbench 及测试向量
constraints/  OOC 时钟约束
scripts/      软件回归、RTL 仿真和 Vivado 综合脚本
docs/         接口、架构与上板前检查说明
outputs/      生成的数值与综合报告
```

## 快速验证

运行当前环境中所有可用的上板前检查：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_preboard_checks.ps1
```

运行数值回归并重新生成 RTL 测试向量：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_python_tests.ps1
```

已安装 Icarus Verilog 时运行自检 RTL 仿真：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_iverilog.ps1
```

已安装 Vivado 且加载环境后进行 KV260 K26、200 MHz 的 OOC 综合：

```powershell
$env:FPGA_PART = 'xck26-sfvc784-2LV-c'
$env:SOFTMAX_TOP = 'softmax_axis_kv260'
$env:SOFTMAX_MAX_LEN = '256'
powershell -ExecutionPolicy Bypass -File scripts\run_vivado_synth.ps1
```

综合脚本仅用于模块级资源及时序评估，不包含任何板级引脚约束，也不生成 bitstream。

需要在 Vivado Block Design 中使用时，可运行 `scripts/package_ip_kv260.ps1` 生成带 16 位 AXI4-Stream 接口的自定义 IP。具体连接方式见 `docs/kv260_integration.md`。

## 默认配置

- 数据：bf16 输入/输出；内部 Q8.8 score、Q1.16 指数和概率；
- 行长：运行时 1 到 `MAX_LEN`，默认最大 256；
- 接口：ready/valid 加 `last`；
- 存储：score 与 exponent 复用同一片上 RAM；
- 指数：1/16 间隔范围分解 LUT；
- 归一化：每行一次 33 周期倒数，输出阶段逐拍乘法。

详细约束见 [接口说明](docs/interface.md)、[设计说明](docs/design.md) 和 [上板前检查清单](docs/pre_board_checklist.md)。
