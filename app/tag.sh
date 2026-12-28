#!/bin/sh
# Image tag: the app's commit plus a hash of how it is packaged, so the same
# input always gives the same tag, here and in GitHub Actions.
cd "$(dirname "$0")"
echo "$(cut -c1-7 SOURCE_REF)-$(cat Dockerfile Dockerfile.dockerignore nginx.conf | sha256sum | cut -c1-7)"
