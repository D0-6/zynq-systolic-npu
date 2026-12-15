"""Pack 9064 INT8 weights (verilog/weights.mem) into 1133 x 64-bit hex words."""

import os
import numpy as np


def pack_weights_64b(src_mem: str, dst_mem: str) -> None:
    if not os.path.exists(src_mem):
        raise FileNotFoundError(f"Missing weights file: {src_mem}")

    raw = []
    with open(src_mem, "r") as f:
        for line in f:
            s = line.strip()
            if s:
                raw.append(int(s, 16) & 0xFF)

    if len(raw) != 9064:
        raise ValueError(f"Expected 9064 bytes in {src_mem}, got {len(raw)}")

    arr = np.array(raw, dtype=np.uint8)
    w1 = arr[0:72].reshape(8, 1, 3, 3)
    w2 = arr[72:1224].reshape(16, 8, 3, 3)
    w3 = arr[1224:9064].reshape(10, 784)

    words = []

    # Conv1: 9 taps, 8 output channels per word
    for kh in range(3):
        for kw in range(3):
            words.append([int(w1[oc, 0, kh, kw]) for oc in range(8)])

    # Conv2: 2 oc groups x 8 ic x 9 taps
    for oc_grp in range(2):
        for ic in range(8):
            for kh in range(3):
                for kw in range(3):
                    words.append([int(w2[oc_grp * 8 + c, ic, kh, kw]) for c in range(8)])

    # Linear: 10 classes x 98 chunks of 8 features
    for oc in range(10):
        for grp in range(98):
            words.append([int(w3[oc, grp * 8 + r]) for r in range(8)])

    assert len(words) == 1133, f"Expected 1133 words, got {len(words)}"

    with open(dst_mem, "w") as f:
        for lanes in words:
            # lane 7 in MSB, lane 0 in LSB for $readmemh
            f.write("".join(f"{b:02x}" for b in reversed(lanes)) + "\n")

    print(f"Wrote {len(words)} words to {dst_mem}")


if __name__ == "__main__":
    pack_weights_64b(
        r"D:\Projects\EDI-NPU\verilog\weights.mem",
        r"D:\Projects\EDI-NPU\verilog\weights_64.mem",
    )
