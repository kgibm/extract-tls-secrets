# rm extract-tls-secrets*.jar
# mvn clean package
# cp target/extract-tls-secrets*.jar .
# podman build -f Containerfile --build-arg BASE_IMAGE="icr.io/appcafe/websphere-liberty:kernel-java17-openj9-ubi" -t liberty .
# podman run -p 443:9443 --env TLS_PROTOCOLS="TLSv1.3" --name liberty --rm liberty &
# podman exec -it liberty java -jar /tmp/extract-tls-secrets-6.0.3-SNAPSHOT.jar attach 1 /tmp/serverhandshakes.log
# curl -k https://localhost/helloworld
# podman exec -it liberty cat /tmp/serverhandshakes.log
  # [2026-12-23T22:30:54.949185Z] [0x3f] ets: Server handshake finished. Named group found: x25519 ; session key: DDA539E8C282FE8410D403C0DEBABC07102B4E21D1C8B98FC39B87BCBDADE277, cipher suite: TLS_AES_256_GCM_SHA384, protocol: TLSv1.3, peer host info null
# podman exec -it liberty java -jar /tmp/extract-tls-secrets-6.0.3-SNAPSHOT.jar detach 1
# podman stop liberty

ARG BASE_IMAGE

FROM ${BASE_IMAGE}

COPY --chown=default:root server.xml /config/

RUN features.sh

COPY --chown=default:root helloworldjsp.war /config/apps

COPY --chown=default:root extract-tls-secrets*.jar /tmp/

RUN configure.sh
