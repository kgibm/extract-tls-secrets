#!/bin/sh
set -e

# TODO: wanted to also test Java 21, but Liberty Java 21 images are a JRE instead of a JDK so the agent doesn't work.
BASE_IMAGE="${BASE_IMAGE:-icr.io/appcafe/websphere-liberty:kernel-java17-openj9-ubi}"
if [ "${BASE_IMAGE}" = "" ]; then
  echo "Select the base image:"
  echo "  1) icr.io/appcafe/websphere-liberty:kernel-java17-openj9-ubi"
  while true; do
    printf "Enter choice: "
    read -r choice
    case "$choice" in
      1) BASE_IMAGE=icr.io/appcafe/websphere-liberty:kernel-java17-openj9-ubi; break ;;
      *) echo "Invalid choice."; exit 1 ;;
    esac
  done
fi

TLS_PROTOCOLS="${TLS_PROTOCOLS}"
if [ "${TLS_PROTOCOLS}" = "" ]; then
  echo "Select the TLS protocol:"
  echo "  1) TLSv1.2"
  echo "  2) TLSv1.3"
  while true; do
    printf "Enter choice: "
    read -r choice
    case "$choice" in
      1) TLS_PROTOCOLS="TLSv1.2"; break ;;
      2) TLS_PROTOCOLS="TLSv1.3"; break ;;
      *) echo "Invalid choice."; exit 1 ;;
    esac
  done
fi

rm extract-tls-secrets*.jar
mvn clean package
cp target/extract-tls-secrets*.jar .
podman stop liberty >/dev/null 2>&1 || true
podman build -f Containerfile --build-arg BASE_IMAGE="${BASE_IMAGE}" -t liberty .
podman run -p 443:9443 --env TLS_PROTOCOLS="${TLS_PROTOCOLS}" --name liberty --rm liberty &
sleep 3
podman exec -it liberty java -jar /tmp/extract-tls-secrets-6.0.4-SNAPSHOT.jar attach 1 /tmp/serverhandshakes.log
curl -k https://localhost/helloworld
podman exec -it liberty cat /tmp/serverhandshakes.log || true
podman exec -it liberty cat /logs/messages.log
podman stop liberty
