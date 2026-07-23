#!/usr/bin/env python3
"""Bit-accurate reference model and regression for rtl/softmax_bf16.sv."""

from __future__ import annotations

import argparse
import csv
import math
import struct
from pathlib import Path

import numpy as np


EXP_INTEGER = [65536, 24109, 8869, 3263, 1200, 442, 162, 60, 22, 8, 3, 1]
EXP_FRACTION = [
    65536,
    61565,
    57835,
    54331,
    51039,
    47947,
    45042,
    42313,
    39750,
    37341,
    35079,
    32954,
    30957,
    29081,
    27319,
    25664,
]


def float32_to_bits(value: float) -> int:
    return struct.unpack(">I", struct.pack(">f", np.float32(value)))[0]


def bits_to_float32(value: int) -> float:
    return struct.unpack(">f", struct.pack(">I", value & 0xFFFFFFFF))[0]


def float_to_bf16(value: float) -> int:
    """IEEE-like bf16 conversion using round-to-nearest-even."""
    word = float32_to_bits(value)
    if (word & 0x7F800000) == 0x7F800000:
        # Preserve infinities and make sure NaNs remain NaNs.
        upper = word >> 16
        if word & 0x007FFFFF:
            upper |= 0x0040
        return upper & 0xFFFF
    rounding_bias = 0x7FFF + ((word >> 16) & 1)
    return ((word + rounding_bias) >> 16) & 0xFFFF


def bf16_to_float(value: int) -> float:
    return bits_to_float32((value & 0xFFFF) << 16)


def bf16_to_q8_8(value: int) -> int:
    sign = (value >> 15) & 1
    exponent = (value >> 7) & 0xFF
    mantissa = 0x80 | (value & 0x7F)

    if exponent == 0:
        magnitude = 0
    elif exponent == 0xFF:
        magnitude = 32768
    else:
        shift = exponent - 126
        if shift >= 9:
            magnitude = 32768
        elif shift >= 0:
            magnitude = mantissa << shift
        elif shift > -16:
            magnitude = mantissa >> (-shift)
        else:
            magnitude = 0

    if sign:
        return -min(magnitude, 32768)
    return min(magnitude, 32767)


def exp_approx_q1_16(delta_magnitude_q8_8: int) -> int:
    quantized = (int(delta_magnitude_q8_8) + 8) >> 4
    if quantized >= 256:
        return 0
    integer_part = quantized >> 4
    fraction_part = quantized & 0xF
    if integer_part >= len(EXP_INTEGER):
        return 0
    product = EXP_INTEGER[integer_part] * EXP_FRACTION[fraction_part]
    return (product + 32768) >> 16


def q1_16_to_bf16(value: int) -> int:
    value = int(value)
    if value <= 0:
        return 0
    value = min(value, 65536)
    msb = value.bit_length() - 1
    exponent = msb + 111
    if msb >= 7:
        shift = msb - 7
        significand = value >> shift
        if shift:
            remainder = value & ((1 << shift) - 1)
            half = 1 << (shift - 1)
            if remainder > half or (remainder == half and (significand & 1)):
                significand += 1
    else:
        significand = value << (7 - msb)
    if significand >= 256:
        significand >>= 1
        exponent += 1
    return ((exponent & 0xFF) << 7) | (significand & 0x7F)


def hardware_softmax_bf16(input_words: list[int]) -> list[int]:
    if not input_words:
        raise ValueError("a row must contain at least one element")
    fixed = [bf16_to_q8_8(word) for word in input_words]
    row_max = max(fixed)
    exponentials = [exp_approx_q1_16(row_max - item) for item in fixed]
    total = sum(exponentials)
    if total == 0:
        raise ValueError("exponent sum is zero; the input row is invalid")
    reciprocal = (1 << 32) // total
    probabilities = [min(65536, (item * reciprocal + 32768) >> 16) for item in exponentials]
    return [q1_16_to_bf16(item) for item in probabilities]


def ideal_softmax_from_bf16(input_words: list[int]) -> np.ndarray:
    values = np.asarray([bf16_to_float(word) for word in input_words], dtype=np.float64)
    values -= np.max(values)
    exponentials = np.exp(values)
    return exponentials / np.sum(exponentials)


