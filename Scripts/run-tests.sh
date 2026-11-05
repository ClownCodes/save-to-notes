#!/bin/bash
set -euo pipefail

ARGS=(--disable-sandbox)
if [[ -n "${SWIFT_SDK_PATH:-}" ]]; then ARGS+=(--sdk "$SWIFT_SDK_PATH"); fi
if [[ -n "${SWIFT_CACHE_PATH:-}" ]]; then ARGS+=(--cache-path "$SWIFT_CACHE_PATH"); fi
if [[ -n "${SWIFT_SCRATCH_PATH:-}" ]]; then ARGS+=(--scratch-path "$SWIFT_SCRATCH_PATH"); fi
swift run "${ARGS[@]}" SaveToNotesTests
