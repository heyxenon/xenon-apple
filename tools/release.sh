#!/bin/sh
# Uploads release files: tools/release.sh <version> [files...]
# release-please creates the release and its notes; this uploads the files onto it,
# or creates the release with notes from git log if there is none yet,
# then starts the sign-release workflow, which signs every file on GitHub.
# Builds and app signing happen on our own machines; no keys go to GitHub.
set -e
[ $# -ge 1 ] || { echo "usage: $0 <version> [files...]" >&2; exit 2; }
version=$1; shift
tag="v$version"
if gh release view "$tag" >/dev/null 2>&1; then
	[ $# -eq 0 ] || gh release upload "$tag" "$@" --clobber
else
	last=$(git describe --tags --abbrev=0 2>/dev/null || true)
	git log --first-parent --format='- %s' ${last:+"$last..HEAD"} |
		gh release create "$tag" "$@" --title "xenon for Apple $version" --notes-file -
fi
[ $# -eq 0 ] || gh workflow run sign-release.yml --ref main -f tag="$tag"
