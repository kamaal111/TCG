#!/usr/bin/env bash

set -euo pipefail

if [[ $# -lt 2 ]]; then
    echo "Usage: $0 <rules-package> <file-or-directory> ..." >&2
    exit 2
fi

package_path=$1
shift

rules=$(swift package --package-path "$package_path" describe --type json | node --input-type=module -e '
    import { readFileSync } from "node:fs";
    const { products } = JSON.parse(readFileSync(0, "utf8"));
    const rules = products.filter(product => Object.hasOwn(product.type, "executable"));
    process.stdout.write(rules.map(product => product.name).sort().join("\n"));
')
if [[ -z "$rules" ]]; then
    echo "No executable Swift lint rules found in $package_path" >&2
    exit 1
fi

swift build --package-path "$package_path"
binary_dir=$(swift build --package-path "$package_path" --show-bin-path)

status=0
while IFS= read -r rule; do
    if ! "$binary_dir/$rule" "$@"; then
        status=1
    fi
done <<< "$rules"
exit "$status"
