# Samba 4 Test AD (Docker)

English | [Português](README.pt-BR.md)

Runs a Samba 4 Active Directory Domain Controller (AD DC) inside a Linux
container for development and testing. The domain, Administrator password, and
other settings are defined through environment variables, so no fixed secrets
are baked into the image.

## Prerequisites

- Docker and Docker Compose
- Ports 53, 88, 135, 137-139, 389, 445, 464, 636, 3268-3269, and 49152-49172
  available on the host. These are the standard AD DC ports.

## Usage

```bash
cp .env.example .env
# edit .env: set DOMAIN_REALM, ADMIN_PASSWORD, etc.

docker compose up -d --build
docker compose logs -f
```

On the first startup, the container runs `samba-tool domain provision` using the
variables from `.env`. On later startups, the existing domain is reused because
the data is stored in Docker volumes (`samba_data` and `samba_config`).

## Environment Variables

| Variable            | Required | Default             | Description                                                          |
|---------------------|:--------:|---------------------|----------------------------------------------------------------------|
| `DOMAIN_REALM`      | yes      | `EXAMPLE.LOCAL`     | Kerberos realm / full AD DNS domain                                  |
| `ADMIN_PASSWORD`    | yes      | —                   | `Administrator` password (8+ chars, uppercase, lowercase, number, and symbol) |
| `DOMAIN_NAME`       | no       | derived from realm  | NetBIOS domain name (max. 15 chars)                                  |
| `SAMBA_HOSTNAME`    | no       | `dc1`               | Domain controller hostname / NetBIOS machine name                    |
| `DNS_FORWARDER`     | no       | (empty)             | DNS forwarder for names outside the domain, for example `8.8.8.8`    |
| `SAMBA_DEBUG_LEVEL` | no       | `1`                 | Samba log level (0-10)                                               |
| `CONTAINER_NAME`    | no       | `samba-ad-dc`       | Docker container name                                                |
| `TZ`                | no       | `America/Sao_Paulo` | Container timezone                                                   |

## Testing the AD

Enter the container:

```bash
docker compose exec samba-ad-dc bash
```

Show domain information:

```bash
samba-tool domain info 127.0.0.1
```

List users:

```bash
samba-tool user list
```

## Adding Users

### Import Users from CSV

The `user-list.csv` file in the project root can be imported with the
`create-users.sh` script. The CSV must use this header:

```csv
login,email,name,password
```

The container must be running:

```bash
docker compose up -d --build
./create-users.sh
```

To create only a specific number of users, set `USER_LIMIT`:

```bash
USER_LIMIT=100 ./create-users.sh
```

If `USER_LIMIT` is not set, the script processes all users from the CSV.
Users that already exist in AD are skipped and logged as `SKIP`.

To test with only the first user:

```bash
USER_LIMIT=1 ./create-users.sh
docker compose exec samba-ad-dc samba-tool user show ana.silva
```

### Create a User Manually

To create a user with login, name, email, and password, use
`samba-tool user create`:

```bash
samba-tool user create <login> '<password>' \
  --given-name=<first-name> \
  --surname=<last-name> \
  --mail-address=<email>
```

Example:

```bash
docker compose exec samba-ad-dc \
  samba-tool user create ana.silva 'Teste0001!Aa' \
    --given-name=Ana \
    --surname=Silva \
    --mail-address=ana.silva@exemplo.com
```

- `<login>` is the `sAMAccountName`, the username used for logon.
- The password must satisfy the default domain policy: 8+ characters with
  uppercase, lowercase, number, and symbol.
- `--given-name` and `--surname` together define the user's display name.
- `--mail-address` sets the AD `mail` attribute. It does not create an email
  mailbox; it only sets the attribute used by applications and LDAP clients.

By default, the account is created enabled and without forcing a password
change at first logon. To force a password change, add
`--must-change-at-next-login`.

To inspect the created user's attributes:

```bash
samba-tool user show ana.silva
```

Authenticate with Kerberos:

```bash
kinit administrator
klist
```

Query through LDAP from the host if port 389 is mapped:

```bash
ldapsearch -H ldap://localhost -x -D "administrator@EXAMPLE.LOCAL" -W \
  -b "dc=example,dc=local"
```

Test SMB:

```bash
smbclient -L localhost -U administrator
```

## Resetting the Domain

The data is stored in the `samba_data` and `samba_config` volumes. To provision
the domain from scratch:

```bash
docker compose down
docker volume rm ad-test_samba_data ad-test_samba_config
docker compose up -d --build
```

## Troubleshooting

**Port 53 is already in use when starting the container**
(`address already in use`): on Ubuntu/Debian hosts, `systemd-resolved` often
uses port 53 on `127.0.0.53`. To free the port for the container, disable its
stub listener:

```bash
sudo sed -i 's/^#\?DNSStubListener=.*/DNSStubListener=no/' /etc/systemd/resolved.conf
sudo systemctl restart systemd-resolved
```

This does not affect host DNS resolution, which continues through
`/etc/resolv.conf`/`127.0.0.1`. Alternatively, remove the port 53 mapping from
`docker-compose.yml` if you do not need to use the AD as a DNS server from the
host.

## Privilege Notes

Samba as an AD DC needs extra capabilities and AppArmor disabled for the
container. This is already configured in `docker-compose.yml` through `cap_add`
and `security_opt: apparmor:unconfined`. If ACL/xattr errors still appear in
the logs, an acceptable alternative for a test environment is to run the service
with `privileged: true` in `docker-compose.yml` instead of the `cap_add` list.

By default, the container uses bridge networking with explicit port mappings.
For a setup closer to a real AD environment, with NetBIOS broadcast and
automatic discovery by Windows/Linux clients on the network, you can switch to
`network_mode: host` in `docker-compose.yml`.
