#!/usr/bin/env bash
# Render the AUR files for the version in Cargo.toml.
# Usage (from the repo root, not as root): packaging/aur/render.sh <empty-outdir>
set -euo pipefail

pkg=asus-rog-touchpad-numpad
out=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

version_of() { sed -n 's/^version = "\(.*\)"/\1/p' | head -n1; }

version=$(version_of < Cargo.toml)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Unsupported version: '$version'" >&2; exit 1; }

# An existing tag wins, so packaging-only fixes rebuild the released source.
# Otherwise the workflow tags HEAD after publishing.
commit=$(git rev-parse --verify --quiet "refs/tags/v$version^{commit}") ||
    commit=$(git rev-parse HEAD)
git merge-base --is-ancestor "$commit" HEAD ||
    { echo "Tag v$version is not part of this branch." >&2; exit 1; }
[[ $(git show "$commit:Cargo.toml" | version_of) == "$version" ]] ||
    { echo "Cargo.toml at tag v$version has a different version." >&2; exit 1; }

git clone -q "https://aur.archlinux.org/$pkg.git" "$tmp/aur"
old_ver=$(sed -n 's/^pkgver=//p' "$tmp/aur/PKGBUILD")
old_rel=$(sed -n 's/^pkgrel=//p' "$tmp/aur/PKGBUILD")
order=$(vercmp "$version" "$old_ver")
(( order >= 0 )) || { echo "Refusing to downgrade $old_ver to $version." >&2; exit 1; }

render() {
    sed "s/@PKGVER@/$version/; s/@PKGREL@/$1/; s/@COMMIT@/$commit/" \
        packaging/aur/PKGBUILD.in > "$out/PKGBUILD"
}

cp "$pkg.install" "$out/"
rel=1
if (( order == 0 )); then
    rel=$old_rel
    render "$rel"
    # Same version but different packaging needs a new pkgrel
    if ! cmp -s "$out/PKGBUILD" "$tmp/aur/PKGBUILD" ||
        ! cmp -s "$out/$pkg.install" "$tmp/aur/$pkg.install"; then
        rel=$((old_rel + 1))
    fi
fi
render "$rel"
(cd "$out" && makepkg --printsrcinfo > .SRCINFO)

echo "Rendered $pkg $version-$rel from $commit (AUR has $old_ver-$old_rel)"
