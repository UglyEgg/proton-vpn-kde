#!/usr/bin/bash
# SPDX-FileCopyrightText: 2026 Plasma VPN contributors
# SPDX-License-Identifier: GPL-3.0-or-later

# Prepare standalone makepkg directories without duplicating shared patches.
set -euo pipefail
arch_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
output=${1:?Usage: stage.sh EMPTY_OUTPUT_DIR}
if [[ -e "$output" && -n "$(find "$output" -mindepth 1 -print -quit)" ]]; then
    echo 'Arch staging directory must be empty' >&2
    exit 1
fi
for target in client api-core keyring; do
    install -Dm644 "$arch_dir/$target/PKGBUILD" "$output/$target/PKGBUILD"
done
fedora_dir="$arch_dir/../fedora"
install -m644 -t "$output/api-core" "$fedora_dir"/api-core-overlay/patches/*.patch \
    "$fedora_dir/api-core-overlay/rebuild_overlay.py" \
    "$fedora_dir"/api-core-overlay/tests/test_killswitch_{activation,route_monitor}.py
install -m644 -t "$output/keyring" "$fedora_dir"/keyring-overlay/patches/*.patch
