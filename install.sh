#!/usr/bin/env bash
set -Eeuo pipefail

# ==============================================================================
# Oopssh — Linux VM Installer & Lifecycle Manager
# Copyright (c) 2026 HeyHayann (Bently Rafa). All rights reserved.
# Official Websites: https://oopssh.com | https://heyhayann.com
# ==============================================================================

DEFAULT_REPO="${OOPSSH_RELEASE_REPO:-heyhayann/oopssh-community}"
DEFAULT_MIRROR_URL="${OOPSSH_MIRROR_URL:-https://oopssh.com/releases}"
DEFAULT_PORT="${OOPSSH_PORT:-9090}"
DEFAULT_MODE="${OOPSSH_MODE:-all}"
INSTALL_BIN="/usr/local/bin/oopssh"
RUNNER_BRIDGE_BIN="/usr/local/bin/oopssh-runner-exec"
OPT_DIR="/opt/oopssh"
FRONTEND_DIR="${OPT_DIR}/frontend/dist"
INSTALLER_COPY="${OPT_DIR}/oopssh-installer.sh"
ETC_DIR="/etc/oopssh"
ENV_FILE="${ETC_DIR}/oopssh.env"
DATA_DIR="/var/lib/oopssh"
WWW_ROOT="/var/www"
SERVICE_FILE="/etc/systemd/system/oopssh.service"
LOG_FILE="/var/log/oopssh-install.log"

ACTION="install"
MODE="$DEFAULT_MODE"
MODE_EXPLICIT=0
RELEASE_TAG="${OOPSSH_TAG:-}"
RELEASE_REPO="$DEFAULT_REPO"
SERVER_PORT="$DEFAULT_PORT"
PORT_EXPLICIT=0
FORCE_MODE_SWITCH=0
PURGE_ALL=0
KEEP_SERVICES=0
CUSTOM_TARBALL=""
PREV_VERSION=""
PREV_MODE=""

CURRENT_STEP=0
TOTAL_STEPS=8
CURRENT_STAGE="Initializing"
TMP_DIR=""

if [ -t 1 ] && [ "${NO_COLOR:-}" = "" ]; then
  C_RESET=$'\033[0m'
  C_BOLD=$'\033[1m'
  C_DIM=$'\033[2m'
  C_CYAN=$'\033[36m'
  C_GREEN=$'\033[32m'
  C_YELLOW=$'\033[33m'
  C_RED=$'\033[31m'
else
  C_RESET=""
  C_BOLD=""
  C_DIM=""
  C_CYAN=""
  C_GREEN=""
  C_YELLOW=""
  C_RED=""
fi

cleanup() {
  if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
    rm -rf "$TMP_DIR"
  fi
}

on_error() {
  local exit_code=$?
  local line_no="${1:-unknown}"
  echo ""
  echo "${C_RED}${C_BOLD}========================================================================${C_RESET}"
  echo "${C_RED}${C_BOLD} [FAILED] Oopssh ${ACTION} failed${C_RESET}"
  echo "${C_RED}========================================================================${C_RESET}"
  echo "  Stage     : ${CURRENT_STAGE}"
  echo "  Line      : ${line_no}"
  echo "  Exit Code : ${exit_code}"
  if [ -f "$LOG_FILE" ]; then
    echo "  Log File  : ${LOG_FILE}"
    echo ""
    echo "${C_DIM}Last log lines:${C_RESET}"
    tail -n 12 "$LOG_FILE" 2>/dev/null | sed 's/^/    /' || true
  fi
  echo ""
  echo "  Need help? Visit https://oopssh.com or https://heyhayann.com"
  echo "${C_RED}========================================================================${C_RESET}"
  cleanup
  exit "$exit_code"
}

trap 'on_error $LINENO' ERR
trap cleanup EXIT

print_banner() {
  echo "${C_CYAN}${C_BOLD}"
  cat <<'BANNER'
  +--------------------------------------------------------------------+
  |    ___   ___  ____  ____  ____  _   _                              |
  |   / _ \ / _ \|  _ \/ ___|/ ___|| | | |                             |
  |  | | | | | | | |_) \___ \\___ \| |_| |   by HeyHayann              |
  |  | |_| | |_| |  __/ ___) |___) |  _  |   https://oopssh.com        |
  |   \___/ \___/|_|   |____/|____/|_| |_|   https://heyhayann.com     |
  |                                                                    |
  |  Virtual Machine Management Platform · Proprietary Freeware EULA   |
  +--------------------------------------------------------------------+
