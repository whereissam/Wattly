#!/bin/bash
# Build the Rust SMC static library before Swift compilation.
# Usage: ./scripts/build-rust.sh [--debug]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
RUST_DIR="$PROJECT_ROOT/rust/smc"

if [ "${1:-}" = "--debug" ]; then
    echo "Building Rust SMC library (debug)..."
    cargo build --manifest-path "$RUST_DIR/Cargo.toml"
else
    echo "Building Rust SMC library (release)..."
    cargo build --manifest-path "$RUST_DIR/Cargo.toml" --release
fi

echo "Done."
