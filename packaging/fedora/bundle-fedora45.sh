#!/usr/bin/bash
# SPDX-FileCopyrightText: 2026 Plasma VPN contributors
# SPDX-License-Identifier: GPL-3.0-or-later

set -euo pipefail
export LC_ALL=C
if (( $# != 5 )); then
    echo 'Usage: bundle-fedora45.sh OUTPUT_DIR RELEASE_PUBLIC_KEY CLIENT_RPM CORE_RPM KEYRING_RPM' >&2
    exit 2
fi
output_dir=$1
release_key=$(realpath -e "$2")
client=$(realpath -e "$3")
core=$(realpath -e "$4")
keyring=$(realpath -e "$5")

mkdir -p "$output_dir"
output_dir=$(realpath -e "$output_dir")
stage=$(mktemp -d "$output_dir/.fedora45-bundle.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
mkdir -m 0700 "$stage/gnupg" "$stage/rpmdb"
install -m 0644 "$release_key" "$stage/uglyegg-release-key.asc"
key_info=$(gpg --batch --no-options --homedir "$stage/gnupg" \
    --with-colons --show-keys "$stage/uglyegg-release-key.asc")
if [[ $(awk -F: '$1=="pub" {count++} END {print count+0}' <<<"$key_info") != 1 ]]; then
    echo 'Provide exactly one trusted release public key' >&2
    exit 1
fi
fingerprint=$(awk -F: '$1=="fpr" {print $10; exit}' <<<"$key_info")
[[ $fingerprint =~ ^[A-F0-9]{40}$ ]]
rpmkeys --dbpath "$stage/rpmdb" --import "$stage/uglyegg-release-key.asc"

# Verify the copies that will be archived, using only the supplied release key.
mkdir -m 0755 "$stage/packages"
install -m 0644 -t "$stage/packages" "$client" "$core" "$keyring"
client="$stage/packages/${client##*/}"
core="$stage/packages/${core##*/}"
keyring="$stage/packages/${keyring##*/}"
rpmkeys --dbpath "$stage/rpmdb" --define '_pkgverify_level all' \
    --checksig "$client" "$core" "$keyring"

assert_binary() {
    local path=$1 name=$2 arch=$3
    local actual_name version release actual_arch source
    read -r actual_name version release actual_arch source < <(
        rpm -qp --qf '%{NAME} %{VERSION} %{RELEASE} %{ARCH} %{SOURCERPM}\n' "$path"
    )
    if [[ $actual_name != "$name" || $release != *.fc45 || $actual_arch != "$arch" ||
          $source == '(none)' || ${path##*/} != "$name-$version-$release.$arch.rpm" ]]; then
        echo "Wrong Fedora 45 binary package: $path" >&2
        exit 1
    fi
}

assert_binary "$client" proton-vpn-kde x86_64
assert_binary "$core" python3-proton-vpn-api-core x86_64
assert_binary "$keyring" python3-proton-keyring-linux noarch
for overlay in "$core" "$keyring"; do
    rpm -qp --requires "$overlay" | grep -Fx 'python(abi) = 3.15' >/dev/null
done
rpm -qp --requires "$client" | grep -Fx 'proton-vpn-daemon = 0.13.8' >/dev/null
rpm -qp --provides "$core" | grep -Fx 'proton-vpn-api-core-plasma-protun-secret = 1' >/dev/null
rpm -qp --provides "$keyring" | grep -Fx 'proton-keyring-secret-service-owner-pinned = 1' >/dev/null

version=$(rpm -qp --qf '%{VERSION}' "$client")
[[ $version =~ ^[0-9][0-9A-Za-z._+~^]*$ ]]
name="Plasma-VPN-$version-Fedora-45-x86_64"
archive="$output_dir/$name-install.tar.gz"
if [[ -e "$archive" ]]; then
    echo "Bundle already exists: $archive" >&2
    exit 1
fi
folder="$stage/$name"
mv -- "$stage/packages" "$folder"
mv -- "$stage/uglyegg-release-key.asc" "$folder/"
(cd "$folder" && sha256sum -- *.rpm uglyegg-release-key.asc > SHA256SUMS)
cat > "$folder/INSTALL.txt" <<GUIDE
Plasma VPN $version for Fedora 45 (x86_64)

Extract the archive and open a terminal in the extracted folder.
Run sha256sum -c SHA256SUMS to check the files.
Before importing the Plasma VPN release key, compare its fingerprint
with the key published on the project's GitHub release page:

gpg --show-keys --with-fingerprint uglyegg-release-key.asc
Plasma VPN release key fingerprint: $fingerprint
sudo rpmkeys --import uglyegg-release-key.asc

Disconnect and quit any running VPN client before upgrading.
Install the client and both overlays in one transaction:

sudo dnf --repofrompath=plasma-vpn-proton45,https://repo.protonvpn.com/fedora-45-stable --setopt=plasma-vpn-proton45.gpgcheck=1 --setopt=plasma-vpn-proton45.gpgkey=https://repo.protonvpn.com/fedora-45-stable/public_key.asc --setopt=localpkg_gpgcheck=1 --setopt=install_weak_deps=False install ./${client##*/} ./${core##*/} ./${keyring##*/}

DNF installs all three local packages together and obtains required Proton
dependencies from Proton's Fedora 45 repository for this transaction.
If asked to trust the Proton repository key, check the fingerprint:
D3AA 11B3 B1BF B96D F3CA 26A2 D59C E240 EB3E E0B0

Launch Plasma VPN from the applications menu. Use the Secret Service
provider already configured for your desktop session.
GUIDE
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 \
    --mode='u+rwX,go+rX,go-w' -C "$stage" -cf - "$name" |
    gzip -n > "$stage/bundle.tar.gz"
chmod 0644 "$stage/bundle.tar.gz"
ln -T -- "$stage/bundle.tar.gz" "$archive"
printf '%s\n' "$archive"
