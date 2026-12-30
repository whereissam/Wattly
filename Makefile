# Wattly build entry points. The Swift package links a Rust static library
# (rust/smc), so it has to be built first; these targets do that for you.

RUST_LIB := rust/smc/target/release/libsmc_rust.a

.PHONY: all rust build test app clean

all: build

rust: $(RUST_LIB)

$(RUST_LIB): rust/smc/Cargo.toml rust/smc/Cargo.lock rust/smc/build.rs $(wildcard rust/smc/src/*.rs)
	./scripts/build-rust.sh

build: rust
	swift build

test: rust
	cargo test --manifest-path rust/smc/Cargo.toml
	swift test

# Release .app bundle + DMG via xcodebuild (see scripts/build.sh for signing options)
app:
	./scripts/build.sh --release

clean:
	swift package clean
	cargo clean --manifest-path rust/smc/Cargo.toml
