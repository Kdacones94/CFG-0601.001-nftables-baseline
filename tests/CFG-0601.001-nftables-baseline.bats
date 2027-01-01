#!/usr/bin/env bats

SCRIPT="${BATS_TEST_DIRNAME}/../bin/CFG-0601.001-nftables-baseline.sh"

setup() {
    TEST_TMP="$(mktemp -d)"
    SHIM_BIN="${TEST_TMP}/bin"
    mkdir -p "${SHIM_BIN}"
    export CALLS_LOG="${TEST_TMP}/calls.log"
    : > "${CALLS_LOG}"

    cat <<'SHIM' > "${SHIM_BIN}/logger"
#!/usr/bin/env bash
printf 'logger %s
' "$*" >> "${CALLS_LOG}"
exit 0
SHIM
    chmod +x "${SHIM_BIN}/logger"

    export LOG_FILE="${TEST_TMP}/logs/automation.log"
    export STATE_DIR="${TEST_TMP}/state"
}

teardown() {
    rm -rf "${TEST_TMP}"
}

@test "script exists, is executable, and passes bash syntax check" {
    [ -f "${SCRIPT}" ]
    [ -x "${SCRIPT}" ]
    run bash -n "${SCRIPT}"
    [ "${status}" -eq 0 ]
}

@test "--help prints usage and exits 0" {
    run "${SCRIPT}" --help
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Usage:"* ]]
}

@test "unknown option exits non-zero with error message" {
    run "${SCRIPT}" --unknown-flag
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"Unknown option"* ]]
}

@test "non-root execution is rejected with exit code 1" {
    if [[ "${EUID}" -eq 0 ]]; then
        skip "test runner is already root"
    fi
    run "${SCRIPT}" --dry-run
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"must run as root"* ]]
}

@test "--dry-run validates ruleset with nft -c without installing or loading" {
    cat <<'SHIM' > "${SHIM_BIN}/nft"
#!/usr/bin/env bash
printf 'nft %s
' "$*" >> "${CALLS_LOG}"
exit 0
SHIM
    cat <<'SHIM' > "${SHIM_BIN}/install"
#!/usr/bin/env bash
printf 'install %s
' "$*" >> "${CALLS_LOG}"
exit 0
SHIM
    chmod +x "${SHIM_BIN}/nft" "${SHIM_BIN}/install"

    run env PATH="${SHIM_BIN}:${PATH}" SSH_PORT="2222" fakeroot "${SCRIPT}" --dry-run
    [ "${status}" -eq 0 ]
    [ ! -d "${STATE_DIR}" ]
    [ ! -f "${LOG_FILE}" ]
    grep -q "nft -c -f " "${CALLS_LOG}"
    ! grep -q "nft -f /etc/nftables.conf" "${CALLS_LOG}"
    ! grep -q "^install " "${CALLS_LOG}"
}

@test "apply path installs /etc/nftables.conf and loads ruleset" {
    cat <<'SHIM' > "${SHIM_BIN}/nft"
#!/usr/bin/env bash
printf 'nft %s
' "$*" >> "${CALLS_LOG}"
exit 0
SHIM
    cat <<'SHIM' > "${SHIM_BIN}/install"
#!/usr/bin/env bash
printf 'install %s
' "$*" >> "${CALLS_LOG}"
if [[ "$1" == "-d" ]]; then
    shift 3
    mkdir -p "$@"
fi
exit 0
SHIM
    chmod +x "${SHIM_BIN}/nft" "${SHIM_BIN}/install"

    run env PATH="${SHIM_BIN}:${PATH}" fakeroot "${SCRIPT}"
    [ "${status}" -eq 0 ]
    grep -q "install -m 0640 .* /etc/nftables.conf" "${CALLS_LOG}"
    grep -q "nft -f /etc/nftables.conf" "${CALLS_LOG}"
}
