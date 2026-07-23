# KV260 Softmax FPGA 加速器上板前报告

目标板：AMD Kria KV260 Vision AI Starter Kit  
目标器件：`xck26-sfvc784-2LV-c`  
目标 PL 时钟：200 MHz  
默认最大行长：256

## 已完成

- 厂商可综合 bf16 Softmax RTL；
- KV260 16 位 AXI4-Stream 顶层封装；
- K26 器件 OOC 综合与 5 ns 时序约束；
- Vivado 自定义 IP 打包脚本；
- 位精确 Python 黄金模型与随机回归；
- 带反压和 TLAST 检查的 SystemVerilog testbench；
- RTL、KV260 wrapper 与 testbench 的 SystemVerilog 解析/展开检查。

## 数值结果

| 指标 | 结果 |
|---|---:|
| 测试行数 | 1006 |
| 测试元素数 | 132857 |
| 最大绝对误差 | 0.009318282584 |
| 平均绝对误差 | 0.00006609495381 |
| 最大概率行和偏差 | 0.00260925293 |

## 下一项真实 EDA 验证

当前机器未安装 Vivado，因此尚无 K26 的真实 LUT、FF、BRAM、DSP、WNS 和 Fmax 报告。安装带 Kria K26 器件支持的 Vivado 后，运行：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_vivado_synth.ps1
```

综合通过后再运行 `scripts/package_ip_kv260.ps1`，即可把 Softmax 作为 AXI4-Stream IP 加入完整 Attention Block Design。
