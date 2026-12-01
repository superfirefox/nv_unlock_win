#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Load every CUDA GPU at once with FP16 matmuls and check that results stay identical.

Usage: python stress_dual.py [seconds]   (default 240)

Each GPU repeats the same 8192 x 8192 FP16 product and compares the sum of the
result with the first one. A changed value points to an unstable card (power,
heat, memory). Watch temperature and power with nvidia-smi while it runs.
"""
import os
import sys
import threading
import time

os.environ.setdefault("CUDA_DEVICE_ORDER", "PCI_BUS_ID")

import torch

SECONDS = int(sys.argv[1]) if len(sys.argv) > 1 else 240
results = {}


def work(index: int) -> None:
    dev = torch.device(f"cuda:{index}")
    gen = torch.Generator(device=dev).manual_seed(7)
    a = torch.randn(8192, 8192, device=dev, dtype=torch.float16, generator=gen)
    b = torch.randn(8192, 8192, device=dev, dtype=torch.float16, generator=gen)
    reference = (a @ b).float().sum().item()
    checks = mismatches = 0
    end = time.time() + SECONDS
    while time.time() < end:
        for _ in range(20):
            c = a @ b
        torch.cuda.synchronize(dev)
        if c.float().sum().item() != reference:
            mismatches += 1
        checks += 1
    results[index] = (checks, mismatches)


threads = [threading.Thread(target=work, args=(i,)) for i in range(torch.cuda.device_count())]
for t in threads:
    t.start()
for t in threads:
    t.join()
for i, (checks, mismatches) in sorted(results.items()):
    print(f"GPU{i} {torch.cuda.get_device_name(i)}: {checks} checks, {mismatches} mismatches")
