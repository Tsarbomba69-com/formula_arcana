#!/usr/bin/env bash
# One-shot dev environment setup for Formula Arcana on Linux.
#
# Checks the system, installs what is missing (system packages, the Odin
# compiler, odinfmt/OLS) and runs the test suite, so a fresh clone is ready
# to contribute. Safe to re-run: anything already present is left alone.
#
# Usage: ./scripts/setup.sh [--check] [--yes] [--update-odin] [--no-ols] [--skip-tests] [--prefix DIR]
#   --check       Only report what is missing; install nothing.
#   --yes         Don't ask before installing anything.
#   --update-odin Install the latest Odin release even when an older odin
#                 that this script didn't install is on PATH, and repoint
#                 that odin's symlink (e.g. /usr/local/bin/odin) at it.
#   --no-ols      Skip odinfmt and the OLS language server.
#   --skip-tests  Don't run ./build.sh test at the end.
#   --prefix DIR  Where Odin/OLS go (default: ~/.local). Binaries are linked
#                 into DIR/bin, sources/releases live under DIR/share.
set -euo pipefail

CHECK_ONLY=0
ASSUME_YES=0
WITH_OLS=1
RUN_TESTS=1
UPDATE_ODIN=0
PREFIX="${HOME}/.local"

while [ $# -gt 0 ]; do
    case "$1" in
        --check) CHECK_ONLY=1 ;;
        --yes | -y) ASSUME_YES=1 ;;
        --no-ols) WITH_OLS=0 ;;
        --skip-tests) RUN_TESTS=0 ;;
        --prefix) shift; PREFIX="${1:?--prefix needs a directory}" ;;
        --update-odin) UPDATE_ODIN=1 ;;
        -h | --help) sed -n '2,/^[^#]/{/^#/p}' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $1 (see --help)" >&2; exit 2 ;;
    esac
    shift
done

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN_DIR="${PREFIX}/bin"
ODIN_HOME="${PREFIX}/share/odin"
OLS_HOME="${PREFIX}/share/ols"
ODIN_RELEASES_API="https://api.github.com/repos/odin-lang/Odin/releases/latest"
OLS_REPO="https://github.com/DanielGavin/ols.git"

MISSING=0
ORIGINAL_PATH="${PATH}" # steps may prepend BIN_DIR; the PATH check reports the user's own

# ---------------------------------------------------------------- output

if [ -t 1 ]; then
    C_OK=$'\e[32m'; C_WARN=$'\e[33m'; C_ERR=$'\e[31m'; C_HEAD=$'\e[1m'; C_OFF=$'\e[0m'
else
    C_OK=""; C_WARN=""; C_ERR=""; C_HEAD=""; C_OFF=""
fi
section() { printf '\n%s== %s ==%s\n' "${C_HEAD}" "$1" "${C_OFF}"; }
ok() { printf '  %s✔%s %s\n' "${C_OK}" "${C_OFF}" "$1"; }
warn() { printf '  %s!%s %s\n' "${C_WARN}" "${C_OFF}" "$1"; }
missing() { printf '  %s✘%s %s\n' "${C_ERR}" "${C_OFF}" "$1"; MISSING=$((MISSING + 1)); }
die() { printf '%serror:%s %s\n' "${C_ERR}" "${C_OFF}" "$1" >&2; exit 1; }

confirm() {
    [ "${ASSUME_YES}" -eq 1 ] && return 0
    [ -t 0 ] || return 1
    local reply
    read -r -p "  $1 [Y/n] " reply
    case "${reply}" in "" | [Yy]*) return 0 ;; *) return 1 ;; esac
}

# ---------------------------------------------------------------- platform

[ "$(uname -s)" = "Linux" ] || die "this script is for Linux; on Windows run scripts\\setup.ps1"

case "$(uname -m)" in
    x86_64 | amd64) ODIN_ARCH="amd64" ;;
    aarch64 | arm64) ODIN_ARCH="arm64" ;;
    *) die "unsupported CPU architecture: $(uname -m)" ;;
esac

