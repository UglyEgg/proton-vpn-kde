#!/usr/bin/bash
# SPDX-FileCopyrightText: 2026 Plasma VPN contributors
# SPDX-License-Identifier: GPL-3.0-or-later

set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
baseline_commit="f0f6960bf7b5dcd176ef8e804d4d49a059e37a5f"

cd "$project_dir"

# A diff cannot seal untracked source. Require explicit staging before this
# gate is used locally; CI's clean checkout naturally satisfies the condition.
untracked_files="$(git ls-files --others --exclude-standard)"
if [[ -n "$untracked_files" ]]; then
    echo "Stage or remove untracked files before sealing the candidate:" >&2
    printf '  %s\n' "$untracked_files" >&2
    exit 1
fi

if ! git cat-file -e "${baseline_commit}^{commit}" 2>/dev/null; then
    echo "The published 0.13.0 baseline is unavailable: $baseline_commit" >&2
    echo "Fetch complete Git history before running this release gate." >&2
    exit 1
fi
if ! git merge-base --is-ancestor "$baseline_commit" HEAD; then
    echo "The candidate does not descend from published 0.13.0." >&2
    exit 1
fi

changed_files="$({
    git diff --no-renames --name-only --diff-filter=ACDMRTUXB \
        "$baseline_commit" HEAD
    git diff --no-renames --name-only --diff-filter=ACDMRTUXB
    git diff --cached --no-renames --name-only --diff-filter=ACDMRTUXB
} | LC_ALL=C sort -u)"

diff_hash() {
    git \
        -c color.ui=false \
        -c core.abbrev=40 \
        -c diff.algorithm=myers \
        -c diff.context=3 \
        -c diff.indentHeuristic=false \
        -c diff.mnemonicPrefix=false \
        -c diff.noprefix=false \
        -c diff.renames=false \
        diff --no-ext-diff --no-textconv --no-color --no-renames --binary \
        --full-index --abbrev=40 --diff-algorithm=myers \
        --no-indent-heuristic --unified=3 --src-prefix=a/ --dst-prefix=b/ \
        --output-indicator-new=+ --output-indicator-old=- \
        --output-indicator-context=' ' -O/dev/null \
        "$baseline_commit" -- "$@" | sha256sum | cut -d' ' -f1
}

assert_diff_hash() {
    local expected="$1"
    local label="$2"
    shift 2
    local actual
    actual="$(diff_hash "$@")"
    if [[ "$actual" != "$expected" ]]; then
        echo "The recorded reviewed $label delta changed:" >&2
        printf '  expected %s\n  actual   %s\n' "$expected" "$actual" >&2
        exit 1
    fi
}

