#!/bin/bash
set -euo pipefail

: "${DOMAIN_REALM:?A variavel DOMAIN_REALM e obrigatoria (ex: EXAMPLE.LOCAL)}"
: "${ADMIN_PASSWORD:?A variavel ADMIN_PASSWORD e obrigatoria}"

DOMAIN_REALM_UPPER=$(echo "$DOMAIN_REALM" | tr '[:lower:]' '[:upper:]')
DEFAULT_DOMAIN_NAME=$(echo "$DOMAIN_REALM_UPPER" | cut -d'.' -f1 | cut -c1-15)
DOMAIN_NAME="${DOMAIN_NAME:-$DEFAULT_DOMAIN_NAME}"

PROVISIONED_MARKER=/var/lib/samba/private/sam.ldb

PROVISION_ARGS=(
    --use-rfc2307
    --realm="$DOMAIN_REALM_UPPER"
    --domain="$DOMAIN_NAME"
    --server-role=dc
    --dns-backend=SAMBA_INTERNAL
    --adminpass="$ADMIN_PASSWORD"
)

if [[ -n "${DNS_FORWARDER:-}" ]]; then
    PROVISION_ARGS+=(--option="dns forwarder=$DNS_FORWARDER")
fi

if [[ ! -f "$PROVISIONED_MARKER" ]]; then
    echo ">> Provisionando dominio $DOMAIN_REALM_UPPER ($DOMAIN_NAME)..."
    rm -f /etc/samba/smb.conf
    samba-tool domain provision "${PROVISION_ARGS[@]}"

    # Reduz o range de portas RPC dinamicas para facilitar o mapeamento no Docker
    # e usa o backend tdb para ACLs, evitando falhas de xattr em alguns storage
    # drivers do Docker (ex: overlay2 sem suporte completo a xattr de usuario).
    sed -i '/\[global\]/a\
    rpc server dynamic port range = 49152-49172\
    acl_xattr:ignore system acls = yes' /etc/samba/smb.conf

    cp /var/lib/samba/private/krb5.conf /etc/krb5.conf
else
    echo ">> Dominio ja provisionado, reutilizando dados existentes em /var/lib/samba"
fi

# O proprio container deve usar o DNS interno do Samba para resolver os
# registros SRV do dominio (necessario para localizacao de KDC/Kerberos e
# para join de clientes a partir daqui).
echo "nameserver 127.0.0.1" > /etc/resolv.conf || true

echo ">> Iniciando samba (AD DC)..."
exec /usr/sbin/samba --foreground --no-process-group --debuglevel="${SAMBA_DEBUG_LEVEL:-1}"
