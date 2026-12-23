#!/bin/sh
set -e
mvn clean package
cp target/extract-tls-secrets*.jar .
echo "Select the base image:"
echo "  1) icr.io/appcafe/websphere-liberty:kernel-java17-openj9-ubi"
echo "  2) icr.io/appcafe/websphere-liberty:kernel-java21-openj9-ubi"
while true; do
  printf "Enter choice [1-2]: "
  read -r choice
  case "$choice" in
    1) BASE_IMAGE=icr.io/appcafe/websphere-liberty:kernel-java17-openj9-ubi; break ;;
    2) BASE_IMAGE=icr.io/appcafe/websphere-liberty:kernel-java21-openj9-ubi; break ;;
    *) echo "Invalid choice."; exit 1 ;;
  esac
done
podman build -f Containerfile --build-arg BASE_IMAGE="${BASE_IMAGE}" -t liberty .
podman run -p 443:9443 --name liberty --rm liberty &
sleep 5
podman exec -it liberty java -jar /tmp/extract-tls-secrets-6.0.1-SNAPSHOT.jar attach 1 /tmp/serverhandshakes.log
curl -k https://localhost/helloworld
podman exec -it liberty cat /tmp/serverhandshakes.log
  # [2026-12-23T05:06:38.369408Z] [0x34] ets: SSLSessionImpl.setMasterSecret called
  # [2026-12-23T05:06:38.369323Z] [0x34] ets: session key: F93681C95A86915DCB0925175DE0AF179F3C75974597EA663189BEB28AD5B922 Peer host info null, CipherSuite: TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384, Protocol: TLSv1.2
  # [2026-12-23T05:06:38.375129Z] [0x34] ets: SSLTrafficKeyDerivation.createKeyDerivation called
  # [2026-12-23T05:06:38.375038Z] [0x34] ets: session key: F93681C95A86915DCB0925175DE0AF179F3C75974597EA663189BEB28AD5B922 Peer host info null, CipherSuite: TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384, Protocol: TLSv1.2
  # [2026-12-23T05:06:38.377068Z] [0x34] ets: ServerHandshakeContext.handshakeCredentials named groups shows: x25519
  # [2026-12-23T05:06:38.377197Z] [0x34] ets: ServerHandshakeContext.handshakeSession
  # [2026-12-23T05:06:38.377169Z] [0x34] ets: session key: F93681C95A86915DCB0925175DE0AF179F3C75974597EA663189BEB28AD5B922 Peer host info null, CipherSuite: TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384, Protocol: TLSv1.2
podman exec -it liberty cat /logs/messages.log
podman stop liberty
