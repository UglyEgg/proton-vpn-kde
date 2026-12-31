#!/usr/bin/bash
# SPDX-FileCopyrightText: 2026 Plasma VPN contributors
# SPDX-License-Identifier: GPL-3.0-or-later

set -euo pipefail
set +x
shopt -s nullglob
umask 077

if (( $# != 4 )); then
    echo 'Usage: sign-bundle.sh RPM_ARTIFACT_DIR OUTPUT_DIR SOURCE_COMMIT PRIMARY_FINGERPRINT' >&2
    exit 2
fi
input="$(realpath -e "$1")"
output="$(realpath -m "$2")"
commit="$3"
primary="$4"
[[ $commit =~ ^[0-9a-f]{40}$ && $primary =~ ^[A-F0-9]{40}$ ]]
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
stage="$(mktemp -d /tmp/plasma-vpn-fedora45-sign.XXXXXX)"
export GNUPGHOME="$stage/gnupg"
mkdir -m 0700 "$GNUPGHOME"
trap 'gpgconf --homedir "$stage/gnupg" --kill gpg-agent || true; rm -rf -- "$stage"' EXIT

client=("$input"/proton-vpn-kde-[0-9]*.fc45.x86_64.rpm)
core=("$input"/python3-proton-vpn-api-core-*.fc45.x86_64.rpm)
keyring=("$input"/python3-proton-keyring-linux-*.fc45.noarch.rpm)
all=("$input"/*.rpm)
if (( ${#client[@]} != 1 || ${#core[@]} != 1 || ${#keyring[@]} != 1 || ${#all[@]} != 3 )); then
    echo 'Expected exactly the three Fedora 45 binary RPMs' >&2
    exit 1
fi
(cd "$input" && sha256sum -- *.rpm | cmp - SHA256SUMS)
source_commit="$(rpm2cpio "${client[0]}" | cpio --quiet -i --to-stdout ./usr/share/doc/proton-vpn-kde/SOURCE_COMMIT)"
if [[ "$source_commit" != "$commit" ]]; then
    echo 'Client RPM does not match the dispatched source commit' >&2
    exit 1
fi

printf '%s\n' "${FEDORA45_SIGNING_SUBKEY:?Configure the protected signing subkey}" > "$stage/secret-key"
printf '%s\n' "${FEDORA45_SIGNING_PASSPHRASE:?Configure the signing subkey passphrase}" > "$stage/passphrase"
unset FEDORA45_SIGNING_SUBKEY FEDORA45_SIGNING_PASSPHRASE
gpg --batch --import "$stage/secret-key"
rm -- "$stage/secret-key"
secret_keys="$(gpg --batch --with-colons --fingerprint --fingerprint --list-secret-keys)"
# GPG lists a missing primary secret as "#" and an available secret as "+".
subkey="$(awk -F: -v primary="$primary" '
    $1 == "sec" { primaries++; if ($15 != "#") bad = 1; entity = "sec" }
    $1 == "ssb" {
        entity = ""
        if ($15 == "+") {
            available++
            if ($12 ~ /s/) entity = "ssb"
        }
    }
    $1 == "fpr" && entity == "sec" { if ($10 != primary) bad = 1; entity = "" }
    $1 == "fpr" && entity == "ssb" { signing = $10; entity = "" }
    END {
        if (bad || primaries != 1 || available != 1 || signing == "") exit 1
        print signing
    }' <<< "$secret_keys")" || {
    echo 'Expected one signing subkey of the pinned release key, with no primary secret' >&2
    exit 1
}
[[ $subkey =~ ^[A-F0-9]{40}$ ]]

install -m 0644 -t "$stage" "${all[@]}"
for package in "$stage"/*.rpm; do
    rpmsign --define "_gpg_sign_cmd_extra_args --batch --no-tty --pinentry-mode loopback --passphrase-file $stage/passphrase" \
        --key-id="$subkey!" --addsign "$package"
done
gpg --batch --armor --export "$primary" > "$stage/uglyegg-release-key.asc"
gpgconf --kill gpg-agent
rm -rf -- "$GNUPGHOME" "$stage/passphrase"
unset GNUPGHOME

builder="$project_dir/packaging/fedora/bundle-fedora45.sh"
args=("$stage/uglyegg-release-key.asc" "$stage/${client[0]##*/}" "$stage/${core[0]##*/}" "$stage/${keyring[0]##*/}")
archive="$("$builder" "$stage/bundle" "${args[@]}" | tail -n 1)"
repeat="$("$builder" "$stage/repeat" "${args[@]}" | tail -n 1)"
cmp "$archive" "$repeat"
mkdir "$stage/extracted" "$stage/rpmdb"
tar -xzf "$archive" --strip-components=1 -C "$stage/extracted"
(
    cd "$stage/extracted"
    sha256sum --strict -c SHA256SUMS
    rpmkeys --dbpath "$stage/rpmdb" --import uglyegg-release-key.asc
    rpmkeys --dbpath "$stage/rpmdb" --define '_pkgverify_level all' --checksig ./*.rpm
)
mkdir -p "$output"
install -m 0644 "$archive" "$output/"
(cd "$output" && sha256sum -- "${archive##*/}")
