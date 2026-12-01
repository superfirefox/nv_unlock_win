# RTX 3060 12 GB on a legacy AMD 990FX board (Windows 10)

Community result for a Gigabyte GeForce RTX 3060 12 GB LHR on an ASUS Sabertooth
990FX R2.0 with an AMD FX-8320, running Windows 10 LTSC 21H2. The loader unlocks
the card (`GA102 FEAT UNLOCKED`, `SS0=0x88888888`, `SS1=0x8`,
`PLM=0xffffffff`), but on this AMI firmware the usual post-FLR GOP reconnect
hangs. `reconnect_mode=none_stub` gets Windows past the handoff.

The same board now also unlocks a second card, an RTX 3070 Ti 16 GB
(`10de:2482`), together with the RTX 3060: see
[Second GPU](#second-gpu-rtx-3070-ti-on-the-same-board).

This is not a universal fix. It is one verified combination. Read the
[warnings](#warnings) before trying it.

Back to the main [README](../../README.md). Summaries: [Italiano](README.it.md) ·
[Magyar](README.hu.md).

## Hardware

| Component | Detail |
| --- | --- |
| Motherboard | ASUS Sabertooth 990FX R2.0, BIOS 2901 (AMI UEFI) |
| CPU | AMD FX-8320 |
| GPU | Gigabyte GeForce RTX 3060 12 GB LHR, `10de:2504` |
| VBIOS | `94.06.2f.40.95` |
| OS | Windows 10 LTSC 21H2 |
| Driver | 621.24 |
| Loader | Ampere build of this tree (`0.2.14` plus the `reconnect_mode` work) |
| Boot media | FAT32 USB stick, booted in UEFI mode |

The RTX 3060 is the only GPU in the machine. There is no integrated GPU and no
second graphics card, so the loader cannot leave the console on another
adapter.

## Symptom

The unlock itself succeeds. The loader reads the feature registers and writes
the new values. The log then shows the FLR and the expected selectors:

```
GA102 FEAT UNLOCKED
SS0=0x88888888 SS1=0x8 PLM=0xffffffff
PCIe FLR complete: identity=0x250410de
post-FLR: ... SS0=0x88888888 SS1=0x8 PLM=0xffffffff
```

After the FLR the loader disconnects the GPU display children and tries to
reconnect the GOP so it can hand the machine to Windows. On this board that
call never returns:

- `reconnect_mode=recursive` (the default): the last line in the log is
  `post-FLR: step1 ConnectController GPU recursive=TRUE begin`, sometimes
  `post-FLR: step2 connect GOP child ... begin`, sometimes
  `post-FLR: rebind ConOut ... begin`. The machine appears frozen and needs a
  power cycle.
- `reconnect_mode=nonrecursive`: the same place. It is not the recursive walk;
  the first `ConnectController` on the GPU is enough to hang.
- `reconnect_mode=none`: no reconnect, but the loader clears `gST->ConOut`
  because the old console points at the disconnected GPU. Windows Boot Manager
  then does not start. The log stops after
  `chainload: StartImage preloaded Windows Boot Manager`, and Windows never
  logs kernel event 12.

So the unlock is fine; the fragile part is the firmware/console handoff after
the FLR. On this 2016 AMI firmware, both the recursive and the non-recursive
reconnect path can block inside the firmware's `ConnectController`.

## Fix: `reconnect_mode=none_stub`

`none_stub` does what `none` does (no `ConnectController`, no GOP on the RTX)
but installs a no-op `EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL` on a fresh handle and
points `gST->ConOut` and `gST->StdErr` to it. The system table CRC is
recomputed. Every stub function returns `EFI_SUCCESS`; the mode is valid
(80x25, mode 0). Windows Boot Manager receives a valid console instead of
`NULL`, and the loader auto-starts the first boot entry because there is no
visible console to draw the menu.

After the handoff the NVIDIA driver initializes the card. The screen can stay
black until it does. This is expected when there is no GOP for the unlocked
GPU; it is not a second POST.

`skip_flr` stays `0`. The crash is after the FLR, so skipping the FLR would
only change the test.

## BIOS and Windows settings

- **CSM:** disabled (UEFI only). The loader is an x64 EFI application and must
  be started through the UEFI path, not through the legacy compatibility path.
- **Secure Boot:** off, with **OS Type = Other OS** in the BIOS. The loader is
  unsigned.
- **Boot the USB stick in UEFI mode.** On this board the firmware boot menu
  usually prefixes the UEFI entry with `UEFI:`.
- **Windows Fast Startup:** off. A hybrid shutdown can carry a stale GPU state
  across a "reboot".
- Keep a Windows installation disc or a WinPE disk nearby before changing the
  boot configuration.

## Example `config.ini`

Copy this to `EFI\turing-unlock\config.ini` on the FAT32 stick. The loader
reads ASCII only.

```ini
# RTX 3060 12 GB LHR (10de:2504) on the 990FX board.
default=inject
timeout_sec=20
boot_timeout_sec=36
verbose=1
targets=all
skip_flr=0
reconnect_mode=none_stub
```

`targets=all` is fine with a single NVIDIA GPU. If another NVIDIA card is
present, use its exact PCI BDF (for example `targets=0000:01:00.0`) instead of
`all`. `default=inject` skips the menu; set `default=skip` for a first dry run
if you want to choose **Inject** by hand every time.

## Build and boot

From the repository root on Windows:

```powershell
# 1. Build the unsigned Ampere loader.
powershell -ExecutionPolicy Bypass -File .\tools\Build-GpuUnlockEfi.ps1 -Arch Ampere -Target RELEASE

# 2. Generate the Ampere firmware from the pinned NVIDIA 610.43.03 inputs.
powershell -ExecutionPolicy Bypass -File .\tools\Build-GpuUnlockFirmware.ps1 -Arch Ampere

# 3. Write the loader and firmware to a FAT32 USB stick.
powershell -ExecutionPolicy Bypass -File .\tools\New-GpuUnlockUsb.ps1 -DriveLetter H -Arch Ampere
```

Then:

1. Put `config.ini` at `EFI\turing-unlock\config.ini` on the stick.
2. Boot the stick in UEFI mode and choose **Inject** (or leave
   `default=inject`).
3. Wait. With no GOP the screen can stay black until the NVIDIA driver takes
   over. Do not power off during the first minute unless the machine is clearly
   stuck.

The loader modifies the GPU feature registers for the current boot only. It
does not write the VBIOS and does not change the internal EFI system partition
when you use the USB path.

## Benchmarks

Measured with `benchmarks/matmul_bench.py`: 8192 x 8192 matrix multiplication,
50 iterations, PyTorch 2.14.1+cu130, CUDA 13.0, driver 621.24. Baseline on
2026-11-27, unlocked on 2026-11-28. The unlocked column is the same card after
booting through `none_stub`.

| Workload | Stock (TFLOPS) | Unlocked (TFLOPS) | Change |
| --- | ---: | ---: | ---: |
| FP32 | 9.72 | 9.49 | -2.4% |
| TF32 | 13.59 | 23.74 | +74.7% |
| FP16, FP32 accumulate | 27.42 | 47.15 | +71.9% |
| FP16, FP16 accumulate | 27.47 | 47.11 | +71.5% |
| BF16 | 27.45 | 48.30 | +76.0% |

The unlocked run drew **166 W** and reached **57 °C**; the stock run drew
**129 W** and reached **50 °C**. The numerical error against an FP64 reference
is identical before and after:

| Workload | Relative error |
| --- | ---: |
| FP32 | 3.5063067317263205e-07 |
| TF32 | 0.00030875286352966404 |
| FP16, FP32 accumulate | 0.0005130414324897677 |
| FP16, FP16 accumulate | 0.0005130414324897677 |
| BF16 | 0.004272211531632257 |

FP32 stays flat (the small difference is run-to-run noise), while the tensor
paths roughly double. That is the expected signature of the feature unlock:
the card is not overclocked, it exposes the compute paths that were disabled.
These are single-run numbers on one card, not a guarantee for another sample.

Raw data and the script:

- [`benchmarks/baseline_matmul_20261127_0933.json`](benchmarks/baseline_matmul_20261127_0933.json)
- [`benchmarks/unlocked_matmul_20261128_0455.json`](benchmarks/unlocked_matmul_20261128_0455.json)
- [`benchmarks/matmul_bench.py`](benchmarks/matmul_bench.py)

The JSON files had the machine name removed. Run the benchmark with:

```powershell
python .\benchmarks\matmul_bench.py --out baseline.json
```

## Second GPU: RTX 3070 Ti on the same board

The machine later received a second card, a GeForce RTX 3070 Ti
(`10de:2482`, GA104). Both cards sit in the x16 slots: the RTX 3060 at
`0000:01:00.0` and the RTX 3070 Ti at `0000:06:00.0`. Both report an x16
link in `nvidia-smi`.

**Verified: unlock one card, leave the other stock.** With
`targets=0000:01:00.0` the loader unlocks only the RTX 3060 and skips the
other card. The relevant log lines (2026-12-01):

```
GA102 FEAT UNLOCKED
unlock 10de:2504 result=0
Skipping 0000:06:00.0 (not in targets)
feat 10de:2504 plm=0xffffffff ss0=0x88888888 ss1=0x8 ro=0x0
feat 10de:2482 plm=0xffffff8f ss0=0x11601114 ss1=0x7 ro=0x400080
Starting preloaded Windows Boot Manager...
```

Windows started through `none_stub`, and the driver ran both cards. Measured in
the same Windows session ([JSON](benchmarks/dualgpu_3060unlocked_3070ti_stock_20261201_2225.json)):

| Workload | RTX 3060 (unlocked) | RTX 3070 Ti (stock) |
| --- | ---: | ---: |
| FP32 | 9.20 | 13.92 |
| TF32 | 22.97 | 21.60 |
| FP16, FP32 accumulate | 45.68 | 42.97 |
| BF16 | 46.55 | 42.46 |

Under load the unlocked RTX 3060 reached 166 W of its 170 W limit, and the
stock RTX 3070 Ti reached 213 W of its 250 W limit. Each card stays within its
own power limit; the PSU must handle both cards at their limits at the same
time, unlocked or not.

**Not yet verified: unlocking both cards.** Upstream lists the RTX 3070 Ti
(`10de:2482`) as verified on another machine (FP16 GEMM +78%). On this board the
next test is:

```ini
targets=0000:01:00.0,0000:06:00.0
```

`targets` takes a comma-separated list of exact BDFs (up to 127 characters).

**First two-card attempt (2026-12-01): RTX 3060 unlocked, RTX 3070 Ti
failed cleanly.** The RTX 3060 unlocked as before. The RTX 3070 Ti stopped with
`unlock 10de:2482 result=-5` before any MMIO write, so its feature registers
stayed stock and Windows started normally with both cards:

```
Unlocking 0000:06:00.0 10de:2482 (Ampere)
turing_unlock ERROR: failure ...\Arch\Ampere\Unlock.c:1231 TuAmpereUnlockGpu error=-5
feat 10de:2482 plm=0xffffff8f ss0=0x11601114 ss1=0x7 ro=0x400080
```

The failing call is `TuPciEnableMmioMaster`: `PciIo->Attributes(Enable)` with
`EFI_PCI_DEVICE_ENABLE`, which also asks for legacy I/O decode. The second
GPU, behind its own bridge, most likely has no I/O window on this firmware, so
the whole request is refused. The loader now asks for memory decode and bus
master, adds I/O only when the device reports it as supported, and logs
`pci enable: current=... supported=... wanted=...`.

**Second attempt with that fix (2026-12-01): both cards unlocked.** The log
confirms the cause. The RTX 3060 supports I/O decode; the RTX 3070 Ti does not
(`0x100` is missing from its supported mask), so only memory and bus master are
requested for it:

```
Unlocking 0000:01:00.0 10de:2504 (Ampere)
pci enable: current=0x718 supported=0x800000000007077b wanted=0x700
GA102 FEAT UNLOCKED
unlock 10de:2504 result=0
Unlocking 0000:06:00.0 10de:2482 (Ampere)
pci enable: current=0x200 supported=0x8000000000070663 wanted=0x600
PCIe FLR complete: identity=0x248210de
GA102 FEAT UNLOCKED
unlock 10de:2482 result=0
inject finished status=0
feat 10de:2504 plm=0xffffffff ss0=0x88888888 ss1=0x8 ro=0x0
feat 10de:2482 plm=0xffffffff ss0=0x88888888 ss1=0x8 ro=0x0
```

Windows started through `none_stub` with both cards working. RTX 3070 Ti,
stock versus unlocked, same session conditions
([JSON](benchmarks/dualgpu_both_unlocked_20261201_2304.json)):

| Workload | Stock (TFLOPS) | Unlocked (TFLOPS) | Change |
| --- | ---: | ---: | ---: |
| FP32 | 13.92 | 13.99 | +0.5% |
| TF32 | 21.60 | 34.93 | +61.7% |
| FP16, FP32 accumulate | 42.97 | 69.55 | +61.9% |
| FP16, FP16 accumulate | 42.96 | 68.84 | +60.2% |
| BF16 | 42.46 | 67.14 | +58.1% |

The relative error against FP64 is identical before and after. The gain is
lower than the +78% upstream measured on a stock 8 GB RTX 3070 Ti. This card
is a 16 GB GDDR6 rework with a 250 W power limit, and it sat at that limit
during the run (about 1455 MHz under load), so the unlocked tensor path is
power-bound here.

**Stability:** 4 minutes with both cards at full FP16 load at the same time.
The same matrix product was checked about 1200 times (492 on the RTX 3060,
744 on the RTX 3070 Ti) with no differing result. There were no `nvlddmkm`
errors and no TDR events. Peak readings: RTX 3060 74.7 °C at 170 W, RTX 3070 Ti
61.8 °C at 250 W. The RTX 3060 runs warmer with a second card next to it than
alone (57 °C); watch case airflow.

### Power limit at boot (RTX 3070 Ti, 250 W to 270 W)

The unlocked RTX 3070 Ti sat at its 250 W default limit under load. Its VBIOS
allows up to 270 W (`power.max_limit`), and the card's product sheet lists
300 W with two 8-pin inputs, so 270 W stays inside the card's own range. The
limit is raised **in software with `nvidia-smi -pl`**; the VBIOS is not
modified. A software limit lasts until reboot, so a scheduled task applies it
again at every startup.

Scripts in [`scripts/`](scripts/):

| Script | What it does |
| --- | --- |
| [`Set-GpuPowerLimit.ps1`](scripts/Set-GpuPowerLimit.ps1) | Finds the GPU by PCI bus id, clamps the value to `power.max_limit`, applies it, logs before/after, exits non-zero on failure |
| [`Register-GpuPowerLimitTask.ps1`](scripts/Register-GpuPowerLimitTask.ps1) | Registers a task that runs the setter as SYSTEM one minute after every startup, and runs it once |
| [`Test-GpuPowerLimitTask.ps1`](scripts/Test-GpuPowerLimitTask.ps1) | Shows the task definition, its last result, the current limits and the log |

From an elevated PowerShell:

```powershell
# once: create the startup task (here: second GPU on bus 06:00.0, 270 W)
.\scripts\Register-GpuPowerLimitTask.ps1 -BusId 06:00.0 -Watts 270

# any time: check it (normal users cannot see SYSTEM tasks)
.\scripts\Test-GpuPowerLimitTask.ps1

# remove it (the default limit comes back after the next reboot)
schtasks /Delete /TN GpuPowerLimit /F
```

The log is `%ProgramData%\GpuPowerLimit\power_limit.log`. Verified on this
machine: task ready, runs as SYSTEM with a boot trigger and a one-minute delay,
last result `0`, and `nvidia-smi` reports 270 W of a 270 W maximum. A 75-second
load at 270 W reached 269.8 W and 58.8 °C at up to 1800 MHz, with no differing
results and no driver errors.

Power budget on this machine: an 850 W Platinum PSU for an FX-8320 (125 W),
an RTX 3060 (170 W limit) and an RTX 3070 Ti (270 W limit). Check your own PSU
before raising any limit.

`benchmarks/matmul_bench.py` now sets `CUDA_DEVICE_ORDER=PCI_BUS_ID`. Without
it, PyTorch orders the cards fastest-first while `nvidia-smi` orders them by
PCI bus, and the power and temperature readings end up on the wrong card.

## Firmware provenance and the extraction helper

Use only firmware that comes from NVIDIA. The Ampere path in this tree uses the
pinned 610.43.03 GA10x GSP image listed in
`firmware/ampere/artifacts-610.43.03.json`. The pinned package carries NVIDIA's
unmodified firmware files, and the SHA-256 pins the exact bytes. The GSP
SHA-256 is:

```
572373620a37418f24dc16b5031c39338778c3257e48e8408de9a57291b24f3a
```

If you prefer to start from NVIDIA's own `.run` package, use
[`scripts/extract_run_firmware.py`](scripts/extract_run_firmware.py). It opens
the makeself archive, reads the `skip=` line, and writes only the `gsp_*.bin`
and `LICENSE` members. It does **not** execute the installer and it does not
run any NVIDIA script:

```powershell
python -m pip install zstandard
python .\scripts\extract_run_firmware.py .\NVIDIA-Linux-x86_64-610.43.03.run .\out
```

The script prints the SHA-256 of every file it writes. Compare the GSP hash
with the value above before using it. Keep the NVIDIA license file with the
firmware; the firmware is NVIDIA's, not GPL. Do not use firmware downloaded
from a random forum or a pre-modified blob.

This repository does **not** ship NVIDIA firmware (`*.bin`), the NVIDIA
license, the Windows driver, or compiled `.efi` files. Build or extract them
yourself.

## The EDK2 incremental-build bug

The first builds after changing `TU_CONFIG` produced confusing behavior:
`skip_flr=0` was read as `skip_flr=1`. The cause was an EDK2 incremental build
that kept a stale `Unlock.obj` built from `Unlock.c`. The build did not track
the header dependency, so an object compiled against the old struct layout was
linked into the new loader. The stale object read the `Verbose` byte
(offset 24, value 1) where it expected `SkipFlr`, which is exactly the `0` to
`1` flip.

The tree now handles this in two ways:

- `tools/Build-GpuUnlockEfi.ps1` hashes every `GpuUnlockPkg` input (`.c`, `.h`,
  `.inf`, `.dec`, `.dsc`). When the hash changes, it forces a full recompile
  and then fails the build if any `.obj` is older than the newest input.
- `tests/ConfigLayout.c` and `tests/Test-ConfigLayout.ps1` lock the field
  offsets. New fields must be appended, never inserted in the middle.

If you change `TU_CONFIG`, run the layout test and use a full rebuild. Do not
trust an incremental build after a header change.

## Warnings

- **Hardware is at your own risk.** A failed FLR, a bad firmware image, or a
  power loss during the procedure can leave the card or the board in a state
  that needs recovery. Keep a backup and a way to boot another system.
- **The card draws more power.** In this benchmark it went from about 129 W to
  166 W, and the temperature rose from about 50 °C to 57 °C. Make sure the PSU
  and the cooling can handle it.
- **The unlock is session-only.** A reboot or power-off clears it. A TDR or
  another FLR can clear it too. Run the loader again after a cold boot.
- **Use official NVIDIA firmware only.** Extract it locally from an official
  package and verify the SHA-256. Do not redistribute NVIDIA firmware unless
  the license allows it.
- **This is a single-board result.** Other 990FX boards, other BIOS versions,
  or other VBIOS versions may behave differently. The `none_stub` path was
  found with a single GPU. With two cards (RTX 3060 + RTX 3070 Ti) unlocking
  one or both is verified on this board, with the PCI enable fix (see
  [Second GPU](#second-gpu-rtx-3070-ti-on-the-same-board)).
- **Secure Boot must be off.** The loader is unsigned. Do not disable the
  platform protections permanently; re-enable them when you are done testing.
- **Do not use this on a laptop or on a GPU that drives the only display
  without a recovery plan.**

## Files in this directory

| File | Purpose |
| --- | --- |
| `README.md` | This technical note |
| `README.it.md` | Plain Italian summary |
| `README.hu.md` | Plain Hungarian summary |
| `config.example.ini` | Copy-ready loader configuration |
| `benchmarks/matmul_bench.py` | Reproducible matmul benchmark |
| `benchmarks/baseline_matmul_20261127_0933.json` | Stock measurements |
| `benchmarks/unlocked_matmul_20261128_0455.json` | Unlocked measurements |
| `benchmarks/dualgpu_3060unlocked_3070ti_stock_20261201_2225.json` | Two cards: RTX 3060 unlocked, RTX 3070 Ti stock |
| `benchmarks/dualgpu_both_unlocked_20261201_2304.json` | Two cards: both unlocked |
| `scripts/extract_run_firmware.py` | Safe extraction from an official `.run` |
| `scripts/gpu_restart.ps1` | Generic `pnputil` device restart helper |
| `scripts/Set-GpuPowerLimit.ps1` | Set one GPU's power limit (software, clamped to the VBIOS maximum) |
| `scripts/Register-GpuPowerLimitTask.ps1` | Apply that limit at every startup (scheduled task, SYSTEM) |
| `scripts/Test-GpuPowerLimitTask.ps1` | Check the task, its last result and the current limits |
| `benchmarks/stress_dual.py` | Load every GPU at once and check that results stay identical |

## Credits and license

This work is a fork of
[mirabarukaso/nv_unlock_win](https://github.com/mirabarukaso/nv_unlock_win),
licensed under **GPL-2.0-only**. The loader, the Ampere/Ada unlock paths, and
the original documentation come from that project and its upstream sources;
see [`LICENSE`](../../LICENSE) and [`NOTICE`](../../NOTICE).

The notes, benchmark script, and helper scripts in this directory are released
under the same **GPL-2.0-only** license. NVIDIA firmware and the NVIDIA driver
remain under NVIDIA's own license and are not part of this repository.
