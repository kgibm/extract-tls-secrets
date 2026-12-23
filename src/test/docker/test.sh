#!/bin/bash

set -e
set -x

echo "test.sh"
CONTAINER_RUNTIME="${CONTAINER_RUNTIME:-docker}"
echo $@

case "$1" in
  "agent") INJECT_TYPE="agent";;
  "attach") INJECT_TYPE="attach";;
  *) echo "Invalid parameter"; exit 1
esac

JAR_PATH=$2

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
TMPROOT="${TMPROOT:-${LOCALROOT}}"
TEST_TMP="$LOCALROOT/target/test/temp"
SECRETS_VOLUME="${SECRETS_VOLUME:-$TEST_TMP/secrets}"
LOCAL_SECRETS_VOLUME="${LOCAL_SECRETS_VOLUME:-$SECRETS_VOLUME}"
JAVA_VERSIONS="${JAVA_VERSIONS:-21 20 19 18 17 16 15 14 13 12 11 10 9 8 7 6}"

$CWD/test_errors.sh $JAR_PATH

rm -r $TEST_TMP || true
mkdir -p $LOCAL_SECRETS_VOLUME

${CONTAINER_RUNTIME} network create ssl-secrets || true

${CONTAINER_RUNTIME} build -f $CWD/Dockerfile.utils $CWD -t ssl-secrets-utils

# Passing "-deststoretype pkcs12" breaks Java 6
cat <<EOF | ${CONTAINER_RUNTIME} run -i --rm --name ssl-secrets-keystore --network none \
  -v $SECRETS_VOLUME:/secrets \
  eclipse-temurin:8 bash
    keytool -genkey -noprompt -alias tomcat -dname "CN=ssl-secrets-tomcat, OU=Unit, O=Company, L=Sofia, ST=Unknown, C=BG" \
      -storepass password -keypass password -keyalg RSA -keystore /secrets/keystore
EOF

