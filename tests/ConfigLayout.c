// SPDX-License-Identifier: GPL-2.0-only
/*
 * Host-side layout regression test for TU_CONFIG (compile only, no link).
 *
 * Why: an EDK2 incremental build can keep an old object compiled against an
 * older TU_CONFIG. If a new field is inserted in the middle of the struct,
 * every field after it moves and the stale object reads the wrong bytes.
 * That is exactly how skip_flr=0 became skip_flr=1: a stale Ampere Unlock.obj
 * read Verbose (offset 24, value 1) where it expected SkipFlr.
 *
 * Rule enforced here: new fields go after Targets. Never insert in the middle.
 */
#include <Uefi.h>
#include "TuConfig.h"

_Static_assert (
  OFFSET_OF (TU_CONFIG, BootTimeoutSec) > OFFSET_OF (TU_CONFIG, Targets),
  "new TU_CONFIG fields must be appended after Targets (stale-object ABI)"
  );

_Static_assert (
  OFFSET_OF (TU_CONFIG, ReconnectMode) > OFFSET_OF (TU_CONFIG, BootTimeoutSec),
  "ReconnectMode must stay the last TU_CONFIG field (stale-object ABI)"
  );

_Static_assert (
  OFFSET_OF (TU_CONFIG, SkipFlr) < OFFSET_OF (TU_CONFIG, Targets),
  "SkipFlr must stay before Targets"
  );

_Static_assert (
  OFFSET_OF (TU_CONFIG, Targets) > OFFSET_OF (TU_CONFIG, SkipFlr),
  "Targets must stay after the boolean flags"
  );

/* x64 ABI lock: this is the offset the stale 27/11 Unlock.obj read while
 * looking for SkipFlr, landing on Verbose (verbose=1 -> skip_flr=1). Keep it. */
_Static_assert (
  OFFSET_OF (TU_CONFIG, SkipFlr) == 24,
  "SkipFlr offset changed: stale objects would read the wrong byte"
  );

int
ConfigLayoutProbe (
  VOID
  )
{
  return (int)sizeof (TU_CONFIG);
}
