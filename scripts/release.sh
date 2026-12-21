#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "$*" >&2; exit 1; }
case "${1:-}" in
    --package|--publish) mode=$1 ;;
    *) fail "Usage: scripts/release.sh --package | --publish" ;;
esac
[[ $# == 1 ]] || fail "Unexpected argument"
[[ -z $(git status --porcelain) ]] || fail "Commit changes before releasing."
[[ $(uname -m) == arm64 ]] || fail "Build on Apple silicon."

repo=Elephruit/dockmate
commit=$(git rev-parse HEAD)
team=6YXGZMLWFB
identity="Developer ID Application: Moo Cow Games LLC ($team)"
profile=DockMate
mkdir -p build
out=$(mktemp -d "$PWD/build/release.XXXXXXXX")
echo "Release directory: $out"
mkdir "$out/source"
git archive "$commit" | tar -x -C "$out/source"
cd "$out/source"
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Expected a three-part version."
tag=v$version
zip=DockMate-$version-macOS-arm64.zip

check_target() {
    [[ $(gh api "repos/$repo/commits/main" --jq .sha) == "$commit" ]] ||
        fail "Push the release commit to main first."
    tags=$(git ls-remote "https://github.com/$repo.git" "refs/tags/$tag")
    [[ -z $tags ]] || fail "$tag already exists."
}

if [[ $mode == --publish ]]; then check_target; fi
xcrun notarytool history --keychain-profile "$profile" >/dev/null
swift test
DOCKMATE_SIGN_IDENTITY="$identity" ./scripts/build-app.sh
app=build/DockMate.app
ditto -c -k --keepParent "$app" "$out/submission.zip"
xcrun notarytool submit "$out/submission.zip" --keychain-profile "$profile" \
    --wait --output-format json > "$out/submission.json"
cat "$out/submission.json"
[[ $(plutil -extract status raw "$out/submission.json") == Accepted ]] ||
    fail "Apple did not accept the build."
xcrun stapler staple "$app"
ditto -c -k --keepParent "$app" "$out/$zip"
cd "$out"
ditto -x -k "$zip" verify
app=verify/DockMate.app
codesign --verify --strict -R="anchor apple generic and certificate leaf[subject.OU] = \"$team\" and identifier \"local.elephruit.DockMate\"" "$app"
xcrun stapler validate "$app"
spctl --assess --type execute -vv "$app"
checksum=$(shasum -a 256 "$zip" | awk '{print $1}')
echo "$checksum  $zip"
[[ $mode == --publish ]] || exit 0

check_target
printf 'Download **%s**, unzip it and drag DockMate into Applications. Requires Apple silicon and macOS 13 or later. Signed by Moo Cow Games LLC and notarized by Apple.\n\nSHA-256 `%s`\n' "$zip" "$checksum" > notes.md
gh release create "$tag" "$zip" --repo "$repo" --target "$commit" \
    --title "DockMate $version for Apple silicon" --notes-file notes.md --generate-notes
gh release download "$tag" --repo "$repo" --pattern "$zip" --dir downloaded
cmp "$zip" "downloaded/$zip"
echo "Verified GitHub download for $tag."
