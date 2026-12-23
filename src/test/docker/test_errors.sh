#!/bin/bash

set -x

echo "test_errors.sh"
echo $@

JAR_PATH=$1

CWD="$( cd "$(dirname "$0")" ; pwd -P )"
if [ "${LOCALROOT}" != "" ]; then
  rm -rf "${LOCALROOT}/extract-tls-secrets"
  mkdir -p "${LOCALROOT}/extract-tls-secrets"
  cp -r "$CWD/../../../." "${LOCALROOT}/extract-tls-secrets/"
fi

LOCALROOT="${LOCALROOT:-$( cd "$CWD/../../.." && pwd )}"
MACHINEROOT="${MACHINEROOT:-${LOCALROOT}}"
CONTAINERMOUNT="${CONTAINERMOUNT:-/project}"
CONTAINERLOCAL="${CONTAINERLOCAL:-/project}"
CONTAINER_RUNTIME="${CONTAINER_RUNTIME:-docker}"

#${CONTAINER_RUNTIME} image pull eclipse-temurin:8
#${CONTAINER_RUNTIME} image pull eclipse-temurin:8-jre
#${CONTAINER_RUNTIME} image pull eclipse-temurin:11-jre

OUT=$(${CONTAINER_RUNTIME} run --rm --network none \
  -v $MACHINEROOT:${CONTAINERMOUNT} \
  eclipse-temurin:8 \
  java -jar ${CONTAINERLOCAL}/$JAR_PATH 2>&1)

[[ "$OUT" == *"Missing required argument"* ]] || exit 1
[[ "$OUT" == *"Usage"* ]] || exit 1

OUT=$(${CONTAINER_RUNTIME} run --rm --network none \
  -v $MACHINEROOT:${CONTAINERMOUNT} \
  eclipse-temurin:8-jre \
  java -jar ${CONTAINERLOCAL}/$JAR_PATH list 2>&1)

[[ "$OUT" == *"Invalid JAVA_HOME environment variable"* ]] || exit 1
[[ "$OUT" == *"Must point to a local JDK installation containing a 'lib/tools.jar'"* ]] || exit 1

OUT=$(${CONTAINER_RUNTIME} run --rm --network none \
  -v $MACHINEROOT:${CONTAINERMOUNT} \
  eclipse-temurin:11-jre \
  java -jar ${CONTAINERLOCAL}/$JAR_PATH list 2>&1)

[[ "$OUT" == *"No access to JDK classes. Make sure to use the java executable from a JDK install."* ]] || exit 1

OUT=$(${CONTAINER_RUNTIME} run --rm --network none \
  -v $MACHINEROOT:${CONTAINERMOUNT} \
  eclipse-temurin:8 \
  bash -c "unset JAVA_HOME; java -jar ${CONTAINERLOCAL}/$JAR_PATH list 2>&1")

[[ "$OUT" == *"No JAVA_HOME environment variable found. Must point to a local JDK installation"* ]] || exit 1

OUT=$(${CONTAINER_RUNTIME} run --rm --network none \
  -v $MACHINEROOT:${CONTAINERMOUNT} \
  eclipse-temurin:8 \
  bash -c "JAVA_HOME=/tmp java -jar ${CONTAINERLOCAL}/$JAR_PATH list 2>&1")

[[ "$OUT" == *"Invalid JAVA_HOME environment variable"* ]] || exit 1
[[ "$OUT" == *"Must point to a local JDK installation containing a 'lib/tools.jar'"* ]] || exit 1