BANNER
  echo "${C_RESET}"
}

render_progress() {
  local step="$1"
  local total="$2"
  local label="$3"
  CURRENT_STEP="$step"
  TOTAL_STEPS="$total"
  CURRENT_STAGE="$label"

  local pct=$((step * 100 / total))
  local width=28
  local filled=$((step * width / total))
  local empty=$((width - filled))
  local bar_fill=""
  local bar_empty=""
  if [ "$filled" -gt 0 ]; then
    bar_fill="$(printf '%*s' "$filled" '' | tr ' ' '#')"
  fi
  if [ "$empty" -gt 0 ]; then
    bar_empty="$(printf '%*s' "$empty" '' | tr ' ' '-')"
  fi

  printf "%s[%s%s] %3d%% (%d/%d)%s %s\n" \
    "$C_CYAN" "$bar_fill" "$bar_empty" "$pct" "$step" "$total" "$C_RESET" "$label"
}

log_cmd() {
  mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true
  "$@" >>"$LOG_FILE" 2>&1
}

usage() {
  cat <<EOF
Oopssh Installer & Lifecycle Manager by HeyHayann (https://oopssh.com)

Usage:
  curl -fsSL https://oopssh.com/install.sh | sudo bash
  curl -fsSL https://oopssh.com/install.sh | sudo bash -s -- [options]

Options:
  --mode=<mode>      Release edition to install (default: all):
                       all | database-server | file-manager |
                       hosting-server | monitoring | storage-bucket
  --tag=<tag>        Specific GitHub Release tag (e.g. v0.1.0 or monitoring-v0.1.0)
  --repo=<owner/repo> GitHub repository hosting releases (default: ${DEFAULT_REPO})
  --port=<port>      Control-plane HTTP port (default: ${DEFAULT_PORT})
  --tarball=<path>   Install offline from a local release .tar.gz archive
  --update           Update binary & frontend while preserving /var/lib/oopssh & /var/www
  --repair           Verify & repair directories, permissions, SQLite integrity & systemd
  --uninstall        Stop & remove Oopssh service, binary & /opt/oopssh
  --keep-services    With --uninstall: keep /var/www services & /var/lib/oopssh data
  --purge-all        With --uninstall: also remove /var/lib/oopssh data & /etc/oopssh
  -y, --yes, --force Confirm switching from an existing different mode without prompting
  -h, --help         Show this help message
EOF
}

normalize_mode() {
  case "$1" in
    all|full|self-owned-vm|standard|default) echo "all" ;;
    database-server|db) echo "database-server" ;;
    file-manager|file-management|files) echo "file-manager" ;;
    hosting-server|hosting) echo "hosting-server" ;;
    monitoring|otlp) echo "monitoring" ;;
    storage-bucket|storage) echo "storage-bucket" ;;
    *)
      echo "${C_RED}[ERR] Unknown mode '$1'. Valid modes: all, database-server, file-manager, hosting-server, monitoring, storage-bucket${C_RESET}" >&2
      exit 2
      ;;
  esac
}

parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --mode=*) MODE="$(normalize_mode "${1#*=}")"; MODE_EXPLICIT=1 ;;
      --mode) shift; MODE="$(normalize_mode "${1:-}")"; MODE_EXPLICIT=1 ;;
      --tag=*) RELEASE_TAG="${1#*=}" ;;
      --tag) shift; RELEASE_TAG="${1:-}" ;;
      --repo=*) RELEASE_REPO="${1#*=}" ;;
      --repo) shift; RELEASE_REPO="${1:-}" ;;
      --port=*) SERVER_PORT="${1#*=}"; PORT_EXPLICIT=1 ;;
      --port) shift; SERVER_PORT="${1:-}"; PORT_EXPLICIT=1 ;;
      --tarball=*) CUSTOM_TARBALL="${1#*=}" ;;
      --tarball) shift; CUSTOM_TARBALL="${1:-}" ;;
      --update) ACTION="update" ;;
      --repair) ACTION="repair" ;;
      --uninstall|--delete) ACTION="uninstall" ;;
      --keep-services) KEEP_SERVICES=1 ;;
      --purge-all) PURGE_ALL=1 ;;
      -y|--yes|--force) FORCE_MODE_SWITCH=1 ;;
      -h|--help) usage; exit 0 ;;
      *)
        echo "${C_RED}[ERR] Unknown argument: $1${C_RESET}" >&2
        usage
        exit 2
        ;;
    esac
    shift || true
  done
}