violations=()
while IFS= read -r path; do
    [[ -n "$path" ]] || continue

    case "$path" in
        .github/workflows/ci.yml|CHANGELOG.md|CONTRIBUTING.md|README.md|\
        SECURITY.md|SUPPORT.md|THIRD_PARTY_NOTICES.md|docs/*|\
        packaging/fedora/README.md|packaging/fedora/api-core-overlay/README.md|\
        qml/*)
            ;;
        .github/workflows/deb.yml|debian/*|packaging/debian/*|packaging/arch/*|\
        .github/workflows/fedora45-bundle.yml|packaging/fedora/fedora45/*|\
        scripts/check-source-rpm-content.sh|\
        packaging/fedora/bundle-fedora45.sh|\
        scripts/check-static-analysis.sh|\
        scripts/create-release-artifact-manifest.py|\
        tests/xdg/menus/applications.menu)
            # Distribution packaging and hermetic package-test infrastructure.
            # Its own artifact, provenance, and transaction gates own this scope.
            ;;
        .editorconfig|.gitattributes|.gitignore|\
        CMakeLists.txt|.github/workflows/rpm.yml|kcm/CMakeLists.txt|\
        backend/pyproject.toml|backend/requirements-minimum.txt|\
        backend/proton-vpn-kde-backend.in|\
        backend/proton_vpn_kde_backend/__init__.py|\
        backend/proton_vpn_kde_backend/__main__.py|\
        backend/proton_vpn_kde_backend/_build_features.py.in|\
        backend/proton_vpn_kde_backend/adapters.py|\
        backend/proton_vpn_kde_backend/account_transition.py|\
        backend/proton_vpn_kde_backend/async_utils.py|\
        backend/proton_vpn_kde_backend/client_authorization.py|\
        backend/proton_vpn_kde_backend/controller.py|\
        backend/proton_vpn_kde_backend/core_servers.py|\
        backend/proton_vpn_kde_backend/core_settings.py|\
        backend/proton_vpn_kde_backend/demo_adapter.py|\
        backend/proton_vpn_kde_backend/core_compatibility.py|\
        backend/proton_vpn_kde_backend/core_snapshot.py|\
        backend/proton_vpn_kde_backend/core_support.py|\
        backend/proton_vpn_kde_backend/dbus_contract.py|\
        backend/proton_vpn_kde_backend/dbus_service.py|\
        backend/proton_vpn_kde_backend/errors.py|\
        backend/proton_vpn_kde_backend/features.py|\
        backend/proton_vpn_kde_backend/fido_interaction.py|\
        backend/proton_vpn_kde_backend/lifetime.py|\
        backend/proton_vpn_kde_backend/models.py|\
        backend/proton_vpn_kde_backend/packet_capture.py|\
        backend/proton_vpn_kde_backend/reconnector.py|\
        backend/proton_vpn_kde_backend/refresher_events.py|\
        backend/proton_vpn_kde_backend/secret_service_readiness.py|\
        backend/proton_vpn_kde_backend/snapshot_contract.py|\
        backend/proton_vpn_kde_backend/task_scope.py|\
        backend/tests/test_account_transition.py|\
        backend/tests/test_async_utils.py|\
        backend/tests/test_client_authorization.py|\
        backend/tests/test_controller.py|\
        backend/tests/core_fakes.py|backend/tests/test_fastest_failover.py|\
        backend/tests/test_core_lifecycle_conformance.py|\
        backend/tests/test_dbus_contract.py|\
        backend/tests/test_dbus_service.py|\
        backend/tests/test_lifetime.py|\
        backend/tests/test_main.py|\
        backend/tests/test_proton_core_adapter.py|\
        backend/tests/test_reconnector.py|\
        backend/tests/test_refresher_events.py|\
        backend/tests/test_secret_service_readiness.py|\
        backend/tests/test_secret_service_unlock.py|\
        backend/tests/test_startup_credential_recovery.py|\
        backend/tests/test_search_projection.py|\
        backend/tests/test_task_scope.py|\
        data/proton-vpn-kde-backend.service.in|\
        data/snapshot-schema-v1.json.license|data/snapshot-schema-v2.json|\
        data/snapshot-schema-v2.json.license|\
        data/dbus/quest.entropy.PlasmaVPN.Backend1.xml|\
        packaging/fedora/api-core-overlay/rebuild_overlay.py|\
        packaging/fedora/api-core-overlay/build_overlay_rpm.sh|\
        packaging/fedora/api-core-overlay/overlay-manifest.json|\
        packaging/fedora/api-core-overlay/overlay-manifest.json.license|\
        packaging/fedora/api-core-overlay/python3-proton-vpn-api-core-overlay.spec|\
        packaging/fedora/api-core-overlay/patches/0001-share-repeated-server-endpoint-strings.patch|\
        packaging/fedora/api-core-overlay/patches/0002-share-server-strings-during-cache-decoding.patch|\
        packaging/fedora/api-core-overlay/patches/0003-avoid-deprecated-fido2-capability-query.patch|\
        packaging/fedora/api-core-overlay/patches/0004-keep-protun-private-key-ephemeral.patch|\
        packaging/fedora/api-core-overlay/patches/0005-explicitly-activate-protection-profiles.patch|\
        packaging/fedora/api-core-overlay/patches/0001-share-repeated-server-list-strings.patch|\
        packaging/fedora/api-core-overlay/patches/0002-avoid-deprecated-fido2-capability-query.patch|\
        packaging/fedora/api-core-overlay/patches/0003-explicitly-activate-protection-profiles.patch|\
        packaging/fedora/api-core-overlay/patches/0004-ignore-empty-initial-route-monitor-event.patch|\
        packaging/fedora/api-core-overlay/tests/test_rebuild_overlay.py|\
        packaging/fedora/api-core-overlay/tests/test_killswitch_activation.py|\
        packaging/fedora/api-core-overlay/tests/test_killswitch_route_monitor.py|\
        packaging/fedora/api-core-overlay/tests/test_server_cache.py|\
        packaging/fedora/core-compatibility.json|\
        packaging/fedora/core-compatibility.json.license|\
        packaging/fedora/keyring-overlay/README.md|\
        packaging/fedora/keyring-overlay/build_overlay_rpm.sh|\
        packaging/fedora/keyring-overlay/check_overlay_rpm.sh|\
        packaging/fedora/keyring-overlay/overlay-manifest.json|\
        packaging/fedora/keyring-overlay/overlay-manifest.json.license|\
        packaging/fedora/keyring-overlay/patches/0001-provider-agnostic-secret-service.patch|\
        packaging/fedora/keyring-overlay/patches/0003-pin-secret-service-provider.patch|\
        packaging/fedora/keyring-overlay/patches/0004-recover-secret-service-provider-restart.patch|\
        packaging/fedora/keyring-overlay/python3-proton-keyring-linux.spec|\
        packaging/fedora/proton-vpn-kde.spec|\
        kcm/kcm_proton_vpn_kde.json.license|\
        runner/proton-vpn-kde-runner.json.in.license|\
        src/AgentVpnClient.cpp|src/AgentVpnClient.h|src/TrayIntegration.cpp|\
        src/BackendIdentity.cpp|src/BackendIdentity.h|\
        src/NotificationIntegration.cpp|src/NotificationIntegration.h|\
        src/AppSettings.cpp|src/AppSettings.h|kcm/ui/main.qml|\
        src/AgentControl.cpp|src/AgentControl.h|\
        src/AutostartSettings.cpp|src/AutostartSettings.h|\
        src/BackendCallPolicy.h|src/BackgroundQuitCoordinator.cpp|\
        src/ConnectionAction.h|src/OperationCompletion.h|src/ShortcutIntegration.cpp|\
        src/CommunityReport.cpp|src/CommunityReport.h|\
        src/CommunityReportFormat.cpp|src/CommunityReportFormat.h|\
        src/DesktopReadiness.cpp|src/DesktopReadiness.h|\
        src/SettingsRequestState.h|src/VpnSettingsModel.cpp|src/VpnSettingsModel.h|\
        src/SnapshotContract.generated.h|src/SnapshotCompatibility.h|\
        src/SplitTunnelingModel.cpp|src/CustomDnsModel.cpp|\
        src/VpnConnectionController.h|\
        src/DbusContract.h|\
        src/VpnController.cpp|src/VpnController.h|\
        src/VpnControllerActions.cpp|\
        src/VpnControllerLifecycle.cpp|src/VpnControllerLocations.cpp|\
        src/VpnControllerSettings.cpp|src/VpnControllerSnapshot.cpp|\
        src/main.cpp|src/agent_main.cpp|src/NativeStartup.cpp|src/NativeStartup.h|\
        tests/NativeStartupProbe.cpp|\
        tests/AgentVpnClientTest.cpp|tests/GroupedNavigationTest.cpp|\
        tests/BackendIdentityTest.cpp|tests/NotificationIntegrationTest.cpp|\
        tests/AppSettingsTest.cpp|\
        tests/ControlCenterControlTest.cpp|\
        tests/LocalReadinessReportTest.cpp|tests/SnapshotContractTest.cpp|\
        tests/SnapshotTestData.h|\
        tests/ProtonVpnKcmTest.cpp|\
        tests/PresentationLayoutTest.cpp|\
        tests/BackendCallPolicyTest.cpp|tests/BackgroundQuitCoordinatorTest.cpp|\
        tests/ConnectionActionTest.cpp|\
        tests/VpnSettingsModelTest.cpp|tests/SplitTunnelingModelTest.cpp|\
        tests/CustomDnsModelTest.cpp|\
        tests/SignInPresentationTest.cpp)
            # Exact candidate deltas are checked below; this is not approval.
            ;;
        data/proton-vpn-kde.desktop.in|\
        scripts/auth-dbus-client.py|scripts/capture-qml-page.sh|\
        scripts/check-ci-policy.sh|scripts/test-ci-policy-negative.sh|\
        scripts/check-qml-ui-hygiene.sh|scripts/check-qml-visual-matrix.sh|\
        scripts/check-compatibility-metadata.py|scripts/check-spdx-headers.py|\
        scripts/check-patch-whitespace.py|\
        scripts/check-core-compatibility.sh|\
        scripts/check-core-contract.py|\
        scripts/generate-snapshot-contract.py|\
        scripts/check-native-startup.py|\
        scripts/smoke-control-center-activation.sh|\
        scripts/check-release-metadata.sh|scripts/check-rpm-artifact.sh|\
        scripts/check-rpm-reproducibility.sh|\
        scripts/check-ux-mechanics-freeze.sh|\
        scripts/benchmark-search.py|\
        scripts/smoke-qml-diagnostics.sh|scripts/smoke-qml-layout-variants.sh|\
        scripts/smoke-settings-route.sh|scripts/smoke-staged-install.sh|\
        scripts/test-ux-mechanics-freeze-negative.sh|\
        scripts/test-core-recovery-isolated.sh|\
        translations/provenance.json.license)
            # Presentation verification and its hermetic test drivers.
            ;;
        *)
            violations+=("$path")
            ;;
    esac
done <<<"$changed_files"

if ((${#violations[@]} > 0)); then
    echo "Files outside the reviewed 0.14 change boundary changed:" >&2
    printf '  %s\n' "${violations[@]}" >&2
    echo "Move behavioral work to a separate release or deliberately rebaseline after review." >&2
    exit 1
fi

# 0.14.5: seven isolated aggregate reviews; both premature-reset P2 findings
# corrected with affected rechecks. Normal installed UAT covers the prior source.
# Approved Ubuntu 5.8.11 rebase and exact usrmerge unit relocation passed scoped
# compatibility, consistency and security-control rechecks. Metadata/doc closure
# and the source-only mechanical fixture binding are accepted separately.
# CI dependency correction: Ubuntu admission/installation now selects the already
# qualified daemon 0.13.8. Current-index fresh resolution, artifact/metadata
# negative controls and isolated transactions pass; no runtime or Core payload
# changes. The shared metadata checker also changes the Fedora packaging seal.
assert_diff_hash \
    "523d728b0ca2c287d2047a703bca28fdde68f9e4c8b23e27bec340843b01b916" \
    "build-system" CMakeLists.txt
assert_diff_hash \
    "1d259cc2b1dd1d08025f69c3aa622a122079a24ea761545e42ac37915e79e260" \
    "Python dependency floor" backend/requirements-minimum.txt
assert_diff_hash \
    "3faf4998a84729c70e3d5aa296ef7cd71d11f1656838e0605a97e8b433d9ea20" \
    "backend metadata" \
    backend/pyproject.toml backend/proton_vpn_kde_backend/__init__.py
assert_diff_hash \
    "b1ef68abccdbaed82c6061cc76235d59ab02aa74c5d9a117af52e6fccef59e99" \
    "backend ownership and recovery" \
    backend/proton_vpn_kde_backend backend/tests \
    data/snapshot-schema-v2.json data/snapshot-schema-v2.json.license \
    scripts/generate-snapshot-contract.py \
    scripts/test-core-recovery-isolated.sh \
    src/SnapshotContract.generated.h tests/SnapshotContractTest.cpp \
    tests/SnapshotTestData.h
assert_diff_hash \
    "0c881ac2634bca7bd320021798f294b4248f4402286debaecec9614268e679d4" \
    "Fedora Core overlay" \
    packaging/fedora/api-core-overlay/build_overlay_rpm.sh \
    packaging/fedora/api-core-overlay/overlay-manifest.json \
    packaging/fedora/api-core-overlay/python3-proton-vpn-api-core-overlay.spec \
    packaging/fedora/api-core-overlay/rebuild_overlay.py \
    packaging/fedora/api-core-overlay/patches/0001-share-repeated-server-endpoint-strings.patch \
    packaging/fedora/api-core-overlay/patches/0002-share-server-strings-during-cache-decoding.patch \
    packaging/fedora/api-core-overlay/patches/0003-avoid-deprecated-fido2-capability-query.patch \
    packaging/fedora/api-core-overlay/patches/0004-keep-protun-private-key-ephemeral.patch \
    packaging/fedora/api-core-overlay/patches/0005-explicitly-activate-protection-profiles.patch \
    packaging/fedora/api-core-overlay/patches/0001-share-repeated-server-list-strings.patch \
    packaging/fedora/api-core-overlay/patches/0002-avoid-deprecated-fido2-capability-query.patch \
    packaging/fedora/api-core-overlay/patches/0003-explicitly-activate-protection-profiles.patch \
    packaging/fedora/api-core-overlay/patches/0004-ignore-empty-initial-route-monitor-event.patch \
    packaging/fedora/api-core-overlay/tests/test_rebuild_overlay.py \
    packaging/fedora/api-core-overlay/tests/test_killswitch_activation.py \
    packaging/fedora/api-core-overlay/tests/test_killswitch_route_monitor.py \
    packaging/fedora/api-core-overlay/tests/test_server_cache.py \
    packaging/fedora/core-compatibility.json \
    scripts/check-compatibility-metadata.py \
    scripts/check-patch-whitespace.py \
    scripts/check-core-compatibility.sh scripts/check-core-contract.py
assert_diff_hash \
    "9df5efc8e58b6f422a040ed0e986fa022b5d82552a1d2ddb41fc14a566ee5710" \
    "finite process-stop packaging" \
    data/proton-vpn-kde-backend.service.in \
    scripts/check-rpm-artifact.sh scripts/smoke-staged-install.sh
assert_diff_hash \
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" \
    "D-Bus completion-classification contract" \
    data/dbus/quest.entropy.PlasmaVPN.Backend1.xml \
    backend/proton_vpn_kde_backend/dbus_contract.py src/DbusContract.h
assert_diff_hash \
    "488d3e1d64f9951748f7135eac59e5297a126c96f9673ced3dfb565783a34975" \
    "Fedora metadata" packaging/fedora/proton-vpn-kde.spec
assert_diff_hash \
    "0c0d74a2cdd7eb3c46813762ae618536bc6fdbcf9790b1b09a946b2a0567a85c" \
    "Fedora 45 bundle" packaging/fedora/bundle-fedora45.sh
assert_diff_hash \
    "09ef7589b78af918fc3779935ebb435e39bd8739b87e68ab9bc4f2ed91d6b623" \
    "Fedora 45 manual workflow" .github/workflows/fedora45-bundle.yml \
    packaging/fedora/fedora45 scripts/check-source-rpm-content.sh
assert_diff_hash \
    "0063ac1fa712c7c48d377a7876c996904867dfe38e361bf8d21f0b72ecce1c6d" \
    "Fedora QML diagnostics harness" scripts/smoke-qml-diagnostics.sh
assert_diff_hash \
    "ed9fc06f2491cbe3457a0aef6fd7c5de888a34240df33004f630d782cf3f2c76" \
    "RPM test dependencies" .github/workflows/rpm.yml \
    scripts/check-rpm-reproducibility.sh
assert_diff_hash \
    "ed48be8ab69639c3dcc7f5733171debea065af0cfa022d8191630c430aaa6242" \
    "CI" .github/workflows/ci.yml
assert_diff_hash \
    "00e2c843d0706caa0328f33c783041c93935fdc1e2d9b99ebaeec87eca4835a2" \
    "frontend presentation contract" \
    src runner kcm tests
assert_diff_hash \
    "6d75d560b696bddded5f4b4d4fdf6d77bb0d433b42b24d22c934e70a7b858998" \
    "QML presentation" qml

assert_diff_hash \
    "ea3438f718ad76fa0bb5884e015d444faa3fb532c1d8f5f34a2958d30c930cb4" \
    "licensing and upstream provenance" \
    .editorconfig .gitattributes .gitignore \
    backend/proton-vpn-kde-backend.in \
    backend/proton_vpn_kde_backend/_build_features.py.in \
    data/snapshot-schema-v1.json.license \
    kcm/kcm_proton_vpn_kde.json.license \
    packaging/fedora/api-core-overlay/overlay-manifest.json.license \
    packaging/fedora/core-compatibility.json.license \
    packaging/fedora/keyring-overlay \
    runner/proton-vpn-kde-runner.json.in.license \
    scripts/check-spdx-headers.py \
    translations/provenance.json.license

assert_diff_hash \
    "32e6f382aab6d2023fdfae38402b641784d22ab521ad6205b508d8de8a30aa0c" \
    "Ubuntu packaging" \
    .github/workflows/deb.yml debian packaging/debian \
    scripts/check-static-analysis.sh \
    scripts/create-release-artifact-manifest.py \
    tests/xdg/menus/applications.menu

assert_diff_hash \
    "5aab027ec4fc99e7f409c809ad7b1f98280fcd97096c461bc3c0270c159919c8" \
    "Arch packaging" packaging/arch

# Empty hashes explicitly prohibit post-0.13.0 changes in these scopes.
assert_diff_hash \
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" \
    "native startup regression" scripts/check-native-startup.py \
    scripts/smoke-control-center-activation.sh

assert_diff_hash \
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" \
    "offline search measurement" scripts/benchmark-search.py

assert_diff_hash \
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" \
    "unambiguous desktop icon" data/proton-vpn-kde.desktop.in

echo "0.14 maintenance source matches published baseline $baseline_commit plus recorded reviewed deltas"
