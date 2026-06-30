FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        samba \
        samba-ad-provision \
        samba-dsdb-modules \
        samba-vfs-modules \
        winbind \
        smbclient \
        krb5-user \
        ldb-tools \
        attr \
        dnsutils \
        iproute2 \
        procps \
    && rm -rf /var/lib/apt/lists/*

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

VOLUME ["/var/lib/samba", "/etc/samba"]

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
