#!/usr/bin/bash
# SPDX-FileCopyrightText: 2026 Plasma VPN contributors
# SPDX-License-Identifier: GPL-3.0-or-later

set -euo pipefail
if (( $# != 4 )); then
    echo 'Usage: bundle.sh OUTPUT_DIR CLIENT_PKG CORE_OVERLAY_PKG KEYRING_OVERLAY_PKG' >&2
    exit 2
fi

output_dir=$1
client=$(realpath -e "$2")
core=$(realpath -e "$3")
keyring=$(realpath -e "$4")

check_identity() {
    local file=$1 name=$2 arch=$3 info=$4 version
    version=$(sed -n 's/^pkgver = //p' <<<"$info")
    if [[ ! $version =~ ^[0-9][0-9A-Za-z.+_]*-[0-9]+$ ||
          ${file##*/} != "$name-$version-$arch.pkg.tar.zst" ]] ||
        ! grep -Fxq "pkgname = $name" <<<"$info" ||
        ! grep -Fxq "arch = $arch" <<<"$info"; then
        printf 'Unexpected Arch package identity: %s\n' "$file" >&2
        exit 1
    fi
}

client_info=$(bsdtar -xOf "$client" .PKGINFO)
core_info=$(bsdtar -xOf "$core" .PKGINFO)
keyring_info=$(bsdtar -xOf "$keyring" .PKGINFO)
check_identity "$client" proton-vpn-kde x86_64 "$client_info"
check_identity "$core" python-proton-vpn-api-core-plasmavpn x86_64 "$core_info"
check_identity "$keyring" python-proton-keyring-linux-plasmavpn any "$keyring_info"

grep -Fxq 'depend = proton-vpn-daemon=0.14.1' <<<"$client_info"
grep -Fxq 'depend = proton-vpn-api-core-plasma-protun-secret>=1' <<<"$client_info"
grep -Fxq 'depend = proton-keyring-secret-service-owner-pinned>=1' <<<"$client_info"
grep -Fxq 'provides = proton-vpn-api-core-plasma-protun-secret=1' <<<"$core_info"
grep -Fxq 'provides = proton-keyring-secret-service-owner-pinned=1' <<<"$keyring_info"
for info in "$core_info" "$keyring_info"; do
    grep -Fxq 'depend = python>=3.14' <<<"$info"
    grep -Fxq 'depend = python<3.15' <<<"$info"
done

version=$(sed -n 's/^pkgver = //p' <<<"$client_info")
name="Plasma-VPN-${version%-*}-Arch-Linux-x86_64"
mkdir -p "$output_dir"
output_dir=$(realpath -e "$output_dir")
archive="$output_dir/$name-install.tar.gz"
if [[ -e $archive ]]; then
    printf 'Bundle already exists: %s\n' "$archive" >&2
    exit 1
fi

stage=$(mktemp -d "$output_dir/.arch-bundle.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
folder="$stage/$name"
mkdir "$folder"
install -m 0644 -t "$folder" "$client" "$core" "$keyring"
signatures=()
for package in "$client" "$core" "$keyring"; do
    if [[ -f $package.sig ]]; then
        signatures+=("$package.sig")
    fi
done
signature_note='This local candidate contains unsigned packages.'
if (( ${#signatures[@]} != 0 )); then
    if (( ${#signatures[@]} != 3 )); then
        echo 'Provide detached signatures for all three packages or none' >&2
        exit 1
    fi
    install -m 0644 -t "$folder" "${signatures[@]}"
    signature_note='The three detached package signatures are included.'
fi
(cd "$folder" && sha256sum -- *.pkg.tar.zst "${signatures[@]##*/}" > SHA256SUMS)
cat > "$folder/INSTALL.txt" <<GUIDE
Plasma VPN ${version%-*} for Arch Linux x86_64

Qualified with the 2026-11-19 Arch Linux Archive snapshot, Python 3.14,
and Proton VPN daemon 0.14.1. Use a matching full system snapshot. The
three packages in this bundle depend on daemon 0.14.1 from Arch. It must
already be installed or available from the guest or system's configured
Arch repositories. Keep Pacman's dependency and signature checks enabled.
$signature_note

Disconnect and quit any running VPN client. Extract the bundle, open a
terminal in the extracted directory, and verify it with sha256sum -c SHA256SUMS.
Then install the client and both overlays in one transaction:

sudo pacman -U ./${client##*/} ./${core##*/} ./${keyring##*/}

If Pacman asks to replace the stock Core or keyring, confirm that it names
the corresponding Plasma VPN overlay in this bundle.

Launch Plasma VPN from the applications menu. Use the Secret Service
provider configured for your desktop. NetworkManager authorization follows
the system's existing policies.
GUIDE

tar --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 \
    -C "$stage" -cf - "$name" | gzip -n > "$stage/bundle.tar.gz"
mv -- "$stage/bundle.tar.gz" "$archive"
printf '%s\n' "$archive"
