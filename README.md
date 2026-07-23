# softmax_kv260
a project for FPT competition, track B

## Softmax

### Mathematical Definition

The softmax function converts a vector of real-valued scores into a probability distribution:

$$\text{softmax}(x_i) = \frac{e^{x_i}}{\sum_{j=1}^{N} e^{x_j}}$$

Each output value lies in the range (0, 1) and the outputs sum to 1, making softmax suitable as the final activation in classification networks.

### Numerical Stability

Direct computation of `exp(x_i)` can overflow for large inputs. A standard trick shifts the input by its maximum value before exponentiation:

$$\text{softmax}(x_i) = \frac{e^{x_i - x_{\max}}}{\sum_{j=1}^{N} e^{x_j - x_{\max}}}$$

This keeps all exponent arguments ≤ 0, preventing overflow while leaving the result unchanged.

### HLS Implementation on KV260

The KV260 AI Starter Kit runs Vitis HLS designs overlaid on DPU-based pipelines. A pipelined fixed-point softmax kernel for an N-element vector proceeds in three stages:

1. **Find maximum** — one pass over the input to compute `x_max`.
2. **Compute shifted exponentials** — subtract `x_max` from each element, apply `hls::exp`, and accumulate the sum.
3. **Normalize** — divide each exponential by the accumulated sum.

```cpp
#include <hls_math.h>
#include <ap_fixed.h>

typedef ap_fixed<16, 6> data_t;   // Q6.10 fixed-point
static const int N = 1024;

void softmax(data_t x[N], data_t y[N]) {
#pragma HLS INTERFACE m_axi port=x depth=N
#pragma HLS INTERFACE m_axi port=y depth=N
#pragma HLS INTERFACE s_axilite port=return

    // Stage 1: find maximum
    data_t x_max = x[0];
    for (int i = 1; i < N; i++) {
#pragma HLS PIPELINE II=1
        if (x[i] > x_max) x_max = x[i];
    }

    // Stage 2: compute exp(x - x_max) and accumulate sum
    data_t exp_vals[N];
    data_t sum = 0;
    for (int i = 0; i < N; i++) {
#pragma HLS PIPELINE II=1
        exp_vals[i] = hls::exp(x[i] - x_max);
        sum += exp_vals[i];
    }

    // Stage 3: normalize
    data_t inv_sum = data_t(1) / sum;
    for (int i = 0; i < N; i++) {
#pragma HLS PIPELINE II=1
        y[i] = exp_vals[i] * inv_sum;
    }
}
```

### Design Considerations

| Parameter | Value |
|-----------|-------|
| Input format | `ap_fixed<16,6>` (Q6.10) |
| Vector length | 1024 elements |
| Initiation interval | 1 cycle per element (pipelined) |
| Interface | AXI4 master (data) + AXI4-Lite (control) |

- **Fixed-point precision**: Q6.10 provides six integer bits (sufficient for typical logit ranges) and ten fractional bits.
- **exp approximation**: `hls::exp` synthesises to a piecewise-polynomial look-up that trades small accuracy loss for lower LUT/DSP usage.
- **Throughput**: with `II=1` each pipeline loop processes one element per clock cycle, giving a throughput of ~300 million elements/s at 300 MHz.
- **Resource usage**: the three sequential loops share BRAM buffers; partitioning `exp_vals` into banks of two avoids BRAM read-port conflicts in stage 3.
