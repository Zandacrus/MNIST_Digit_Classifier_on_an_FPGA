#!/usr/bin/env python3
"""
Bit-exact software reference for the FPGA classifier (Python standard library only).

Loads the int8 weights from weights/*.mif and runs the same integer arithmetic as
rtl/model.v + rtl/driver.v:

    hidden = ReLU(W1 . x + b1)     x: uint8 pixels, W1/b1: int8, accumulate in int32
    scores = W2 . hidden + b2      W2/b2: int8, int32 result
    digit  = first index of max(scores)  (strict '>' comparison, as in driver.v)

Use it to know what the board *should* answer before you touch hardware, or to check
a retrained set of weights.

Examples (run from the repository root):
    # The 20 sample images in test_images/ (expected: 19/20, digit_5_sample_0 -> 6)
    python3 model/reference_inference.py

    # The full 10,000-image MNIST test split, from the raw IDX files that
    # model/model_and_data.ipynb downloads into data/MNIST/raw/ (about 20 s)
    python3 model/reference_inference.py --mnist-dir data/MNIST/raw
"""

import argparse
import gzip
import os
import re
import struct
import sys

INPUT_SIZE, HIDDEN_SIZE, OUTPUT_SIZE = 784, 32, 10
INT32_MIN, INT32_MAX = -(1 << 31), (1 << 31) - 1


def read_hex_bytes(path, signed):
    """Read a $readmemh-style file: one hex byte per line."""
    values = []
    with open(path) as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            v = int(line, 16)
            values.append(v - 256 if signed and v >= 128 else v)
    return values


def load_weights(weights_dir):
    w1 = read_hex_bytes(os.path.join(weights_dir, "w1.mif"), signed=True)
    b1 = read_hex_bytes(os.path.join(weights_dir, "b1.mif"), signed=True)
    w2 = read_hex_bytes(os.path.join(weights_dir, "w2.mif"), signed=True)
    b2 = read_hex_bytes(os.path.join(weights_dir, "b2.mif"), signed=True)
    assert len(w1) == HIDDEN_SIZE * INPUT_SIZE and len(b1) == HIDDEN_SIZE
    assert len(w2) == OUTPUT_SIZE * HIDDEN_SIZE and len(b2) == OUTPUT_SIZE
    # Row-major [neuron][input], same addressing as model.v
    w1_rows = [w1[n * INPUT_SIZE:(n + 1) * INPUT_SIZE] for n in range(HIDDEN_SIZE)]
    w2_rows = [w2[n * HIDDEN_SIZE:(n + 1) * HIDDEN_SIZE] for n in range(OUTPUT_SIZE)]
    return w1_rows, b1, w2_rows, b2


def check_int32(v):
    if not INT32_MIN <= v <= INT32_MAX:
        raise OverflowError(f"value {v} does not fit in the 32-bit activation width")
    return v


def classify(pixels, weights):
    w1, b1, w2, b2 = weights
    hidden = []
    for n in range(HIDDEN_SIZE):
        acc = b1[n] + sum(p * w for p, w in zip(pixels, w1[n]))
        hidden.append(max(0, check_int32(acc)))
    scores = [check_int32(b2[n] + sum(h * w for h, w in zip(hidden, w2[n])))
              for n in range(OUTPUT_SIZE)]
    best = 0
    for i in range(1, OUTPUT_SIZE):
        if scores[i] > scores[best]:
            best = i
    return best, scores


def run_sample_images(test_dir, weights):
    files = sorted(f for f in os.listdir(test_dir) if f.endswith(".mif"))
    correct = 0
    for name in files:
        m = re.match(r"digit_(\d)_sample_\d+\.mif$", name)
        expected = int(m.group(1)) if m else None
        pixels = read_hex_bytes(os.path.join(test_dir, name), signed=False)
        assert len(pixels) == INPUT_SIZE, f"{name}: expected 784 pixels"
        got, _ = classify(pixels, weights)
        ok = got == expected
        correct += ok
        print(f"{'CORRECT  ' if ok else 'INCORRECT'} {name}: expected {expected}, got {got}")
    print(f"\nAccuracy: {correct}/{len(files)} ({100.0 * correct / len(files):.1f}%)")


def open_idx(mnist_dir, stem):
    path = os.path.join(mnist_dir, stem)
    if os.path.exists(path):
        return open(path, "rb")
    if os.path.exists(path + ".gz"):
        return gzip.open(path + ".gz", "rb")
    sys.exit(f"Could not find {path}[.gz]")


def run_mnist_test_split(mnist_dir, weights, limit):
    with open_idx(mnist_dir, "t10k-images-idx3-ubyte") as f:
        magic, count, rows, cols = struct.unpack(">IIII", f.read(16))
        assert magic == 2051 and rows * cols == INPUT_SIZE
        images = f.read()
    with open_idx(mnist_dir, "t10k-labels-idx1-ubyte") as f:
        magic, n_labels = struct.unpack(">II", f.read(8))
        assert magic == 2049 and n_labels == count
        labels = f.read()
    count = min(count, limit) if limit else count
    correct = 0
    for i in range(count):
        pixels = images[i * INPUT_SIZE:(i + 1) * INPUT_SIZE]
        got, _ = classify(pixels, weights)
        correct += got == labels[i]
        if (i + 1) % 1000 == 0:
            print(f"  {i + 1}/{count} images, running accuracy {100.0 * correct / (i + 1):.2f}%")
    print(f"\nMNIST test split accuracy: {correct}/{count} ({100.0 * correct / count:.2f}%)")


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--weights-dir", default=os.path.join(root, "weights"))
    ap.add_argument("--test-dir", default=os.path.join(root, "test_images"))
    ap.add_argument("--mnist-dir", help="directory with raw MNIST IDX files (t10k-*); evaluates the full test split")
    ap.add_argument("--limit", type=int, default=0, help="evaluate only the first N test-split images")
    args = ap.parse_args()

    weights = load_weights(args.weights_dir)
    if args.mnist_dir:
        run_mnist_test_split(args.mnist_dir, weights, args.limit)
    else:
        run_sample_images(args.test_dir, weights)


if __name__ == "__main__":
    main()