def default_rows() -> list[list[float]]:
    rng = np.random.default_rng(0x5A17)
    return [
        [0.0],
        [0.0, 0.0, 0.0, 0.0],
        [-1.0, 0.0, 1.0, 2.0],
        [5.0, -2.0, 3.0, 0.5, -8.0],
        np.linspace(-8.0, 8.0, 16).tolist(),
        rng.normal(0.0, 2.5, size=17).tolist(),
    ]


def emit_vectors(destination: Path) -> None:
    destination.mkdir(parents=True, exist_ok=True)
    rows = default_rows()
    input_words: list[int] = []
    expected_words: list[int] = []
    lengths: list[int] = []

    for row in rows:
        encoded = [float_to_bf16(value) for value in row]
        input_words.extend(encoded)
        expected_words.extend(hardware_softmax_bf16(encoded))
        lengths.append(len(row))

    (destination / "input.mem").write_text(
        "".join(f"{word:04x}\n" for word in input_words), encoding="ascii"
    )
    (destination / "expected.mem").write_text(
        "".join(f"{word:04x}\n" for word in expected_words), encoding="ascii"
    )
    (destination / "row_lengths.mem").write_text(
        "".join(f"{length:04x}\n" for length in lengths), encoding="ascii"
    )
    (destination / "vector_params.svh").write_text(
        f"`define SOFTMAX_TB_NUM_ROWS {len(rows)}\n"
        f"`define SOFTMAX_TB_TOTAL_VALUES {len(input_words)}\n",
        encoding="ascii",
    )


def regression(random_rows: int, seed: int) -> dict[str, float]:
    rng = np.random.default_rng(seed)
    rows: list[list[float]] = default_rows()
    for _ in range(random_rows):
        length = int(rng.integers(1, 257))
        scale = float(rng.uniform(0.1, 6.0))
        offset = float(rng.uniform(-5.0, 5.0))
        rows.append((rng.normal(offset, scale, size=length)).tolist())

    max_abs_error = 0.0
    sum_abs_error = 0.0
    max_row_sum_error = 0.0
    values_checked = 0
    worst_length = 0

    for row in rows:
        encoded = [float_to_bf16(value) for value in row]
        result_words = hardware_softmax_bf16(encoded)
        result = np.asarray([bf16_to_float(word) for word in result_words], dtype=np.float64)
        ideal = ideal_softmax_from_bf16(encoded)
        row_error = np.abs(result - ideal)
        local_max = float(np.max(row_error))
        if local_max > max_abs_error:
            max_abs_error = local_max
            worst_length = len(row)
        sum_abs_error += float(np.sum(row_error))
        values_checked += len(row)
        max_row_sum_error = max(max_row_sum_error, abs(float(np.sum(result)) - 1.0))

    mean_abs_error = sum_abs_error / values_checked
    # These limits include bf16 output quantization and are intentionally tighter
    # than typical end-to-end Attention tolerances.
    assert max_abs_error < 0.012, f"max error too large: {max_abs_error}"
    assert mean_abs_error < 0.00035, f"mean error too large: {mean_abs_error}"
    assert max_row_sum_error < 0.02, f"row sum error too large: {max_row_sum_error}"
    return {
        "rows_checked": float(len(rows)),
        "values_checked": float(values_checked),
        "max_abs_error": max_abs_error,
        "mean_abs_error": mean_abs_error,
        "max_row_sum_error": max_row_sum_error,
        "worst_row_length": float(worst_length),
    }


def write_report(report_path: Path, metrics: dict[str, float]) -> None:
    report_path.parent.mkdir(parents=True, exist_ok=True)
    with report_path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream)
        writer.writerow(["metric", "value"])
        for key, value in metrics.items():
            writer.writerow([key, f"{value:.10g}"])


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--random-rows", type=int, default=1000)
    parser.add_argument("--seed", type=lambda text: int(text, 0), default=0xC0DE)
    parser.add_argument("--emit-vectors", type=Path)
    parser.add_argument("--report", type=Path)
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    if args.emit_vectors is not None:
        emit_vectors(args.emit_vectors)
        print(f"wrote RTL vectors to {args.emit_vectors}")
    metrics = regression(args.random_rows, args.seed)
    if args.report is not None:
        write_report(args.report, metrics)
    for key, value in metrics.items():
        print(f"{key}: {value:.10g}")
    print("PASS: numerical regression")


if __name__ == "__main__":
    main()