require_root() {
  if [ "$(id -u)" -ne 0 ]; then
    echo "${C_RED}[ERR] Please run as root or with sudo (e.g. curl ... | sudo bash).${C_RESET}" >&2
    exit 1
  fi
}

detect_arch() {
  local raw_arch
  raw_arch="$(uname -m)"
  case "$raw_arch" in
    x86_64|amd64) echo "amd64" ;;
    aarch64|arm64) echo "arm64" ;;
    *)
      echo "${C_RED}[ERR] Unsupported CPU architecture: ${raw_arch}. Oopssh supports amd64 and arm64.${C_RESET}" >&2
      exit 1
      ;;
  esac
}

require_linux_systemd() {
  if [ "$(uname -s)" != "Linux" ]; then
    echo "${C_RED}[ERR] Oopssh server installer supports Linux VMs only (detected: $(uname -s)).${C_RESET}" >&2
    exit 1
  fi
  for bin in curl tar sha256sum systemctl; do
    if ! command -v "$bin" >/dev/null 2>&1; then
      echo "${C_RED}[ERR] Required command '$bin' is missing. Install it and re-run.${C_RESET}" >&2
      exit 1
    fi
  done
}

github_curl() {
  local url="$1"
  local out="${2:-}"
  local auth_args=()
  if [ -n "${GITHUB_TOKEN:-}" ]; then
    auth_args=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
  elif [ -n "${GH_TOKEN:-}" ]; then
    auth_args=(-H "Authorization: Bearer ${GH_TOKEN}")
  fi

  if [ -n "$out" ]; then
    curl -fsSL --retry 3 --retry-delay 2 "${auth_args[@]}" "$url" -o "$out"
  else
    curl -fsSL --retry 3 --retry-delay 2 -H "Accept: application/vnd.github+json" "${auth_args[@]}" "$url"
  fi
}

resolve_release_tag() {
  if [ -n "$RELEASE_TAG" ]; then
    echo "$RELEASE_TAG"
    return 0
  fi

  local api_url="https://api.github.com/repos/${RELEASE_REPO}/releases"
  local page=1
  local max_pages=5
  local matched=""

  while [ "$page" -le "$max_pages" ]; do
    local json=""
    if ! json="$(github_curl "${api_url}?per_page=100&page=${page}" 2>>"$LOG_FILE")"; then
      echo "${C_RED}[ERR] Unable to query GitHub releases for ${RELEASE_REPO}. Pass --tag=<tag> or set GITHUB_TOKEN if the repo is private.${C_RESET}" >&2
      return 1
    fi

    # Match mode-prefixed tag (e.g. monitoring-v0.1.0), else standard v* tag (for mode=all).
    local tags
    tags="$(printf '%s\n' "$json" | sed -n 's/.*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/p')"
    if [ -z "$tags" ]; then
      break
    fi

    if [ "$MODE" != "all" ]; then
      matched="$(printf '%s\n' "$tags" | grep -E "^${MODE}-v" | head -n 1 || true)"
    else
      matched="$(printf '%s\n' "$tags" | grep -E "^v" | head -n 1 || true)"
    fi

    if [ -n "$matched" ]; then
      echo "$matched"
      return 0
    fi

    page=$((page + 1))
  done

  echo "${C_RED}[ERR] No GitHub release tag found for mode '${MODE}' in ${RELEASE_REPO}. Pass --tag=<tag> explicitly.${C_RESET}" >&2
  return 1
}

detect_vm_ip() {
  local ip=""
  ip="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
  if [ -z "$ip" ]; then
    ip="127.0.0.1"
  fi
  echo "$ip"
}

ensure_system_pm2_user() {
  if ! id system-pm2 >/dev/null 2>&1; then
    log_cmd useradd --system --create-home --shell /bin/bash system-pm2
  fi
}

