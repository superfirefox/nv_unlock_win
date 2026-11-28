/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef TU_CONFIG_H
#define TU_CONFIG_H

#include <Uefi.h>

#define TU_LOADER_MAGIC        "TURING_UNLOCK_LOADER_v1"
#define TU_LOADER_VERSION      "0.2.14"

#if defined(TU_BUILD_ARCH_TURING)
# if defined(TU_BUILD_ARCH_AMPERE) || defined(TU_BUILD_ARCH_ADA)
#  error "Build a single GPU architecture (Turing, Ampere, or Ada)."
# endif
#define TU_BUILD_ARCH_NAME     "Turing"
#elif defined(TU_BUILD_ARCH_AMPERE)
# if defined(TU_BUILD_ARCH_ADA)
#  error "Build a single GPU architecture (Turing, Ampere, or Ada)."
# endif
#define TU_BUILD_ARCH_NAME     "Ampere"
#elif defined(TU_BUILD_ARCH_ADA)
#define TU_BUILD_ARCH_NAME     "Ada"
#else
# error "Set GPU_UNLOCK_ARCH to TURING, AMPERE, or ADA (tools/Build-GpuUnlockEfi.ps1 -Arch)."
#endif
#define TU_DIR_NAME            L"\\EFI\\turing-unlock"
#define TU_CONFIG_NAME         L"\\EFI\\turing-unlock\\config.ini"
/* Fallback when the firmware clock cannot be read. A normal boot writes
 * \EFI\turing-unlock\unlock-YYYYMMDD-HHMMSS.log instead.
 */
#define TU_LOG_NAME            L"\\EFI\\turing-unlock\\unlock.log"
#define TU_USB_BOOT_MARK       L"\\EFI\\turing-unlock\\usb-boot"
#define TU_MS_BOOT_BACKUP      L"\\EFI\\turing-unlock\\bootmgfw_ms.efi"
#define TU_MS_BOOT_BACKUP_ALT  L"\\EFI\\Microsoft\\Boot\\bootmgfw_ms.efi"
#define TU_MS_BOOT_OFFICIAL    L"\\EFI\\Microsoft\\Boot\\bootmgfw.efi"
#define TU_FALLBACK_BOOT       L"\\EFI\\Boot\\bootx64.efi"
#define TU_FIRMWARE_DIR        L"\\EFI\\turing-unlock\\firmware"

typedef enum {
  TuActionSkip = 0,
  TuActionInject,
  TuActionEmergency
} TU_ACTION;

/*
 * What the loader does with the GPU after the FLR (reconnect_mode in
 * config.ini). Recursive is the historical ConnectController(..., TRUE)
 * behaviour and stays the default.
 */
typedef enum {
  TuReconnectRecursive = 0,
  TuReconnectNonRecursive,
  TuReconnectNone,
  /*
   * Like none (no ConnectController, no GOP), but gST->ConOut/StdErr point at
   * an installed no-op EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL instead of NULL.
   * Windows Boot Manager is documented to dereference ConOut; a NULL there
   * stops the handoff before the kernel. The old none stays unchanged.
   */
  TuReconnectNoneStub
} TU_RECONNECT_MODE;

typedef struct {
  TU_ACTION    DefaultAction;
  UINTN        TimeoutSec;
  BOOLEAN      Verbose;
  BOOLEAN      NoChainload;
  BOOLEAN      ForceInject;
  BOOLEAN      ForceSkip;
  BOOLEAN      Rtx4080Experimental;
  BOOLEAN      Ad103Experimental;
  BOOLEAN      Ad106Experimental;
  BOOLEAN      Rtx4090dExperimental;
  BOOLEAN      SkipFlr;
  CHAR8        Targets[128];
  /*
   * Append new fields here, never in the middle. The EDK2 incremental build
   * can keep an object compiled against an older TU_CONFIG (it does not track
   * header dependencies in this tree), and moving a field makes that object
   * read the wrong bytes. See tests/ConfigLayout.c and
   * tools/Build-GpuUnlockEfi.ps1 full rebuild on input change.
   */
  UINTN        BootTimeoutSec;
  /* Last field: appended after BootTimeoutSec so older objects keep their
   * offsets. 0 == TuReconnectRecursive, the pre-existing behaviour.
   */
  TU_RECONNECT_MODE  ReconnectMode;
} TU_CONFIG;

VOID
TuConfigInitDefaults (
  OUT TU_CONFIG  *Config
  );

/* Writes one "config: key=value" log line per key read from config.ini.
 * Call after TuLogInit: TuLogInit resets the log buffer.
 */
VOID
TuConfigLogValues (
  IN CONST TU_CONFIG  *Config
  );

EFI_STATUS
TuConfigLoad (
  IN EFI_HANDLE  ImageHandle,
  IN OUT TU_CONFIG  *Config
  );

EFI_STATUS
TuConfigParseLoadOptions (
  IN EFI_HANDLE     ImageHandle,
  IN OUT TU_CONFIG  *Config
  );

#endif
