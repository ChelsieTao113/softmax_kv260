# 连接 FPGA 板卡之前的检查清单

## 已完成

- [x] 明确定义 bf16 输入输出及 ready/valid/last 协议
- [x] 使用减行最大值的数值稳定 Softmax
- [x] 完成指数 LUT、指数和、行倒数及归一化 RTL
- [x] 用一块片上 RAM 复用 score 和指数数据
- [x] 提供位精确 Python 黄金模型
- [x] 提供确定性向量和带输出反压的 SystemVerilog 自检测试平台
- [x] 提供随机数值回归和 CSV 指标报告
- [x] 提供 Vivado OOC 综合、时序约束和报告脚本

## 更换或确定目标板后执行

- [x] 目标板确定为 KV260，器件设为 `xck26-sfvc784-2LV-c`
- [x] 增加 16 位 AXI4-Stream KV260 封装及 Vivado IP 打包脚本
- [ ] 在安装 Vivado 的机器上运行 `scripts/run_vivado_synth.ps1`
- [ ] 检查 `outputs/vivado/utilization_synth.rpt` 中 RAM 与 DSP 的推断结果
- [ ] 检查 5 ns 目标时钟是否满足；不满足时增加乘法流水级或降低目标频率
- [ ] 用 QK 模块实际输出生成联合仿真向量，确认缩放只执行一次
- [ ] 确认因果 mask 使用足够小的有限负数，且每行至少有一个有效位置
- [ ] 联合验证 AV 的反压行为以及 `out_last` 对齐
- [ ] 明确复位同步策略；跨时钟域时加入 CDC/FIFO
- [ ] 根据 AXI-Stream 或自定义总线封装顶层接口
- [ ] 完成引脚、时钟、IO 电平和板级 XDC 后再生成 bitstream

## 建议验收门槛

- RTL 自检：0 个 bit mismatch，0 个 protocol error；
- 随机数值回归：最大绝对误差 < 0.012，平均绝对误差 < 0.00035；
- bf16 输出每行概率和偏差 < 0.02；
- 综合：无 latch、无多驱动、无关键警告；
- 时序：目标时钟下 WNS ≥ 0；
- 资源：不超过整套 Attention 设计为 Softmax 分配的预算。
