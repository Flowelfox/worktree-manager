#!/usr/bin/env bash
# wt installer script

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
BOLD='\033[1m'
NC='\033[0m'

# Configuration
INSTALL_DIR="${HOME}/.local/bin"
COMPLETION_DIR="${HOME}/.local/share/bash-completion/completions"
WRAPPER_DIR="${HOME}/.local/share/wt"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASHRC="${HOME}/.bashrc"

log_info() {
    echo -e "${BLUE}ℹ${NC} $1"
}

log_success() {
    echo -e "${GREEN}✓${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}⚠${NC} $1"
}

log_error() {
    echo -e "${RED}✗${NC} $1" >&2
}

die() {
    log_error "$1"
    exit 1
}

confirm() {
    local prompt="$1"
    local response
    read -r -p "$prompt [y/N] " response
    [[ "$response" =~ ^[Yy]$ ]]
}

echo ""
echo -e "${BOLD}wt installer${NC}"
echo "============================================"
echo ""

# Check dependencies
log_info "Checking dependencies..."

# Git
if ! command -v git &>/dev/null; then
    die "git is required but not installed"
fi
log_success "git found"

# Tmux
if ! command -v tmux &>/dev/null; then
    log_warn "tmux not found - tmux integration will not work"
else
    log_success "tmux found"
fi

# Bash version
bash_version="${BASH_VERSION%%.*}"
if [[ "$bash_version" -lt 4 ]]; then
    log_warn "Bash 4+ recommended (found ${BASH_VERSION})"
else
    log_success "Bash ${BASH_VERSION} found"
fi

echo ""

# Create directories
log_info "Creating directories..."
mkdir -p "$INSTALL_DIR"
mkdir -p "$COMPLETION_DIR"
mkdir -p "$WRAPPER_DIR"

# Copy main script
log_info "Installing wt script..."
if [[ -f "${SCRIPT_DIR}/wt" ]]; then
    cp "${SCRIPT_DIR}/wt" "${INSTALL_DIR}/wt"
    chmod +x "${INSTALL_DIR}/wt"
    log_success "Installed ${INSTALL_DIR}/wt"
else
    die "wt script not found in ${SCRIPT_DIR}"
fi

# Copy completion
log_info "Installing bash completion..."
if [[ -f "${SCRIPT_DIR}/completions/wt.bash" ]]; then
    cp "${SCRIPT_DIR}/completions/wt.bash" "${COMPLETION_DIR}/wt"
    log_success "Installed ${COMPLETION_DIR}/wt"
else
    log_warn "Completion file not found, skipping"
fi

# Copy shell wrapper
log_info "Installing shell wrapper..."
if [[ -f "${SCRIPT_DIR}/wt.sh" ]]; then
    cp "${SCRIPT_DIR}/wt.sh" "${WRAPPER_DIR}/wt.sh"
    log_success "Installed ${WRAPPER_DIR}/wt.sh"
else
    log_warn "Shell wrapper not found, skipping"
fi

echo ""

# Add wrapper to .bashrc if not already present
WRAPPER_SOURCE="source \"${WRAPPER_DIR}/wt.sh\""
if [[ -f "$BASHRC" ]] && grep -qF "wt.sh" "$BASHRC"; then
    log_info "Shell wrapper already in .bashrc"
else
    log_info "Adding shell wrapper to .bashrc..."
    echo "" >> "$BASHRC"
    echo "# wt - Git Worktree Manager" >> "$BASHRC"
    echo "$WRAPPER_SOURCE" >> "$BASHRC"
    log_success "Added to .bashrc"
fi

echo ""

# Check PATH
if [[ ":$PATH:" != *":${INSTALL_DIR}:"* ]]; then
    log_warn "${INSTALL_DIR} is not in your PATH"
    echo ""
    echo "Add this to your ~/.bashrc:"
    echo -e "${BOLD}    export PATH=\"\$HOME/.local/bin:\$PATH\"${NC}"
    echo ""
fi

# Check for wtp
if ! command -v wtp &>/dev/null; then
    echo ""
    log_warn "wtp is not installed (optional, for advanced features)"
    if command -v npm &>/dev/null; then
        if confirm "Install wtp via npm?"; then
            npm install -g wtp
            log_success "wtp installed"
        fi
    else
        log_info "Install wtp later: npm install -g wtp"
    fi
fi

echo ""
echo "============================================"
log_success "Installation complete!"
echo ""
echo -e "${BOLD}Quick start:${NC}"
echo "    cd your-git-repo"
echo "    wt init                                  # Initialize"
echo "    wt new feature/TICKET-123/description   # Create worktree"
echo "    wt list                                  # List worktrees"
echo "    wt help                                  # Full help"
echo ""
echo "If wt is not found, restart your shell or run:"
echo -e "${BOLD}    source ~/.bashrc${NC}"
echo ""
