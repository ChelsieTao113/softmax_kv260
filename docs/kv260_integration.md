# KV260 集成说明

## 目标器件与时钟

- 目标器件：`xck26-sfvc784-2LV-c`；
- 建议初始 PL 时钟：200 MHz，对应 5 ns 周期；
- Vivado OOC 顶层：`softmax_axis_kv260`；
- 默认 `MAX_LEN=256`。

KV260 使用 K26 SOM。K26 数据手册给出的器件为 XCK26-SFVC784-2LV-C/I；AMD 的 KV260 平台示例报告商业级板卡器件为 `xck26-sfvc784-2LV-c`，并提供约 100、200 和 400 MHz 的平台时钟。这里选择约 200 MHz 作为第一版目标。

## 数据接口

`softmax_axis_kv260` 把原始 ready/valid 接口封装成两组 16 位 AXI4-Stream：

- `s_axis_*`：接收 bf16 QK score；
- `m_axis_*`：输出 bf16 Softmax 概率；
- `TLAST`：标识一行最后一个元素；
- `aclk`：两侧共用时钟；
- `aresetn`：低有效复位。

建议在 Vivado Block Design 中按以下方式连接：

```text
QK Accelerator / AXI DMA MM2S
          │ 16-bit AXI4-Stream, TLAST=row end
          ▼
 softmax_axis_kv260
          │ 16-bit AXI4-Stream, TLAST=row end
          ▼
AV Accelerator / AXI DMA S2MM
```

若 QK 或 AV 使用 32/64/128 位流接口，应在模块边界增加 Data Width Converter 或在下一版把 Softmax 改为多 lane。不要把 16 位 bf16 数据直接接到宽总线后忽略 `TKEEP` 和元素打包顺序。

## 综合

```powershell
$env:FPGA_PART = 'xck26-sfvc784-2LV-c'
$env:SOFTMAX_TOP = 'softmax_axis_kv260'
$env:SOFTMAX_MAX_LEN = '256'
powershell -ExecutionPolicy Bypass -File scripts\run_vivado_synth.ps1
```

报告写入 `outputs/vivado/`。首先检查 RAM 是否正确推断、两个乘法是否进入 DSP48，以及 200 MHz 下 WNS 是否非负。

## 打包为 Vivado IP

```powershell
powershell -ExecutionPolicy Bypass -File scripts\package_ip_kv260.ps1
```

生成的 IP 仓库位于 `outputs/ip_repo/softmax_axis_kv260_1_0/`。将该目录加入 Vivado 的 IP Repository 后，即可在 Block Design 中连接 AXI DMA、QK 和 AV 模块。

## 仍然不应提前固定的内容

- 数据最终来自 PS 端 DMA，还是直接来自 PL 内的 QK；
- AXI Stream 总线宽度和每拍 bf16 lane 数；
- Attention tile 长度；
- PS/PL 地址映射、DMA 缓冲区和中断；
- KV260 载板版本相关的外设引脚。

这些内容依赖整套 Attention 系统的数据流。Softmax 内核本身不直接连接 PMOD、HDMI、MIPI 等外部管脚，因此不需要板级 PACKAGE_PIN 约束。