set_env_var() {
  local key="$1"
  local val="$2"
  local tmp_env
  tmp_env="$(mktemp)"
  if [ -f "$ENV_FILE" ]; then
    grep -v -E "^${key}=" "$ENV_FILE" >"$tmp_env" || true
  fi
  printf '%s=%s\n' "$key" "$val" >>"$tmp_env"
  mv "$tmp_env" "$ENV_FILE"
  chmod 640 "$ENV_FILE"
}

write_systemd_and_env() {
  mkdir -p "$ETC_DIR" "$DATA_DIR" "$WWW_ROOT" "$OPT_DIR"
  chmod 750 "$DATA_DIR"

  if [ ! -f "$ENV_FILE" ]; then
    cat >"$ENV_FILE" <<EOF
APP_NAME=oopssh
APP_ENV=production
SERVER_HOST=0.0.0.0
SERVER_PORT=${SERVER_PORT}
LOG_LEVEL=info
OOPSSH_DATA_DIR=${DATA_DIR}
OOPSSH_FRONTEND_DIR=${FRONTEND_DIR}
OOPSSH_WWW_ROOT=${WWW_ROOT}
OOPSSH_MODE=${MODE}
EOF
    chmod 640 "$ENV_FILE"
  else
    # Keep existing custom env overrides, ensure core paths stay valid, and sync mode/port when changed.
    grep -q '^OOPSSH_DATA_DIR=' "$ENV_FILE" || echo "OOPSSH_DATA_DIR=${DATA_DIR}" >>"$ENV_FILE"
    grep -q '^OOPSSH_FRONTEND_DIR=' "$ENV_FILE" || echo "OOPSSH_FRONTEND_DIR=${FRONTEND_DIR}" >>"$ENV_FILE"
    if [ "$PORT_EXPLICIT" -eq 1 ] || [ -n "${OOPSSH_PORT:-}" ]; then
      set_env_var "SERVER_PORT" "$SERVER_PORT"
    else
      grep -q '^SERVER_PORT=' "$ENV_FILE" || echo "SERVER_PORT=${SERVER_PORT}" >>"$ENV_FILE"
    fi
    if [ "$ACTION" = "install" ] || [ "$MODE_EXPLICIT" -eq 1 ] || [ -n "${OOPSSH_MODE:-}" ]; then
      set_env_var "OOPSSH_MODE" "$MODE"
    else
      grep -q '^OOPSSH_MODE=' "$ENV_FILE" || echo "OOPSSH_MODE=${MODE}" >>"$ENV_FILE"
    fi
  fi

  cat >"$SERVICE_FILE" <<EOF
[Unit]
Description=Oopssh Control Plane (by HeyHayann)
After=network.target

[Service]
Type=simple
WorkingDirectory=${OPT_DIR}
EnvironmentFile=${ENV_FILE}
ExecStart=${INSTALL_BIN}
Restart=always
RestartSec=3
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
EOF
}

verify_health() {
  local port="$SERVER_PORT"
  if [ -f "$ENV_FILE" ]; then
    local env_port
    env_port="$(grep -E '^SERVER_PORT=' "$ENV_FILE" | head -n1 | cut -d= -f2- || true)"
    [ -n "$env_port" ] && port="$env_port"
  fi

  local ok=0
  for _ in $(seq 1 20); do
    if curl -fsS "http://127.0.0.1:${port}/health" >/dev/null 2>&1; then
      ok=1
      break
    fi
    sleep 0.5
  done
  if [ "$ok" -ne 1 ]; then
    echo "${C_RED}[ERR] Oopssh did not respond on http://127.0.0.1:${port}/health${C_RESET}" >&2
    journalctl -u oopssh.service -n 25 --no-pager >>"$LOG_FILE" 2>&1 || true
    return 1
  fi
}

