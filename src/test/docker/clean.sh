#!/bin/bash
CONTAINER_RUNTIME="${CONTAINER_RUNTIME:-docker}"
${CONTAINER_RUNTIME} image rm ssl-secrets-utils | true
${CONTAINER_RUNTIME} image rm ssl-secrets-tomcat | true
