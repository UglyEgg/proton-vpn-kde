# Fedora packaging

Fedora 44 and Fedora 45 have passed Plasma desktop acceptance. The client neither conflicts
with nor obsoletes Proton's GTK client, but concurrent frontends against one
session are unsupported. Exact component floors and validation tiers belong
in [Compatibility](../../docs/COMPATIBILITY.md).

## Package boundary

The spec owns dependencies and installed paths. Native dependencies are Qt 6,
KDE Frameworks 6, Kirigami, and OpenSSL 3; the adapter uses system Python and
packaged Proton modules, not a user virtual environment.

Install the client with the independently packaged
[keyring](keyring-overlay/README.md) and [API-Core](api-core-overlay/README.md)
overlays. Their explicit capabilities prevent incompatible stock replacements.
The client never writes Proton-owned files outside package ownership.

Proton Core's `NetworkManager-openvpn-gnome` dependency is retained; the
frontend does not use its GTK editor. Removing an upstream dependency requires
separate runtime evidence.

## Build

Prepare a fresh RPM top directory from the exact clean release tag:

```bash
version="$(sed -n 's/^Version:[[:space:]]*//p' \
    packaging/fedora/proton-vpn-kde.spec | head -n 1)"
topdir="$PWD/build-release"
packaging/fedora/prepare-rpmbuild-tree.sh \
    "$topdir" "$PWD/packaging/fedora/proton-vpn-kde.spec" "v${version}"
rpmbuild \
    --define "_topdir $topdir" \
    --define "_tmppath $topdir/TMP" \
    -ba "$topdir/SPECS/proton-vpn-kde.spec"
```

Use an exact signed commit for an untagged candidate and retain its identity.
Overlay rebuild commands live in their package guides. Release CI and signing
are specified in [Releasing](../../docs/RELEASING.md).

Without `kf6-kstatusnotifieritem-devel`, the explicit Qt tray fallback is:

```bash
rpmbuild \
    --define "_topdir $topdir" \
    --define "_tmppath $topdir/TMP" \
    -ba --without kstatusnotifier "$topdir/SPECS/proton-vpn-kde.spec"
```

The spec fixes libexec layout and requires Mypy, backend coverage, and CTest in
`%check`. Community reporting/telemetry capabilities are disabled. Skipping
`%check` is not a release build.

Resource timestamps derive from the normalized `.source-commit` epoch, not the
day-resolution RPM changelog. This preserves reproducibility and same-day QML
cache invalidation.

### Fedora 45 install bundle

Build the client and both overlays in a Fedora 45 build root. The qualified
0.14.5 set uses Python 3.15 and Proton VPN daemon 0.13.8. Validate the matching
dependencies and the RPM checks in that root. RPM CI currently builds Fedora 44.

After signing the three binary RPMs, run
`packaging/fedora/bundle-fedora45.sh OUTPUT_DIR RELEASE_PUBLIC_KEY CLIENT_RPM CORE_RPM KEYRING_RPM`.
Use the trusted release public key. The builder verifies all three signatures
in a temporary RPM keyring and writes one deterministic install archive with
the release key, checksums, and `INSTALL.txt`. Verify the archive from a clean
extraction before publication.

#### GitHub Actions

Set up the [`fedora45-signing` environment](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
with deployment limited to the `main` branch and a required reviewer. Add two
environment secrets:

- `FEDORA45_SIGNING_SUBKEY` contains the armored secret export of one
  dedicated signing subkey under the published release key, with only a stub
  for the primary secret. Keep the primary secret key offline.
- `FEDORA45_SIGNING_PASSPHRASE` contains that subkey's passphrase.

Run **Actions → Fedora 45 signed bundle → Run workflow** on `main`. The
first job builds and checks all three RPMs without signing credentials.
Approve the environment job to sign those exact binaries. It checks the
client source commit, pins the release key's primary fingerprint, compares
two archives built from the same signed inputs, then verifies the extracted
checksums and RPM signatures. Download the single `*-install.tar.gz` from
the signed workflow artifact.

This workflow runs only on manual dispatch. Publishing the bundle is a
separate step.

## Installed integration

The payload includes Control Center/agent/backend launchers, matching user units
and D-Bus activation, KRunner/KCM plugins, notifications, translations, icons,
licenses, and documentation. Paths must remain root-owned with standard SELinux
labels; no setuid binary or custom SELinux policy is expected.

Service identity and environment enforcement are specified in
[Hardening](../../docs/HARDENING.md). Inspect ownership in RPM metadata; a
workstation sandbox UID/GID mapping is not evidence of a payload defect.

Runtime notes:

- Restart KRunner after upgrades if it has not discovered the new plugin.
- The KCM stores Plasma preferences; Core owns VPN settings.
- KGlobalAccel actions are unbound until the user assigns them.
- KService owns split-tunnel application discovery.
- An idle disconnected backend may exit while the agent remains resident.

Package policy and installed acceptance are release gates, not inferred from
successful compilation.