for JAVA_IMAGE_TAG in $JAVA_VERSIONS; do

    echo -e "\n" \
      "=============================================\n" \
      "   Java $JAVA_IMAGE_TAG \n" \
      "=============================================\n\n"

  RUNNING_CONTAINERS="$(${CONTAINER_RUNTIME} ps -qa)"
  if [ -n "$RUNNING_CONTAINERS" ]; then
    ${CONTAINER_RUNTIME} stop $RUNNING_CONTAINERS || true
    sleep 5
    ${CONTAINER_RUNTIME} kill $RUNNING_CONTAINERS || true
    sleep 5
    ${CONTAINER_RUNTIME} rm -f --depend $RUNNING_CONTAINERS || true
    sleep 5
  fi

  ${CONTAINER_RUNTIME} build -f $CWD/Dockerfile.tomcat $CWD -t ssl-secrets-tomcat --build-arg JAVA_IMAGE_TAG=$JAVA_IMAGE_TAG

  if [ "$INJECT_TYPE" = "agent" ]; then
    AGENT_OPT="-javaagent:${CONTAINERMOUNT}/$JAR_PATH=/secrets/server.keys"
  fi
  SERVERXML="${SERVERXML:-$CWD/server.xml}"
  # Start Tomcat
  ${CONTAINER_RUNTIME} run -d --name ssl-secrets-tomcat --network ssl-secrets -p 443:443 \
    -v $MACHINEROOT:${CONTAINERMOUNT} \
    -v $SERVERXML/server.xml:/apache-tomcat/conf/server.xml \
    -v $SECRETS_VOLUME:/secrets \
    -e CATALINA_OPTS="$AGENT_OPT -Dkeystore.file=/secrets/keystore " \
    ssl-secrets-tomcat /apache-tomcat/bin/catalina.sh run

  # Wait for tomcat to complete starting up
  while ! ${CONTAINER_RUNTIME} run --network ssl-secrets --rm \
      -v $MACHINEROOT:${CONTAINERMOUNT} -v $SECRETS_VOLUME:/secrets \
      ssl-secrets-tomcat java -cp ${CONTAINERLOCAL}/target/test-classes \
      -Djavax.net.ssl.trustStore=/secrets/keystore -Djavax.net.ssl.trustStorePassword=password \
      name.neykov.secrets.TestURLConnection https://ssl-secrets-tomcat/secret.txt 2> /dev/null;
  do
    sleep 1;
  done

  if [ "$INJECT_TYPE" = "attach" ]; then
    ${CONTAINER_RUNTIME} exec ssl-secrets-tomcat java -jar ${CONTAINERLOCAL}/$JAR_PATH list
    ${CONTAINER_RUNTIME} exec ssl-secrets-tomcat java -jar ${CONTAINERLOCAL}/$JAR_PATH 1 /secrets/server.keys
  fi
  ${CONTAINER_RUNTIME} logs ssl-secrets-tomcat

  # Start tcpdump listening on the tomcat port
  ${CONTAINER_RUNTIME} run --privileged -d --name ssl-secrets-tcpdump --rm --network container:ssl-secrets-tomcat \
    -v $SECRETS_VOLUME:/secrets ssl-secrets-utils \
    tcpdump 'port 443' -Uw /secrets/secrets.pcap

  for PROTO in "TLSv1.3" "TLSv1.1"; do

    case "$PROTO-$JAVA_IMAGE_TAG" in
      "TLSv1.3-6"|"TLSv1.3-7"|"TLSv1.3-9"|"TLSv1.3-10") continue;;
    esac

    echo -e "\n" \
      "=============================================\n" \
      "   Java $JAVA_IMAGE_TAG - $PROTO\n" \
      "=============================================\n\n"

    rm $SECRETS_VOLUME/client.keys $SECRETS_VOLUME/server.keys || true

    # Run a test request
    ${CONTAINER_RUNTIME} run --network ssl-secrets --rm \
      -v $MACHINEROOT:${CONTAINERMOUNT} -v $SECRETS_VOLUME:/secrets \
      ssl-secrets-tomcat java -cp ${CONTAINERLOCAL}/target/test-classes \
      -Djavax.net.ssl.trustStore=/secrets/keystore -Djavax.net.ssl.trustStorePassword=password \
      -Dhttps.protocols=$PROTO \
      -Djdk.tls.client.protocols=$PROTO \
      -javaagent:${CONTAINERMOUNT}/$JAR_PATH=/secrets/client.keys \
      name.neykov.secrets.TestURLConnection https://ssl-secrets-tomcat/secret.txt

    # Show captured keys
    ${CONTAINER_RUNTIME} run --rm --network none \
      -v $SECRETS_VOLUME:/secrets \
      ssl-secrets-utils \
      cat /secrets/server.keys /secrets/client.keys

      sleep 1

    LAST_STREAM_ID=$(${CONTAINER_RUNTIME} run --rm --network none \
      -v $SECRETS_VOLUME:/secrets \
      ssl-secrets-utils tshark \
      -nr /secrets/secrets.pcap \
      -T fields -e tcp.stream | sort -n | tail -1 )

      sleep 1

    # Check we can decrypt the capture using the server keys
    ${CONTAINER_RUNTIME} run --rm --network none \
      -v $SECRETS_VOLUME:/secrets \
      ssl-secrets-utils tshark \
      -o "tls.keylog_file:/secrets/server.keys" \
      -nr /secrets/secrets.pcap -q -z follow,http,ascii,$LAST_STREAM_ID | \
      grep 'PLAIN TEXT'

    # Check we can decrypt the capture using the client keys
    ${CONTAINER_RUNTIME} run --rm --network none \
      -v $SECRETS_VOLUME:/secrets \
      ssl-secrets-utils tshark \
      -o "tls.keylog_file:/secrets/client.keys" \
      -nr /secrets/secrets.pcap -q -z follow,http,ascii,$LAST_STREAM_ID | \
      grep 'PLAIN TEXT'

  done
done

${CONTAINER_RUNTIME} rm -f --depend $(${CONTAINER_RUNTIME} ps -qa)
