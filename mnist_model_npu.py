"""
NPU PROJECT — WEEK 1 (v4, per-layer activation quantization)
=============================================================
FIX over v3: v3 used a FIXED activation scale of 127 for every layer.
But after conv1/conv2, FP32 activations (post-ReLU) can reach values
like 8–10, NOT just [0,1]. Scaling those by 127 saturates INT8 at 127,
destroying the discriminative information → terrible accuracy.

Fix (v4): per-layer activation quantization with calibration.
  1. Run the FP32 model on a calibration batch.
  2. Record the true max activation magnitude after each conv+ReLU.
  3. act_scale = 127 / act_max  (per layer, symmetric, zero-point = 0)
  4. Correct requantization multiplier between layers:
        multiplier = y_scale / (x_scale * w_scale)
        bias_int32 = round(b_float * y_scale)

Math:
  x_int8 = round(x_float * x_scale)     → x_float ≈ x_int8 / x_scale
  w_int8 = round(w_float * w_scale)     → w_float ≈ w_int8 / w_scale
  acc    = sum(x_int8 * w_int8) ≈ out_true * x_scale * w_scale
  requantize: round(acc * y_scale / (x_scale*w_scale)) ≈ out_true * y_scale
  → back into INT8 activation range [0,127].
"""

import torch
import torch.nn as nn
import numpy as np
from torchvision import datasets, transforms
from torch.utils.data import DataLoader


# ── Model ──────────────────────────────────────────────────────────────────

class MnistCNN(nn.Module):
    def __init__(self):
        super().__init__()
        self.conv1  = nn.Conv2d(1, 8,  kernel_size=3, padding=1)
        self.relu1  = nn.ReLU()
        self.pool1  = nn.MaxPool2d(2)
        self.conv2  = nn.Conv2d(8, 16, kernel_size=3, padding=1)
        self.relu2  = nn.ReLU()
        self.pool2  = nn.MaxPool2d(2)
        self.flat   = nn.Flatten()
        self.linear = nn.Linear(784, 10)

    def forward(self, x):
        x = self.pool1(self.relu1(self.conv1(x)))
        x = self.pool2(self.relu2(self.conv2(x)))
        return self.linear(self.flat(x))


# ── Calibration: measure per-layer activation ranges ───────────────────────

def calibrate_activation_scales(model, calib_loader, n_batches=10):
    """
    Run FP32 model, record max |activation| after each conv+ReLU (before pool,
    since pooling preserves max). Return {name: scale} with scale=127/max.
    """
    act_max = {'conv1': 0.0, 'conv2': 0.0}

    def hook_fn(name):
        def hook(module, inp, out):
            a = out.detach().numpy()
            act_max[name] = max(act_max[name], float(np.max(np.abs(a))))
        return hook

    h1 = model.conv1.register_forward_hook(hook_fn('conv1'))
    h2 = model.conv2.register_forward_hook(hook_fn('conv2'))

    model.eval()
    with torch.no_grad():
        for i, (x, _) in enumerate(calib_loader):
            if i >= n_batches:
                break
            model(x)

    h1.remove()
    h2.remove()

    # Safer: add a small margin so no value saturates.
    scales = {
        'conv1': 127.0 / (act_max['conv1'] * 1.05),
        'conv2': 127.0 / (act_max['conv2'] * 1.05),
    }
    print(f"  Calibrated act_max: conv1={act_max['conv1']:.3f}, conv2={act_max['conv2']:.3f}")
    print(f"  Per-layer act_scale: conv1={scales['conv1']:.3f}, conv2={scales['conv2']:.3f}")
    return scales


# ── Quantization ───────────────────────────────────────────────────────────

def quantize_weights(model, act_scales):
    """
    Per-tensor symmetric quantization of weights and biases.
    Input scale (image) is fixed at 127 (images in [0,1] → [0,127]).
    For conv layers: x_scale = (prev act scale or 127), y_scale = act_scales[name].
    For linear: x_scale = act_scales['conv2'], y_scale = 1 (argmax preserved).
    """
    weights = {}
    state   = model.state_dict()
    INPUT_SCALE = 127.0

    # Layer graph scales
    # img →(x=127) conv1 →(y=a1) conv2 →(y=a2) linear →(y=1)
    a1 = act_scales['conv1']
    a2 = act_scales['conv2']

    def quantize_layer(name, w_key, b_key, x_scale, y_scale):
        w_fp32 = state[w_key].numpy()
        b_fp32 = state[b_key].numpy()

        w_max   = float(np.max(np.abs(w_fp32)))
        w_scale = 127.0 / w_max
        w_int8  = np.clip(np.round(w_fp32 * w_scale), -128, 127).astype(np.int8)