# Package names per package manager: the toolchain plus the GL/X11 headers
# raylib links against (same set CI installs).
if command -v apt-get >/dev/null 2>&1; then
    PKG_MGR="apt"
    PACKAGES=(git curl tar clang libgl1-mesa-dev libx11-dev libxcursor-dev libxrandr-dev
        libxinerama-dev libxi-dev libxext-dev libxfixes-dev libxxf86vm-dev)
    pkg_installed() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q "install ok installed"; }
    pkg_install() {
        # A broken third-party repo makes `apt-get update` fail even though
        # the packages we need come from the distro's own archive: go on.
        if ! sudo apt-get update; then
            warn "apt-get update reported errors (often a broken repo under /etc/apt/sources.list.d);"
            warn "trying the install with the package lists apt already has"
        fi
        sudo apt-get install --yes "$@"
    }
elif command -v dnf >/dev/null 2>&1; then
    PKG_MGR="dnf"
    PACKAGES=(git curl tar clang mesa-libGL-devel libX11-devel libXcursor-devel libXrandr-devel
        libXinerama-devel libXi-devel libXext-devel libXfixes-devel libXxf86vm-devel)
    pkg_installed() { rpm -q "$1" >/dev/null 2>&1; }
    pkg_install() { sudo dnf install --assumeyes "$@"; }
elif command -v pacman >/dev/null 2>&1; then
    PKG_MGR="pacman"
    PACKAGES=(git curl tar clang mesa libx11 libxcursor libxrandr libxinerama libxi libxext
        libxfixes libxxf86vm)
    pkg_installed() { pacman -Q "$1" >/dev/null 2>&1; }
    pkg_install() { sudo pacman -S --needed --noconfirm "$@"; }
else
    PKG_MGR=""
fi

# ---------------------------------------------------------------- steps

