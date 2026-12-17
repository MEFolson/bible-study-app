#!/usr/bin/env bash
# Install the Gradle init script that searches the Maven Central mirror first.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
mkdir -p "${HOME}/.gradle/init.d"
cp "${root}/app/android/mirror.init.gradle" "${HOME}/.gradle/init.d/maven-central-mirror.init.gradle"
echo "Gradle will search the Maven Central mirror before Maven Central"