# bias must match the accumulator units: acc = y_true * x_scale * w_scale
        b_int32 = np.round(b_fp32 * x_scale * w_scale).astype(np.int32)

        # requantization multiplier = y_scale / (x_scale * w_scale)
        multiplier = y_scale / (x_scale * w_scale)

        weights[name] = {
            'w_int8':     w_int8,
            'b_int32':    b_int32,
            'w_scale':    w_scale,
            'x_scale':    x_scale,
            'y_scale':    y_scale,
            'multiplier': multiplier,
        }

    quantize_layer('conv1',  'conv1.weight',  'conv1.bias',  INPUT_SCALE, a1)
    quantize_layer('conv2',  'conv2.weight',  'conv2.bias',  a1,          a2)
    # linear: keep in INT32-space, y_scale=1 (just argmax among 10 equal-scaled logits)
    quantize_layer('linear', 'linear.weight', 'linear.bias', a2,          1.0)

    return weights


def image_to_int8(img_float):
    """Symmetric, zero-point = 0. [0.0,1.0] → [0,127]."""
    return np.clip(np.round(img_float * 127), 0, 127).astype(np.int8)


# ── Integer compute functions ───────────────────────────────────────────────

def conv2d_int8(x, w, b):
    """
    All-integer 2D convolution with padding.
    x: H×W×C_in  INT8
    w: C_out×C_in×kH×kW  INT8
    b: C_out  INT32
    returns: H×W×C_out  INT32
    """
    H, W, C_in       = x.shape
    C_out, _, kH, kW = w.shape
    pad    = kH // 2
    x_pad  = np.pad(x, ((pad,pad),(pad,pad),(0,0)), mode='constant').astype(np.int32)
    output = np.zeros((H, W, C_out), dtype=np.int32)

    for oc in range(C_out):
        for oh in range(H):
            for ow in range(W):
                acc = np.int32(0)
                for ic in range(C_in):
                    for kh in range(kH):
                        for kw in range(kW):
                            acc += np.int32(x_pad[oh+kh, ow+kw, ic]) * np.int32(w[oc,ic,kh,kw])
                output[oh, ow, oc] = acc + b[oc]
    return output


def conv2d_int8_fast(x, w, b):
    """
    Vectorized integer convolution: loop over kernel positions, matmul each.
    Correctly handles channel ordering for any C_in. Outputs INT32 accumulator.
    x: H×W×C_in  INT8
    w: C_out×C_in×kH×kW  INT8
    b: C_out  INT32
    """
    H, W, C_in       = x.shape
    C_out, _, kH, kW = w.shape
    pad    = kH // 2
    x_pad  = np.pad(x, ((pad,pad),(pad,pad),(0,0)), mode='constant').astype(np.int32)

    out = np.zeros((H, W, C_out), dtype=np.int32)
    for kh in range(kH):
        for kw in range(kW):
            # x_pad[kh:kh+H, kw:kw+W, :] -> (H, W, C_in)
            # w[:, :, kh, kw] -> (C_out, C_in)
            out += x_pad[kh:kh+H, kw:kw+W, :] @ w[:, :, kh, kw].T
    out += b.reshape(1, 1, C_out)
    return out.astype(np.int32)


def relu(x):
    return np.maximum(0, x)