confirm_mode_switch() {
  if [ -z "$PREV_MODE" ] || [ "$PREV_MODE" = "$MODE" ]; then
    return 0
  fi
  if [ ! -x "$INSTALL_BIN" ] && [ ! -f "$ENV_FILE" ]; then
    return 0
  fi

  echo "${C_YELLOW}${C_BOLD}[WARN] Existing Oopssh installation detected with a different mode.${C_RESET}"
  echo "  Installed Mode : ${PREV_MODE}${PREV_VERSION:+ (${PREV_VERSION})}"
  echo "  Requested Mode : ${MODE}"
  echo "  Note           : Only one Oopssh edition runs per VM on the default paths/port (${SERVER_PORT})."
  echo "                   Proceeding replaces the binary, frontend, and systemd unit, updates"
  echo "                   OOPSSH_MODE=${MODE} in ${ENV_FILE}, and keeps ${DATA_DIR} & ${WWW_ROOT}."
  echo ""

  if [ "$FORCE_MODE_SWITCH" -eq 1 ]; then
    echo "  Proceeding with mode switch (--yes/--force)..."
    echo ""
    return 0
  fi

  local reply=""
  if [ -t 0 ]; then
    read -r -p "  Switch Oopssh from '${PREV_MODE}' to '${MODE}'? [y/N]: " reply || true
  elif { exec 3<>/dev/tty; } 2>/dev/null; then
    printf "  Switch Oopssh from '%s' to '%s'? [y/N]: " "$PREV_MODE" "$MODE" >&3
    read -r reply <&3 || true
    exec 3<&-
  else
    echo "${C_RED}[ERR] Refusing to switch '${PREV_MODE}' to '${MODE}' in non-interactive mode.${C_RESET}" >&2
    echo "  Re-run with --force (or --yes) to switch modes, or run 'sudo oopssh update' to update '${PREV_MODE}'." >&2
    exit 1
  fi

  case "${reply:-}" in
    [yY]|[yY][eE][sS])
      echo ""
      ;;
    *)
      echo "  Aborted. Existing '${PREV_MODE}' installation was not modified."
      exit 0
      ;;
  esac
}

