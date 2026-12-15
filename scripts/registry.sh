#!/usr/bin/env bash
# registry.sh check|publish: what CI runs (.github/workflows/publish.yml).
#
#   check    validate every Module, then validate and simulate every Blueprint
#            (patterns/ and deprecated/) with its imports pointed at the Modules
#            in this checkout, so a Module and its Blueprint can change together.
#   publish  push each Module, then each Blueprint, whose name:version is not
#            on the registry yet; then republish, with --overwrite, each
#            deprecated/<version>/<name>/ changed between BEFORE and AFTER.
#
# Environment:
#   INRUN        the inrun CLI (default: inrun)
#   REGISTRY     where patterns live (default: ghcr.io/intentd/registry/patterns)
#   GHCR_TOKEN   token that reads the registry, to see what is published
#   PUSH_FLAGS   extra flags for inrun push (e2e gate settings)
#   BEFORE/AFTER the pushed range; deprecated/ changed in it is republished.
#                BEFORE empty or all zeros: every deprecated pattern.
set -euo pipefail

INRUN=${INRUN:-inrun}
REGISTRY=${REGISTRY:-ghcr.io/intentd/registry/patterns}
read -r -a push_flags <<<"${PUSH_FLAGS:-}"

modules() { ls patterns/modules/*/module.yaml; }
blueprints() { ls patterns/blueprints/*/blueprint.yaml; }
meta() { yq -r ".metadata.$2" "$1"; }

# published <modules|blueprints> <name> <version>: 0 if the tag exists.
published() {
	local code
	code=$(curl -s -o /dev/null -w '%{http_code}' \
		-H "Authorization: Bearer $(printf %s "${GHCR_TOKEN:?GHCR_TOKEN is required}" | base64 -w0)" \
		-H 'Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.oci.image.index.v1+json' \
		"https://${REGISTRY%%/*}/v2/${REGISTRY#*/}/$1/$2/manifests/$3")
	case $code in
	200) return 0 ;;
	404) return 1 ;;
	*) echo "registry answered $code for $1/$2:$3" >&2 && exit 1 ;;
	esac
}

check() {
	local tmp f n v
	for f in $(modules); do $INRUN validate -f "$f"; done
	tmp=$(mktemp -d)
	cp -r patterns "$tmp/"
	[ -d deprecated ] && cp -r deprecated "$tmp/"
	# An import of a Module at the version in this checkout reads the local file.
	for f in $(modules); do
		n=$(meta "$f" name) v=$(meta "$f" version)
		grep -rl --include=blueprint.yaml "oci://$REGISTRY/modules/$n:$v" "$tmp" |
			xargs -r sed -i "s#oci://$REGISTRY/modules/$n:$v\$#$tmp/$f#"
	done
	for f in "$tmp"/patterns/blueprints/*/blueprint.yaml "$tmp"/deprecated/*/*/blueprint.yaml; do
		[ -f "$f" ] || continue
		echo "== ${f#"$tmp"/}"
		$INRUN validate -f "$f"
		[ -f "$(dirname "$f")/test/simulate.yaml" ] && $INRUN simulate -f "$(dirname "$f")/test/simulate.yaml"
	done
}

changed_deprecated() {
	if [ -z "${BEFORE:-}" ] || [ -z "${BEFORE//0/}" ]; then
		ls -d deprecated/*/*/ 2>/dev/null || true
	else
		git diff --name-only "$BEFORE" "${AFTER:-HEAD}" -- deprecated/ | cut -d/ -f1-3 | sort -u
	fi
}

publish() {
	local f d
	for f in $(modules); do
		published modules "$(meta "$f" name)" "$(meta "$f" version)" && continue
		$INRUN push "$(dirname "$f")"
	done
	for f in $(blueprints); do
		published blueprints "$(meta "$f" name)" "$(meta "$f" version)" && continue
		$INRUN pull -f "$f"
		$INRUN push "$(dirname "$f")" "${push_flags[@]}"
	done
	for d in $(changed_deprecated); do
		f=${d%/}/blueprint.yaml
		[ -f "$f" ] || continue # removed in this push
		$INRUN pull -f "$f"
		$INRUN push "$(dirname "$f")" --overwrite "${push_flags[@]}"
	done
}

case ${1:-} in
check | publish) "$1" ;;
*) echo "usage: $0 check|publish" >&2 && exit 2 ;;
esac
