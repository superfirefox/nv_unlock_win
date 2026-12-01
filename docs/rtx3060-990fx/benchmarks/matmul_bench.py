#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Reproducible matmul throughput benchmark (FP32, TF32, FP16, BF16, FP16 with FP32 accumulate) on every CUDA GPU.

Usage: python matmul_bench.py --out baseline.json [--size 8192] [--iters 50]
Writes measured TFLOPS, a numerical check against FP64 on a small matrix, and
temperature/power from nvidia-smi. No host name or user data is written.
"""
import argparse
import datetime
import json
import os
import subprocess
import time

# With more than one GPU, CUDA orders devices fastest-first while nvidia-smi
# orders them by PCI bus. Without this, the nvidia-smi readings (power,
# temperature, VBIOS) are attached to the wrong card.
os.environ.setdefault("CUDA_DEVICE_ORDER", "PCI_BUS_ID")

import torch


def smi(idx):
    q = "name,pci.device_id,vbios_version,driver_version,temperature.gpu,power.draw,clocks.sm,clocks.mem,power.limit"
    out = subprocess.run(
        ["nvidia-smi", "-i", str(idx), f"--query-gpu={q}", "--format=csv,noheader,nounits"],
        capture_output=True,
        text=True,
    ).stdout.strip()
    return dict(zip(q.split(","), [v.strip() for v in out.split(",")]))


def bench(dev, dtype, n, iters, tf32=False, fp16_acc_fp32=True):
    torch.backends.cuda.matmul.allow_tf32 = tf32
    torch.backends.cuda.matmul.allow_fp16_reduced_precision_reduction = not fp16_acc_fp32
    a = torch.randn(n, n, device=dev, dtype=dtype)
    b = torch.randn(n, n, device=dev, dtype=dtype)
    for _ in range(5):
        a @ b
    torch.cuda.synchronize(dev)
    t0 = time.perf_counter()
    for _ in range(iters):
        a @ b
    torch.cuda.synchronize(dev)
    dt = time.perf_counter() - t0
    return 2 * n**3 * iters / dt / 1e12


def accuracy(dev, dtype, tf32=False):
    torch.backends.cuda.matmul.allow_tf32 = tf32
    g = torch.Generator().manual_seed(1234)
    a = torch.randn(1024, 1024, generator=g, dtype=torch.float64)
    b = torch.randn(1024, 1024, generator=g, dtype=torch.float64)
    ref = a @ b
    got = (a.to(dev, dtype) @ b.to(dev, dtype)).double().cpu()
    return float(((got - ref).abs().max() / ref.abs().max()).item())


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--out", required=True)
    p.add_argument("--size", type=int, default=8192)
    p.add_argument("--iters", type=int, default=50)
    args = p.parse_args()

    if not torch.cuda.is_available():
        raise SystemExit("CUDA is not available to PyTorch")

    res = {
        "when": datetime.datetime.now().isoformat(timespec="seconds"),
        "torch": torch.__version__,
        "cuda": torch.version.cuda,
        "size": args.size,
        "iters": args.iters,
        "gpus": [],
    }
    for i in range(torch.cuda.device_count()):
        dev = torch.device(f"cuda:{i}")
        g = {
            "index": i,
            "name": torch.cuda.get_device_name(i),
            "smi_before": smi(i),
            "tflops": {},
            "rel_err": {},
        }
        cases = [
            ("fp32", torch.float32, False, True),
            ("tf32", torch.float32, True, True),
            ("fp16_acc32", torch.float16, False, True),
            ("fp16_acc16", torch.float16, False, False),
            ("bf16", torch.bfloat16, False, True),
        ]
        for name, dt, tf32, acc32 in cases:
            g["tflops"][name] = round(bench(dev, dt, args.size, args.iters, tf32, acc32), 2)
            g["rel_err"][name] = accuracy(dev, dt, tf32)
        g["smi_after"] = smi(i)
        res["gpus"].append(g)

    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(res, f, indent=2)
    print(json.dumps(res, indent=2))


if __name__ == "__main__":
    main()