step_system_packages() {
    section "System packages"
    if [ -z "${PKG_MGR}" ]; then
        warn "no apt, dnf or pacman found: install clang, git, curl and the OpenGL/X11"
        warn "development headers yourself (see docs/SETUP.md)"
        return
    fi
    local pkg needed=()
    for pkg in "${PACKAGES[@]}"; do
        pkg_installed "${pkg}" || needed+=("${pkg}")
    done
    if [ ${#needed[@]} -eq 0 ]; then
        ok "all ${#PACKAGES[@]} packages present (${PKG_MGR})"
        return
    fi
    missing "missing: ${needed[*]}"
    [ "${CHECK_ONLY}" -eq 1 ] && return
    if confirm "Install them with sudo ${PKG_MGR}?"; then
        # Judge by what is installed afterwards, not the exit code: apt also
        # fails when some unrelated, already-broken package can't configure.
        local failed=0 still=()
        pkg_install "${needed[@]}" || failed=1
        for pkg in "${needed[@]}"; do
            pkg_installed "${pkg}" || still+=("${pkg}")
        done
        if [ ${#still[@]} -gt 0 ]; then
            die "${PKG_MGR} could not install: ${still[*]} (see its output above)"
        fi
        if [ "${failed}" -eq 1 ]; then
            warn "${PKG_MGR} reported errors, but only for packages this project doesn't use"
        fi
        MISSING=$((MISSING - 1))
        ok "installed ${#needed[@]} packages"
    else
        die "system packages are required; re-run with --yes or install them manually"
    fi
}

# Prints the latest release tag (e.g. dev-2026-12) and the download URL of
# its Linux archive, one per line.
latest_odin_release() {
    local json tag url
    json="$(curl -fsSL "${ODIN_RELEASES_API}")" || return 1
    tag="$(printf '%s' "${json}" | grep -o '"tag_name": *"[^"]*"' | head -n1 | sed 's/.*"\([^"]*\)"$/\1/')"
    url="$(printf '%s' "${json}" | grep -o "\"browser_download_url\": *\"[^\"]*odin-linux-${ODIN_ARCH}[^\"]*\.tar\.gz\"" |
        head -n1 | sed 's/.*"\([^"]*\)"$/\1/')"
    [ -n "${tag}" ] && [ -n "${url}" ] || return 1
    printf '%s\n%s\n' "${tag}" "${url}"
}

# "odin version dev-2026-09-nightly:a2fb372" -> 2026-09
odin_month() { grep -o 'dev-[0-9]\{4\}-[0-9]\{2\}' | head -n1 | sed 's/^dev-//'; }

install_odin() {
    local tag="$1" url="$2" tmp dir
    tmp="$(mktemp -d)"
    echo "  downloading ${url##*/}..."
    curl -fsSL -o "${tmp}/odin.tar.gz" "${url}"
    mkdir -p "${ODIN_HOME}" "${BIN_DIR}"
    tar -xzf "${tmp}/odin.tar.gz" -C "${tmp}"
    dir="$(find "${tmp}" -mindepth 2 -maxdepth 2 -type f -name odin -printf '%h\n' | head -n1)"
    [ -n "${dir}" ] || die "no odin binary in ${url##*/}"
    rm -rf "${ODIN_HOME:?}/${tag}"
    mv "${dir}" "${ODIN_HOME}/${tag}"
    ln -sfn "${ODIN_HOME}/${tag}" "${ODIN_HOME}/current"
    # odin resolves the symlink to find base/, core/ and vendor/ next to it.
    ln -sf "${ODIN_HOME}/current/odin" "${BIN_DIR}/odin"
    rm -rf "${tmp}"
    ok "installed Odin ${tag} -> ${BIN_DIR}/odin"
}

# Points an odin on PATH that this script didn't install at the one it just
# installed, so the update takes effect without editing PATH.
relink_odin() {
    local odin_path="$1" new="${ODIN_HOME}/current/odin"
    [ "${odin_path}" = "${BIN_DIR}/odin" ] && return
    if [ ! -L "${odin_path}" ]; then
        warn "${odin_path} is a regular file, not a symlink, and comes first on PATH:"
        warn "remove it, or put ${BIN_DIR} before $(dirname "${odin_path}") in PATH"
        return
    fi
    if [ -w "$(dirname "${odin_path}")" ]; then
        ln -sf "${new}" "${odin_path}"
    elif confirm "Point ${odin_path} at the new Odin (needs sudo)?"; then
        sudo ln -sf "${new}" "${odin_path}" || die "could not update ${odin_path}"
    else
        warn "left ${odin_path} as it was; it still runs the old compiler"
        return
    fi
    hash -r
    ok "${odin_path} -> ${new}"
    ok "now: $("${odin_path}" version | sed 's/^.* version /odin version /')"
}

step_odin() {
    section "Odin compiler"
    local release tag url latest_month have have_month odin_path
    if release="$(latest_odin_release)"; then
        tag="$(sed -n 1p <<<"${release}")"
        url="$(sed -n 2p <<<"${release}")"
        latest_month="$(odin_month <<<"${tag}")"
    else
        warn "could not reach GitHub to look up the latest Odin release"
        tag=""
    fi

    if command -v odin >/dev/null 2>&1; then
        odin_path="$(command -v odin)"
        have="$(odin version 2>/dev/null || true)"
        have_month="$(odin_month <<<"${have}")"
        if [ -z "${tag}" ] || [ -z "${have_month}" ] || [[ ! "${have_month}" < "${latest_month}" ]]; then
            ok "${have} (${odin_path})"
            return
        fi
        # CI always uses the latest release, and newer compilers add checks
        # that older ones let through, so an old local compiler can pass
        # tests that then fail in CI.
        if [[ "$(readlink -f "${odin_path}")" == "${ODIN_HOME}"/* ]]; then
            missing "${have} is older than the latest release ${tag} (CI uses the latest)"
            [ "${CHECK_ONLY}" -eq 1 ] && return
            install_odin "${tag}" "${url}"
            MISSING=$((MISSING - 1))
        elif [ "${UPDATE_ODIN}" -eq 1 ] && [ "${CHECK_ONLY}" -eq 0 ]; then
            install_odin "${tag}" "${url}"
            relink_odin "${odin_path}"
        else
            warn "${have} is older than the latest release ${tag}, which CI uses;"
            warn "update it with: ./scripts/setup.sh --update-odin"
        fi
        return
    fi

    missing "odin not found on PATH"
    [ "${CHECK_ONLY}" -eq 1 ] && return
    [ -n "${tag}" ] || die "cannot install Odin without GitHub access"
    install_odin "${tag}" "${url}"
    MISSING=$((MISSING - 1))
}

step_ols() {
    section "odinfmt and OLS (editor tooling)"
    if [ "${WITH_OLS}" -eq 0 ]; then
        ok "skipped (--no-ols)"
        return
    fi
    if command -v odinfmt >/dev/null 2>&1; then
        ok "odinfmt: $(command -v odinfmt)"
        command -v ols >/dev/null 2>&1 && ok "ols: $(command -v ols)"
        return
    fi
    missing "odinfmt not found on PATH (needed by ./build.sh format)"
    [ "${CHECK_ONLY}" -eq 1 ] && return
    command -v odin >/dev/null 2>&1 || PATH="${BIN_DIR}:${PATH}"
    if [ -d "${OLS_HOME}/.git" ]; then
        git -C "${OLS_HOME}" pull --ff-only --quiet
    else
        git clone --depth 1 --quiet "${OLS_REPO}" "${OLS_HOME}"
    fi
    echo "  building OLS and odinfmt (takes a minute or two)..."
    local log="${OLS_HOME}/setup-build.log"
    if ! (cd "${OLS_HOME}" && ./build.sh && ./odinfmt.sh) >"${log}" 2>&1; then
        cat "${log}" >&2
        die "building OLS failed (log: ${log})"
    fi
    mkdir -p "${BIN_DIR}"
    # Only odinfmt is linked: ols looks for its builtin/ folder next to the
    # path it was started from, so editors should point at OLS_HOME/ols.
    ln -sf "${OLS_HOME}/odinfmt" "${BIN_DIR}/odinfmt"
    MISSING=$((MISSING - 1))
    ok "odinfmt -> ${BIN_DIR}/odinfmt"
    ok "ols built at ${OLS_HOME}/ols (point your editor's OLS server path here)"
}

step_path() {
    section "PATH"
    case ":${ORIGINAL_PATH}:" in
        *":${BIN_DIR}:"*) ok "${BIN_DIR} is on PATH" ;;
        *)
            if [ -e "${BIN_DIR}/odin" ] || [ -e "${BIN_DIR}/odinfmt" ]; then
                warn "${BIN_DIR} is not on PATH; add this to ~/.bashrc (or ~/.zshrc):"
                warn "  export PATH=\"${BIN_DIR}:\$PATH\""
                case ":${PATH}:" in *":${BIN_DIR}:"*) ;; *) PATH="${BIN_DIR}:${PATH}" ;; esac # for the tests
            else
                ok "nothing installed under ${BIN_DIR}"
            fi
            ;;
    esac
}

step_tests() {
    section "Test suite"
    if [ "${RUN_TESTS}" -eq 0 ]; then
        ok "skipped (--skip-tests)"
        return
    fi
    if [ "${CHECK_ONLY}" -eq 1 ] && [ "${MISSING}" -gt 0 ]; then
        warn "skipped: fix the missing items first"
        return
    fi
    if (cd "${REPO_ROOT}" && ./build.sh test); then
        ok "all tests pass"
    else
        die "tests failed: see the output above"
    fi
}

# ---------------------------------------------------------------- main

echo "${C_HEAD}Formula Arcana dev setup${C_OFF} (${REPO_ROOT})"
[ "${CHECK_ONLY}" -eq 1 ] && echo "check mode: nothing will be installed"

step_system_packages
step_odin
step_ols
step_path
step_tests

section "Done"
if [ "${MISSING}" -gt 0 ]; then
    missing "${MISSING} item(s) missing: run without --check to install them"
    exit 1
fi
ok "ready: try ./build.sh run, or ./build.sh bot to watch the testing bot"
