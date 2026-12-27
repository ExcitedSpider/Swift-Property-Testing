#!/bin/bash
# Builds the API reference of the three modules with DocC, which comes with Swift.
#
#   scripts/build-api-reference.sh [output directory]
#
# The default output is docs/api, which is not committed: the Website workflow builds and
# publishes it. Links in the pages only work when they are served at /Swift-Property-Testing/api.
# Any warning from DocC is an error, such as a link to a declaration that was renamed.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
output=${1:-$root/docs/api}
repository=https://github.com/ExcitedSpider/Swift-Property-Testing
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cd "$root"
swift build --target PropertyTemporal
swift build --target PropertyExpectations
products=$(swift build --show-bin-path)
modules=$products
if [ -d "$products/Modules" ]; then modules=$products/Modules; fi

tool() { if command -v xcrun >/dev/null; then xcrun "$@"; else "$@"; fi; }

target=$(swift -print-target-info | sed -n 's/.*"triple" *: *"\(.*\)".*/\1/p' | head -1)
sdk=()
if command -v xcrun >/dev/null; then sdk=(-sdk "$(xcrun --show-sdk-path)"); fi

archives=()
dependencies=()
# PropertyTesting first, since the others link to it.
for module in PropertyTesting PropertyTemporal PropertyExpectations; do
    mkdir -p "$work/graphs/$module"
    tool swift-symbolgraph-extract -module-name "$module" -I "$modules" -target "$target" ${sdk[@]+"${sdk[@]}"} \
        -minimum-access-level public -skip-synthesized-members -output-dir "$work/graphs/$module"
    tool docc convert "Sources/$module/$module.docc" \
        --additional-symbol-graph-dir "$work/graphs/$module" \
        --fallback-display-name "$module" --fallback-bundle-identifier "$module" \
        --fallback-default-module-kind Module \
        --enable-experimental-overloaded-symbol-presentation \
        --enable-experimental-external-link-support ${dependencies[@]+"${dependencies[@]}"} \
        --source-service github --source-service-base-url "$repository/blob/main" --checkout-path "$root" \
        --hosting-base-path Swift-Property-Testing/api \
        --warnings-as-errors \
        --output-path "$work/$module.doccarchive"
    archives+=("$work/$module.doccarchive")
    dependencies+=(--dependency "$work/$module.doccarchive")
done

tool docc merge "${archives[@]}" --synthesized-landing-page-name "Swift property testing" \
    --synthesized-landing-page-kind "API reference" --synthesized-landing-page-topics-style list --output-path "$work/api"
rm -rf "$output"
mkdir -p "$(dirname "$output")"
cp -R "$work/api" "$output"
# DocC has nothing to show at the root.
echo '<!doctype html><meta charset="utf-8"><title>API reference</title><meta http-equiv="refresh" content="0; url=documentation/"><a href="documentation/">API reference</a>' > "$output/index.html"
echo "Wrote $output"
