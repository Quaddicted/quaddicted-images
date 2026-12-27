#!/usr/bin/env bash
# Losslessly optimize PNG, JPEG and WebP images added or modified in a pull
# request and push the smaller files back to the pull request branch.
set -euo pipefail

readonly BASE_SHA="${BASE_SHA:?BASE_SHA is not set}"
readonly PR_BRANCH="${PR_BRANCH:?PR_BRANCH is not set}"

merge_base="$(git merge-base "$BASE_SHA" HEAD)"
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

optimize_png() {
    local src="$1" dst="$2"
    oxipng -o 3 --strip safe "$src" --out "$dst" >/dev/null
}

optimize_jpeg() {
    local src="$1" dst="$2"
    jpegoptim --stdout "$src" >"$dst"
}

optimize_webp() {
    local src="$1" dst="$2"
    cwebp -quiet -lossless "$src" -o "$dst" >/dev/null 2>&1
}

is_smaller() {
    local original="$1" candidate="$2"
    (( $(stat -c%s "$candidate") < $(stat -c%s "$original") ))
}

git diff --name-only --diff-filter=AM "$merge_base" HEAD -- 'by-sha256/**' |
    while IFS= read -r path; do
        case "$path" in
            *.png|*.PNG) optimizer=optimize_png ;;
            *.jpg|*.jpeg|*.JPG|*.JPEG) optimizer=optimize_jpeg ;;
            *.webp|*.WEBP) optimizer=optimize_webp ;;
            *) continue ;;
        esac
        [ -f "$path" ] || continue
        candidate="$tmpdir/candidate"
        if "$optimizer" "$path" "$candidate" && is_smaller "$path" "$candidate"; then
            saved=$(( $(stat -c%s "$path") - $(stat -c%s "$candidate") ))
            mv "$candidate" "$path"
            printf '%s\t%s bytes saved\n' "$path" "$saved"
        else
            printf '%s\talready optimal\n' "$path"
        fi
    done

if [ -z "$(git status --porcelain -- by-sha256)" ]; then
    echo "All images are already optimally compressed."
    exit 0
fi

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git add -u -- by-sha256
git commit -m "Losslessly optimize images"
git push origin "HEAD:$PR_BRANCH"
echo "Pushed optimized images to $PR_BRANCH."
