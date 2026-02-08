#!/usr/bin/env bash

# Creates a self-signed certificate with a 10-year validity period.
generate_self_signed_cert() {
    selfSignDomainName="localhost"
    selfSignDomainIp="127.0.0.1"
    openssl req -x509 \
        -newkey rsa\:4096 \
        -sha256 \
        -nodes \
        -days 3650 \
        -keyout .certs/${selfSignDomainName}.key \
        -out .certs/${selfSignDomainName}.pem \
        -subj "/CN=${selfSignDomainName}" \
        -addext "subjectAltName=DNS\:${selfSignDomainName},DNS\:*.${selfSignDomainName},IP\:${selfSignDomainIp}"
}

copy_example_files() {
    find .envs/ -type f | grep -Po '([a-z\-]+)(?=.example.env)' | xargs -i cp --update=none .envs/{}.example.env .envs/{}.env
    cp --update=none .env.example .env
    cp --update=none docker-compose.override.example.yml docker-compose.override.yml
}

if [ $# -eq 0 ]; then
    declare -a execSequence=("generate_self_signed_cert" "copy_example_files")
    for func in "${execSequence[@]}"; do
        $func
    done
else
    if declare -f "$1" > /dev/null; then
        "$1"
    else
        echo "Error: Function '$1' does not exist."
        exit 1
    fi
fi