run_install_or_update() {
  confirm_mode_switch

  TOTAL_STEPS=8
  render_progress 1 "$TOTAL_STEPS" "Checking Linux host, systemd & CPU architecture..."
  require_linux_systemd
  local arch
  arch="$(detect_arch)"
  TMP_DIR="$(mktemp -d)"

  render_progress 2 "$TOTAL_STEPS" "Resolving GitHub Release tag (${RELEASE_REPO}, mode: ${MODE})..."
  local archive_name="oopssh-${MODE}-linux-${arch}.tar.gz"
  local archive_path="${TMP_DIR}/${archive_name}"
  local checksums_path="${TMP_DIR}/SHA256SUMS.txt"

  if [ -n "$CUSTOM_TARBALL" ]; then
    RELEASE_TAG="local-archive"
    cp "$CUSTOM_TARBALL" "$archive_path"
  else
    RELEASE_TAG="$(resolve_release_tag)"
  fi

  render_progress 3 "$TOTAL_STEPS" "Downloading ${archive_name} (tag: ${RELEASE_TAG})..."
  if [ -z "$CUSTOM_TARBALL" ]; then
    local base_dl="https://github.com/${RELEASE_REPO}/releases/download/${RELEASE_TAG}"
    local mirror_dl="${DEFAULT_MIRROR_URL%/}/${RELEASE_TAG}"
    if ! github_curl "${base_dl}/${archive_name}" "$archive_path" 2>>"$LOG_FILE"; then
      if ! github_curl "${mirror_dl}/${archive_name}" "$archive_path" 2>>"$LOG_FILE"; then
        # Fallback asset naming if release uses generic archive name oopssh-linux-<arch>.tar.gz
        archive_name="oopssh-linux-${arch}.tar.gz"
        archive_path="${TMP_DIR}/${archive_name}"
        if ! github_curl "${base_dl}/${archive_name}" "$archive_path" 2>>"$LOG_FILE"; then
          github_curl "${mirror_dl}/${archive_name}" "$archive_path"
        fi
      fi
    fi
    github_curl "${base_dl}/SHA256SUMS.txt" "$checksums_path" 2>>"$LOG_FILE" \
      || github_curl "${mirror_dl}/SHA256SUMS.txt" "$checksums_path" 2>>"$LOG_FILE" \
      || true
  fi

  render_progress 4 "$TOTAL_STEPS" "Verifying archive SHA-256 checksum..."
  if [ -s "$checksums_path" ] && grep -q " ${archive_name}$" "$checksums_path"; then
    (cd "$TMP_DIR" && grep " ${archive_name}$" "$checksums_path" | sha256sum -c - >>"$LOG_FILE" 2>&1)
  else
    sha256sum "$archive_path" >>"$LOG_FILE"
  fi

  if [ -f "${DATA_DIR}/oopssh.db" ]; then
    cp -f "${DATA_DIR}/oopssh.db" "${DATA_DIR}/oopssh.db.bak"
  fi

  render_progress 5 "$TOTAL_STEPS" "Extracting Oopssh binary & frontend assets..."
  local unpack_dir="${TMP_DIR}/unpack"
  mkdir -p "$unpack_dir"
  tar -xzf "$archive_path" -C "$unpack_dir"

  local bin_src=""
  if [ -f "${unpack_dir}/oopssh" ]; then
    bin_src="${unpack_dir}/oopssh"
  elif [ -f "${unpack_dir}/oopssh-server" ]; then
    bin_src="${unpack_dir}/oopssh-server"
  else
    echo "${C_RED}[ERR] Release archive missing 'oopssh' binary.${C_RESET}" >&2
    return 1
  fi

  systemctl stop oopssh.service >/dev/null 2>&1 || true
  install -m 0755 "$bin_src" "$INSTALL_BIN"

  if [ -d "${unpack_dir}/frontend/dist" ]; then
    rm -rf "$FRONTEND_DIR"
    mkdir -p "$(dirname "$FRONTEND_DIR")"
    cp -r "${unpack_dir}/frontend/dist" "$FRONTEND_DIR"
  fi

  if [ -f "${unpack_dir}/oopssh-runner-exec.sh" ]; then
    install -m 0755 "${unpack_dir}/oopssh-runner-exec.sh" "$RUNNER_BRIDGE_BIN"
  fi
  if [ -f "${unpack_dir}/install.sh" ]; then
    install -m 0755 "${unpack_dir}/install.sh" "$INSTALLER_COPY"
  elif [ -f "$0" ]; then
    install -m 0755 "$0" "$INSTALLER_COPY"
  fi

  render_progress 6 "$TOTAL_STEPS" "Configuring /var/lib/oopssh, /etc/oopssh & system-pm2..."
  ensure_system_pm2_user
  write_systemd_and_env

  render_progress 7 "$TOTAL_STEPS" "Enabling and starting oopssh.service..."
  log_cmd systemctl daemon-reload
  log_cmd systemctl enable oopssh.service
  log_cmd systemctl restart oopssh.service

  render_progress 8 "$TOTAL_STEPS" "Verifying live control-plane health..."
  verify_health

  local vm_ip
  vm_ip="$(detect_vm_ip)"
  local installed_ver
  installed_ver="$("$INSTALL_BIN" --version 2>/dev/null || echo "oopssh")"

  echo ""
  echo "${C_GREEN}${C_BOLD}========================================================================${C_RESET}"
  echo "${C_GREEN}${C_BOLD} [SUCCESS] Oopssh is installed and running!${C_RESET}"
  echo "${C_GREEN}${C_BOLD}========================================================================${C_RESET}"
  echo "  Product      : Oopssh by HeyHayann (${installed_ver})"
  if [ -n "$PREV_MODE" ] && [ "$PREV_MODE" != "$MODE" ]; then
    echo "  Previous     : ${PREV_MODE}${PREV_VERSION:+ (${PREV_VERSION})}"
  elif [ -n "$PREV_VERSION" ] && [ "$PREV_VERSION" != "$installed_ver" ]; then
    echo "  Previous     : ${PREV_VERSION}"
  fi
  echo "  Release Tag  : ${RELEASE_TAG} (mode: ${MODE}, arch: linux/${arch})"
  echo "  Console URL  : http://${vm_ip}:${SERVER_PORT}"
  echo "  Health Check : http://127.0.0.1:${SERVER_PORT}/health"
  echo "  Data Dir     : ${DATA_DIR}"
  echo "  Config File  : ${ENV_FILE}"
  echo ""
  echo "  Next Steps:"
  echo "    1. Open http://${vm_ip}:${SERVER_PORT} in your browser to complete one-time setup."
  echo "    2. Manage service : systemctl status oopssh.service"
  echo "    3. Maintenance    : sudo oopssh update | sudo oopssh repair"
  echo ""
  echo "  License: Copyright (c) 2026 HeyHayann (Bently Rafa) · Proprietary EULA"
  echo "  Website: https://oopssh.com | https://heyhayann.com"
  echo "${C_GREEN}${C_BOLD}========================================================================${C_RESET}"
}

