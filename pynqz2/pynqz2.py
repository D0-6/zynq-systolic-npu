import os
import shutil
import time
import numpy as np
from PIL import Image
from pynq import Overlay, allocate

BIT_FILE = "npu.bit"
HWH_FILE = "npu.hwh"

if not os.path.exists(BIT_FILE) and os.path.exists("EDI_NPU_SEM5_wrapper.bit"):
    shutil.copy("EDI_NPU_SEM5_wrapper.bit", BIT_FILE)
if not os.path.exists(HWH_FILE) and os.path.exists("EDI_NPU_SEM5.hwh"):
    shutil.copy("EDI_NPU_SEM5.hwh", HWH_FILE)

# AXI4-Lite register offsets (0x4000_0000)
REG_CTRL         = 0x00
REG_STATUS       = 0x04
REG_RESULT       = 0x08
REG_IMG_ADDR     = 0x0C
REG_IMG_DATA     = 0x10
REG_PE_ADDR      = 0x14
REG_PE_ACC       = 0x18
REG_PE_ACTIVE_LO = 0x1C
REG_PE_ACTIVE_HI = 0x20

t0 = time.perf_counter()
ol = Overlay(BIT_FILE)
print(f"Loaded {BIT_FILE} in {time.perf_counter() - t0:.2f}s")

npu = ol.npu_top_0 if hasattr(ol, "npu_top_0") else getattr(ol, list(ol.ip_dict.keys())[0])
dma = ol.axi_dma_0

IMAGE_PATH = "digit_7.png"
if not os.path.exists(IMAGE_PATH):
    for candidate in ("../test_images/digit_7.png", "test_images/digit_7.png"):
        if os.path.exists(candidate):
            IMAGE_PATH = candidate
            break


def preprocess_mnist_image(path: str) -> np.ndarray:
    if not os.path.exists(path):
        raise FileNotFoundError(f"Image not found: {path}")

    img = Image.open(path).convert("L").resize((28, 28), Image.BILINEAR)
    arr = np.array(img, dtype=np.float32)

    # Invert dark-on-white drawings to match white-on-black MNIST format
    corners = [arr[0, 0], arr[0, -1], arr[-1, 0], arr[-1, -1]]
    if np.mean(corners) > 128.0:
        arr = 255.0 - arr

    arr_norm = arr / 255.0
    return np.clip(np.round(arr_norm * 127.0), 0, 127).astype(np.uint8).flatten()


pixels = preprocess_mnist_image(IMAGE_PATH)

in_buf  = allocate(shape=(784,), dtype=np.uint8)
out_buf = allocate(shape=(13,),  dtype=np.int32)
in_buf[:] = pixels

t_start = time.perf_counter()

# Arm S2MM first, then stream 784B image; TLAST triggers inference automatically
dma.recvchannel.transfer(out_buf)
dma.sendchannel.transfer(in_buf)

dma.sendchannel.wait()
dma.recvchannel.wait()

total_latency_us = (time.perf_counter() - t_start) * 1e6

logits         = [int(out_buf[i]) for i in range(10)]
dma_digit      = int(out_buf[10]) & 0x0F
dma_pe_mask_lo = int(out_buf[11]) & 0xFFFFFFFF
dma_pe_mask_hi = int(out_buf[12]) & 0xFFFFFFFF
dma_pe_mask    = (dma_pe_mask_hi << 32) | dma_pe_mask_lo

status      = npu.read(REG_STATUS)
axi_digit   = npu.read(REG_RESULT) & 0x0F
axi_pe_mask = ((npu.read(REG_PE_ACTIVE_HI) & 0xFFFFFFFF) << 32) | (npu.read(REG_PE_ACTIVE_LO) & 0xFFFFFFFF)

print(f"Predicted: {dma_digit} (AXI: {axi_digit})")
print(f"Latency  : {total_latency_us:.2f} us")
print(f"Logits   : {logits}")
print(f"Status   : 0x{status:08X}")
print(f"PE mask  : dma=0x{dma_pe_mask:016X} axi=0x{axi_pe_mask:016X}")

in_buf.freebuffer()
out_buf.freebuffer()
