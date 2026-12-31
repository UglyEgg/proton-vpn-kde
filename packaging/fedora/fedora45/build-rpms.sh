#!/usr/bin/bash
# SPDX-FileCopyrightText: 2026 Plasma VPN contributors
# SPDX-License-Identifier: GPL-3.0-or-later

set -euo pipefail
shopt -s nullglob
# Build outputs are unsigned here. Vendor and final bundle checks remain strict.
export PLASMA_VPN_UNSIGNED_RPM_BUILD=1

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
output_dir="${1:?Usage: build-rpms.sh EMPTY_OUTPUT_DIR}"
mkdir -p "$output_dir"
if [[ -n $(find "$output_dir" -mindepth 1 -print -quit) ]]; then
    echo 'RPM artifact directory must be empty' >&2
    exit 1
fi
output_dir="$(realpath "$output_dir")"
if [[ $(rpm -E '%{fedora} %{_arch}') != '45 x86_64' ]]; then
    echo 'Fedora 45 x86_64 is required' >&2
    exit 1
fi

stage="$(mktemp -d)"
trap 'rm -rf -- "$stage"' EXIT
cd "$project_dir"

# Reuse the Core builder with Fedora 45's pinned vendor payload and Python paths.
# The builder checks the adapted patches against the Fedora 45 manifest.
shared=packaging/fedora/api-core-overlay
recipe="$stage/packaging/fedora/api-core-overlay"
mkdir -p "$recipe/patches" "$recipe/tests"
ln -s "$project_dir/scripts" "$stage/scripts"
install -m 0755 "$shared/build_overlay_rpm.sh" "$recipe/"
install -m 0644 packaging/fedora/fedora45/overlay-manifest.json{,.license} "$recipe/"
for file in "$shared"/patches/*.patch "$shared"/tests/test_{killswitch_activation,killswitch_route_monitor,server_cache}.py; do
    relative="${file#"$shared/"}"
    sed 's@usr/lib64/python3\.14/site-packages@usr/lib64/python3.15/site-packages@g' "$file" > "$recipe/$relative"
done
sed 's@usr/lib64/python3\.14/@usr/lib64/python3.15/@g' "$shared/rebuild_overlay.py" > "$recipe/rebuild_overlay.py"
chmod 0755 "$recipe/rebuild_overlay.py"
spec=python3-proton-vpn-api-core-overlay.spec
sed -e 's/fc44/fc45/g' -e 's/fedora-44/fedora-45/g' \
    -e 's/python3\.14/python3.15/g' -e 's/python3\\\.14/python3\\.15/g' \
    "$shared/$spec" > "$recipe/$spec"

"$recipe/build_overlay_rpm.sh" "${FEDORA45_VENDOR_CORE_RPM:-}" "$stage/core" "${FEDORA45_VENDOR_KEY:-}"
packaging/fedora/keyring-overlay/build_overlay_rpm.sh "${FEDORA45_KEYRING_ARCHIVE:-}" "$stage/keyring"
packaging/fedora/prepare-rpmbuild-tree.sh "$stage/client"
rpmbuild --define "_topdir $stage/client" --define "_tmppath $stage/client/TMP" \
    --define '_smp_build_ncpus 2' --define '_smp_ncpus_max 2' \
    -ba "$stage/client/SPECS/proton-vpn-kde.spec"

client=("$stage"/client/RPMS/x86_64/proton-vpn-kde-[0-9]*.rpm)
source=("$stage"/client/SRPMS/proton-vpn-kde-*.src.rpm)
core=("$stage"/core/RPMS/x86_64/python3-proton-vpn-api-core-*.rpm)
keyring=("$stage"/keyring/RPMS/noarch/python3-proton-keyring-linux-*.rpm)
if (( ${#client[@]} != 1 || ${#source[@]} != 1 || ${#core[@]} != 1 || ${#keyring[@]} != 1 )); then
    echo 'Expected one client RPM/SRPM and one binary RPM per overlay' >&2
    exit 1
fi
scripts/check-rpm-artifact.sh "${client[0]}" "${source[0]}"
install -m 0644 -t "$output_dir" "${client[0]}" "${core[0]}" "${keyring[0]}"
(cd "$output_dir" && sha256sum -- *.rpm > SHA256SUMS)