run_repair() {
  TOTAL_STEPS=4
  render_progress 1 "$TOTAL_STEPS" "Checking system directories & permissions..."
  require_linux_systemd
  mkdir -p "$ETC_DIR" "$DATA_DIR" "$WWW_ROOT" "$OPT_DIR"
  chmod 750 "$DATA_DIR"

  render_progress 2 "$TOTAL_STEPS" "Ensuring system-pm2 user & systemd unit..."
  ensure_system_pm2_user
  write_systemd_and_env

  render_progress 3 "$TOTAL_STEPS" "Checking SQLite database & restarting oopssh.service..."
  if [ -f "${DATA_DIR}/oopssh.db" ] && command -v sqlite3 >/dev/null 2>&1; then
    sqlite3 "${DATA_DIR}/oopssh.db" "PRAGMA integrity_check;" >>"$LOG_FILE" 2>&1
  fi
  log_cmd systemctl daemon-reload
  log_cmd systemctl restart oopssh.service

  render_progress 4 "$TOTAL_STEPS" "Verifying live health endpoint..."
  verify_health

  echo ""
  echo "${C_GREEN}${C_BOLD}[SUCCESS] Oopssh repair completed and oopssh.service is active.${C_RESET}"
}

run_uninstall() {
  TOTAL_STEPS=4
  render_progress 1 "$TOTAL_STEPS" "Stopping and disabling oopssh.service..."
  systemctl stop oopssh.service >/dev/null 2>&1 || true
  systemctl disable oopssh.service >/dev/null 2>&1 || true
  rm -f "$SERVICE_FILE"
  systemctl daemon-reload >/dev/null 2>&1 || true

  render_progress 2 "$TOTAL_STEPS" "Removing Oopssh binaries & frontend bundle..."
  rm -f "$INSTALL_BIN" "$RUNNER_BRIDGE_BIN"
  rm -rf "$OPT_DIR"

  render_progress 3 "$TOTAL_STEPS" "Handling configuration & control-plane data..."
  if [ "$PURGE_ALL" -eq 1 ]; then
    rm -rf "$DATA_DIR" "$ETC_DIR"
  fi

  render_progress 4 "$TOTAL_STEPS" "Finalizing uninstall..."
  echo ""
  echo "${C_GREEN}${C_BOLD}[SUCCESS] Oopssh has been removed from this VM.${C_RESET}"
  if [ "$PURGE_ALL" -eq 0 ] || [ "$KEEP_SERVICES" -eq 1 ]; then
    echo "  Preserved: ${WWW_ROOT} (and ${DATA_DIR} unless --purge-all was passed)."
  fi
}

load_existing_env() {
  if [ -x "$INSTALL_BIN" ]; then
    PREV_VERSION="$("$INSTALL_BIN" --version 2>/dev/null || true)"
  fi
  if [ ! -f "$ENV_FILE" ]; then
    return 0
  fi

  local saved_mode=""
  saved_mode="$(grep -E '^OOPSSH_MODE=' "$ENV_FILE" | head -n1 | cut -d= -f2- | tr -d '[:space:]' || true)"
  if [ -n "$saved_mode" ]; then
    PREV_MODE="$(normalize_mode "$saved_mode")"
  fi

  if [ "$ACTION" = "update" ] || [ "$ACTION" = "repair" ]; then
    if [ "$MODE_EXPLICIT" -eq 0 ] && [ -z "${OOPSSH_MODE:-}" ] && [ -n "$PREV_MODE" ]; then
      MODE="$PREV_MODE"
    fi
  fi

  if [ "$PORT_EXPLICIT" -eq 0 ] && [ -z "${OOPSSH_PORT:-}" ]; then
    local saved_port=""
    saved_port="$(grep -E '^SERVER_PORT=' "$ENV_FILE" | head -n1 | cut -d= -f2- | tr -d '[:space:]' || true)"
    if [ -n "$saved_port" ]; then
      SERVER_PORT="$saved_port"
    fi
  fi
}

parse_args "$@"
load_existing_env
require_root
print_banner

case "$ACTION" in
  install|update) run_install_or_update ;;
  repair) run_repair ;;
  uninstall) run_uninstall ;;
esac