def maxpool2x2(x):
    H, W, C = x.shape
    return x.reshape(H//2, 2, W//2, 2, C).max(axis=(1, 3))


def requantize(acc_int32, multiplier):
    """
    INT32 accumulator → INT8 activation in y_scale units.
    acc ≈ out_true * x_scale * w_scale
    out_scaled = acc * y_scale / (x_scale*w_scale) = acc * multiplier
    clamp to [0,127] (after ReLU).
    """
    result = np.round(acc_int32 * multiplier)
    return np.clip(result, 0, 127).astype(np.int8)


# ── Full integer forward pass ───────────────────────────────────────────────

def npu_forward(image_int8, weights, verbose=False):
    x = image_int8.reshape(28, 28, 1)

    # Conv1 → ReLU → Requantize → Pool
    acc1  = conv2d_int8_fast(x, weights['conv1']['w_int8'], weights['conv1']['b_int32'])
    out1  = requantize(relu(acc1), weights['conv1']['multiplier'])
    pool1 = maxpool2x2(out1)                                       # INT8, 14×14×8

    # Conv2 → ReLU → Requantize → Pool
    acc2  = conv2d_int8_fast(pool1, weights['conv2']['w_int8'], weights['conv2']['b_int32'])
    out2  = requantize(relu(acc2), weights['conv2']['multiplier'])
    pool2 = maxpool2x2(out2)                                       # INT8,  7×7×16

# Linear → argmax (raw INT32 logits, all in same scale unit)
    # Torch Flatten on (C,H,W) → order [C,H,W]; our pool2 is (H,W,C), so transpose.
    flat  = pool2.transpose(2, 0, 1).flatten()
    acc3  = flat.astype(np.int32) @ weights['linear']['w_int8'].T.astype(np.int32) \
            + weights['linear']['b_int32']

    if verbose:
        print(f"    Conv1+Pool : shape={pool1.shape} range=[{pool1.min()},{pool1.max()}]")
        print(f"    Conv2+Pool : shape={pool2.shape} range=[{pool2.min()},{pool2.max()}]")
        print(f"    Linear acc : {acc3}")
        print(f"    Predicted  : {np.argmax(acc3)}")

    return np.argmax(acc3)


# ── Main ────────────────────────────────────────────────────────────────────

def evaluate(model, loader, weights, max_imgs=None):
    correct = 0
    total   = 0
    for x, y in loader:
        for i in range(len(x)):
            if max_imgs is not None and total >= max_imgs:
                return correct, total
            img_int8 = image_to_int8(x[i].numpy().squeeze())
            pred     = npu_forward(img_int8, weights)
            if pred == y[i].item():
                correct += 1
            total += 1
    return correct, total


if __name__ == '__main__':

    # Load model
    model = MnistCNN()
    model.load_state_dict(torch.load('mnist_model.pth', weights_only=True))
    model.eval()

    # Transforms
    transform = transforms.Compose([transforms.ToTensor()])

    # Calibration data (use training set for calibration)
    calib_data  = datasets.MNIST('./data', train=True,  download=False, transform=transform)
    calib_loader = DataLoader(calib_data, batch_size=64, shuffle=True)

    # Test data
    test_data  = datasets.MNIST('./data', train=False, download=False, transform=transform)
    test_loader = DataLoader(test_data, batch_size=100, shuffle=False)

    # ── Calibrate per-layer activation scales ─────────────────────────────
    print("Calibrating per-layer activation scales ...")
    act_scales = calibrate_activation_scales(model, calib_loader, n_batches=20)

    # ── Quantize weights ──────────────────────────────────────────────────
    weights = quantize_weights(model, act_scales)

    # ── First 5 images ────────────────────────────────────────────────────
    imgs, labels = next(iter(test_loader))
    print("\n" + "="*55)
    print("FIRST 5 IMAGES — LAYER BY LAYER")
    print("="*55)
    for i in range(5):
        img_int8 = image_to_int8(imgs[i].numpy().squeeze())
        true     = labels[i].item()
        print(f"\n  Image {i} (true={true}):")
        pred = npu_forward(img_int8, weights, verbose=True)
        print(f"    Result: {'✓ CORRECT' if pred==true else '✗ WRONG'}")

    # ── Accuracy on full test set ─────────────────────────────────────────
    print("\n" + "="*55)
    print("ACCURACY — FULL TEST SET (10,000 images)")
    print("="*55)
    correct, total = evaluate(model, test_loader, weights)
    acc = 100.0 * correct / total
    print(f"\n  INT8 numpy accuracy : {correct}/{total} = {acc:.2f}%")

    # ── FP32 reference ────────────────────────────────────────────────────
    fp32_correct = 0
    for x, y in test_loader:
        with torch.no_grad():
            pred = model(x).argmax(dim=1)
        fp32_correct += (pred == y).sum().item()
    fp32_acc = 100.0 * fp32_correct / len(test_data)
    print(f"  PyTorch FP32 acc    : {fp32_acc:.2f}%")

    if acc >= 95.0:
        print(f"\n  ✓ GOLDEN MODEL VALID — >= 95% (target reached)")
        np.save('npu_weights_v4.npy', weights)
        print(f"  Saved → npu_weights_v4.npy")
    else:
        print(f"\n  ✗ Below 95% ({acc:.2f}%) — may need finer calibration or more margin")
