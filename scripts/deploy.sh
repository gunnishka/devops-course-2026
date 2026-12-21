#!/usr/bin/env bash
set -euo pipefail

root=$(git -C "$(dirname -- "$0")" rev-parse --show-toplevel)
case "$#" in
    0) mode=() ;;
    1) if [[ "$1" == --dry-run ]]; then mode=(--dry-run); else echo 'Usage: deploy.sh [--dry-run]' >&2; exit 1; fi ;;
    *) echo 'Usage: deploy.sh [--dry-run]' >&2; exit 1 ;;
esac
if [[ ! -f "$root/site/index.html" ]]; then
    echo 'site/index.html is required' >&2
    exit 1
fi
if [[ -n "$(git -C "$root" status --porcelain --untracked-files=normal)" ]]; then
    echo 'Commit or move pending changes before deploying' >&2
    exit 1
fi
cert=${DEVOPS_CA_CERT:-"$HOME/devops.crt"}
if [[ ${#mode[@]} -eq 0 && ! -r "$cert" ]]; then
    echo 'Set DEVOPS_CA_CERT to the local public certificate' >&2
    exit 1
fi
rsync -avz --delete --chmod=D755,F644 "${mode[@]}" \
    -e "${DEVOPS_SSH:-ssh} -o BatchMode=yes -o ConnectTimeout=8" \
    "$root/site/" 'devops:/var/www/devops-site/'
if (( ${#mode[@]} )); then exit 0; fi
if ! curl --fail --silent --show-error --max-time 10 --cacert "$cert" \
    "${DEVOPS_SITE_URL:-https://devops.local}/" >/dev/null; then
    exit 1
fi
printf 'Deployed %s\n' "$(git -C "$root" rev-parse --short HEAD)"

