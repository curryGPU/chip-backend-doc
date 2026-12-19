#!/usr/bin/env bash
# 本地编译指定 tag 的讲义并上传到 GitHub Release
# 用法：git tag -a v0.3.0 -m v0.3.0 && git push origin v0.3.0 && scripts/release.sh v0.3.0
set -euo pipefail

TAG="${1:?用法: scripts/release.sh vX.Y.Z（tag 需已推送到 origin）}"
cd "$(git rev-parse --show-toplevel)"

# 只编译 tag 对应的提交，工作区未提交的改动不会混进 PDF
BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT
git archive "$TAG" | tar x -C "$BUILD"
# 复用本地 TikZ 缓存，未改动的图不重画
[ -d tikz-cache ] && cp -r tikz-cache "$BUILD/"

make -C "$BUILD" JOBS="$(nproc)"
# GitHub 会改写非 ASCII 的 Release 资产文件名，因此改用英文名发布
PDF="$BUILD/chip-backend-notes.pdf"
cp "$BUILD/讲义.pdf" "$PDF"

if gh release view "$TAG" >/dev/null 2>&1; then
  gh release upload "$TAG" "$PDF" --clobber
else
  gh release create "$TAG" "$PDF" --verify-tag --title "$TAG" --generate-notes
fi
