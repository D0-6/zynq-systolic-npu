#!/usr/bin/env python3
"""Generate golden INT8 CNN outputs and run xsim comparison via tb_npu_dma."""

import argparse
import glob
import os
import subprocess
import numpy as np

ROOT_DIR    = r"D:\Projects\EDI-NPU"
VERILOG_DIR = os.path.join(ROOT_DIR, "verilog")
TV_DIR      = os.path.join(ROOT_DIR, "test_vectors")
VIVADO_BIN  = r"D:\Vivado\2025.2\Vivado\bin"


def read_hex8_signed(path: str) -> np.ndarray:
    vals = []
    with open(path, "r") as f:
        for line in f:
            s = line.strip()
            if s and not s.startswith("#") and not s.startswith("//"):
                v = int(s, 16) & 0xFF
                if v >= 128:
                    v -= 256
                vals.append(v)
    return np.array(vals, dtype=np.int32)


def read_hex32_signed(path: str) -> np.ndarray:
    vals = []
    with open(path, "r") as f:
        for line in f:
            s = line.strip()
            if s and not s.startswith("#") and not s.startswith("//"):
                v = int(s, 16) & 0xFFFFFFFF
                if v >= 0x80000000:
                    v -= 0x100000000
                vals.append(v)
    return np.array(vals, dtype=np.int32)


def conv2d_int8(x_chw: np.ndarray, w_oihw: np.ndarray, b: np.ndarray) -> np.ndarray:
    c_in, h, w = x_chw.shape
    c_out = w_oihw.shape[0]
    padded = np.pad(x_chw, ((0, 0), (1, 1), (1, 1)), mode="constant", constant_values=0)
    out = np.zeros((c_out, h, w), dtype=np.int64)
    for oc in range(c_out):
        for y in range(h):
            for x in range(w):
                out[oc, y, x] = np.sum(padded[:, y:y + 3, x:x + 3] * w_oihw[oc]) + b[oc]
    return out


def requant_pool2x2(acc_chw: np.ndarray, mult_m: int) -> np.ndarray:
    rel = np.maximum(0, acc_chw)
    scaled = (rel * mult_m + 524288) >> 20
    q = np.clip(scaled, 0, 127).astype(np.int32)
    c, h, w = q.shape
    pool = np.zeros((c, h // 2, w // 2), dtype=np.int32)
    for ch in range(c):
        for ph in range(h // 2):
            for pw in range(w // 2):
                pool[ch, ph, pw] = np.max(q[ch, 2 * ph:2 * ph + 2, 2 * pw:2 * pw + 2])
    return pool


def run_golden(image_hex_path: str):
    w_all = read_hex8_signed(os.path.join(VERILOG_DIR, "weights.mem"))
    w1 = w_all[0:72].reshape(8, 1, 3, 3)
    w2 = w_all[72:1224].reshape(16, 8, 3, 3)
    w3 = w_all[1224:9064].reshape(10, 784)

    b1 = read_hex32_signed(os.path.join(TV_DIR, "bias_conv1.hex"))
    b2 = read_hex32_signed(os.path.join(TV_DIR, "bias_conv2.hex"))
    b3 = read_hex32_signed(os.path.join(TV_DIR, "bias_linear.hex"))

    img = read_hex8_signed(image_hex_path)
    assert img.size == 784, f"Expected 784 pixels, got {img.size}"

    pool1 = requant_pool2x2(conv2d_int8(img.reshape(1, 28, 28), w1, b1), 2378)  # (8, 14, 14)
    pool2 = requant_pool2x2(conv2d_int8(pool1, w2, b2), 1277)                    # (16, 7, 7)
    logits = (w3 @ pool2.reshape(784) + b3).astype(np.int32)
    pred = int(np.argmax(logits))

    # Export golden hex files for RTL testbench comparison
    with open(os.path.join(TV_DIR, "golden_input.hex"), "w") as f:
        for v in img.flatten():
            f.write(f"{int(v) & 0xFF:02x}\n")
    with open(os.path.join(TV_DIR, "golden_pool1_nchw.hex"), "w") as f:
        for v in pool1.flatten():
            f.write(f"{int(v) & 0xFF:02x}\n")
    with open(os.path.join(TV_DIR, "golden_pool2_nchw.hex"), "w") as f:
        for v in pool2.flatten():
            f.write(f"{int(v) & 0xFF:02x}\n")
    with open(os.path.join(TV_DIR, "golden_logits.hex"), "w") as f:
        for v in logits.flatten():
            f.write(f"{int(v) & 0xFFFFFFFF:08x}\n")

    return pred, pool1, pool2, logits


def run_rtl_comparison():
    v_files = sorted(glob.glob(os.path.join(VERILOG_DIR, "*.v")))
    tb_file = os.path.join(ROOT_DIR, "testbench", "tb_npu_dma.v")

    r1 = subprocess.run(
        [os.path.join(VIVADO_BIN, "xvlog.bat"), "-i", VERILOG_DIR] + v_files + [tb_file],
        cwd=ROOT_DIR, capture_output=True, text=True
    )
    if r1.returncode != 0:
        print(r1.stdout + r1.stderr)
        raise RuntimeError("xvlog failed")

    r2 = subprocess.run(
        [os.path.join(VIVADO_BIN, "xelab.bat"), "--timescale", "1ns/1ps", "-mt", "off",
         "-s", "sim_npu_dma", "tb_npu_dma", "-R"],
        cwd=ROOT_DIR, capture_output=True, text=True
    )
    print(r2.stdout)
    if r2.returncode != 0:
        print(r2.stderr)
        raise RuntimeError("xelab/xsim failed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--hex", default=os.path.join(TV_DIR, "test_image_0.hex"))
    parser.add_argument("--no-sim", action="store_true")
    args = parser.parse_args()

    pred, p1, p2, logits = run_golden(args.hex)
    print(f"Golden prediction: {pred} ({args.hex})")
    print(f"Logits: {logits.tolist()}")
    if not args.no_sim:
        run_rtl_comparison()
