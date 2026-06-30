# AD de teste com Samba 4 (Docker)

[English](README.md) | Português

Sobe um Active Directory Domain Controller (Samba 4 AD DC) em um container Linux,
para testes. Domínio, senha de Administrator e demais parâmetros são definidos
por variáveis de ambiente — nenhum valor fica fixo na imagem.

## Pré-requisitos

- Docker e Docker Compose
- Portas 53, 88, 135, 137-139, 389, 445, 464, 636, 3268-3269 e 49152-49172
  livres no host (são as portas padrão de um AD DC)

## Uso

```bash
cp .env.example .env
# edite .env: defina DOMAIN_REALM, ADMIN_PASSWORD, etc.

docker compose up -d --build
docker compose logs -f
```

Na primeira inicialização o container roda `samba-tool domain provision`
usando as variáveis do `.env`. Nas próximas inicializações, como os dados
ficam em volumes Docker (`samba_data` e `samba_config`), o domínio já
provisionado é reaproveitado.

## Variáveis de ambiente

| Variável            | Obrigatória | Padrão              | Descrição                                                            |
|---------------------|:-----------:|---------------------|----------------------------------------------------------------------|
| `DOMAIN_REALM`      | sim         | `EXAMPLE.LOCAL`     | Realm Kerberos / domínio DNS completo do AD                          |
| `ADMIN_PASSWORD`    | sim         | —                   | Senha do `Administrator` (8+ caracteres, maiúscula, minúscula, número e símbolo) |
| `DOMAIN_NAME`       | não         | derivado do realm   | Nome NetBIOS do domínio (máx. 15 caracteres)                         |
| `SAMBA_HOSTNAME`    | não         | `dc1`               | Hostname / nome NetBIOS do controlador de domínio                    |
| `DNS_FORWARDER`     | não         | (vazio)             | DNS forwarder para resolver nomes fora do domínio (ex: `8.8.8.8`)    |
| `SAMBA_DEBUG_LEVEL` | não         | `1`                 | Nível de log do samba (0-10)                                         |
| `CONTAINER_NAME`    | não         | `samba-ad-dc`       | Nome do container Docker                                             |
| `TZ`                | não         | `America/Sao_Paulo` | Timezone do container                                                |

## Testando o AD

Entre no container:

```bash
docker compose exec samba-ad-dc bash
```

Informações do domínio:

```bash
samba-tool domain info 127.0.0.1
```

Listar usuários:

```bash
samba-tool user list
```

## Adicionando usuários

### Importar usuários do CSV

O arquivo `user-list.csv` na raiz do projeto pode ser importado com o script
`create-users.sh`. O CSV deve usar o cabeçalho:

```csv
login,email,name,password
```

O container precisa estar em execução:

```bash
docker compose up -d --build
./create-users.sh
```

Para criar apenas uma quantidade específica de usuários, defina `USER_LIMIT`:

```bash
USER_LIMIT=100 ./create-users.sh
```

Se `USER_LIMIT` não for definido, o script processa todos os usuários do CSV.
Usuários que já existirem no AD são ignorados e aparecem no log como `SKIP`.

Para testar com apenas o primeiro usuário:

```bash
USER_LIMIT=1 ./create-users.sh
docker compose exec samba-ad-dc samba-tool user show ana.silva
```

### Criar usuário manualmente

Para criar um usuário com login, nome, e-mail e senha, use
`samba-tool user create`:

```bash
samba-tool user create <login> '<senha>' \
  --given-name=<primeiro-nome> \
  --surname=<sobrenome> \
  --mail-address=<email>
```

Exemplo:

```bash
docker compose exec samba-ad-dc \
  samba-tool user create ana.silva 'Teste0001!Aa' \
    --given-name=Ana \
    --surname=Silva \
    --mail-address=ana.silva@exemplo.com
```

- `<login>` é o `sAMAccountName` (nome de usuário usado para logon).
- A senha precisa cumprir a política padrão do domínio (8+ caracteres,
  maiúscula, minúscula, número e símbolo).
- `--given-name` e `--surname` juntos formam o nome de exibição do usuário.
- `--mail-address` define o atributo `mail` do usuário no AD (não cria uma
  caixa de e-mail, é só o atributo usado por aplicações/LDAP).

Por padrão a conta é criada habilitada e sem exigir troca de senha no
primeiro logon. Para forçar a troca, adicione `--must-change-at-next-login`.

Para conferir os atributos do usuário criado:

```bash
samba-tool user show ana.silva
```

Autenticar via Kerberos:

```bash
kinit administrator
klist
```

Consultar via LDAP (a partir do host, se a porta 389 estiver mapeada):

```bash
ldapsearch -H ldap://localhost -x -D "administrator@EXAMPLE.LOCAL" -W \
  -b "dc=example,dc=local"
```

Testar SMB:

```bash
smbclient -L localhost -U administrator
```

## Resetando o domínio

Os dados ficam nos volumes `samba_data` e `samba_config`. Para reprovisionar
do zero:

```bash
docker compose down
docker volume rm ad-test_samba_data ad-test_samba_config
docker compose up -d --build
```

## Solucionando problemas

**Porta 53 já em uso ao subir o container** (`address already in use`): em
hosts Ubuntu/Debian o `systemd-resolved` costuma ocupar a porta 53 em
`127.0.0.53`. Para liberar a porta para o container, desative o stub
listener dele:

```bash
sudo sed -i 's/^#\?DNSStubListener=.*/DNSStubListener=no/' /etc/systemd/resolved.conf
sudo systemctl restart systemd-resolved
```

(isso não afeta a resolução de DNS do host, que continua via
`/etc/resolv.conf`/`127.0.0.1`). Alternativamente, remova o mapeamento da
porta 53 do `docker-compose.yml` se não precisar usar o AD como servidor DNS
a partir do host.

## Observações sobre privilégios

Samba como AD DC precisa de algumas capabilities extras e do AppArmor
desabilitado para o container (já configurado no `docker-compose.yml` via
`cap_add` e `security_opt: apparmor:unconfined`). Se mesmo assim aparecerem
erros relacionados a ACL/xattr no log, como alternativa (válida em ambiente
de teste) é possível rodar o serviço com `privileged: true` no
`docker-compose.yml` em vez da lista de `cap_add`.

Por padrão o container usa rede em modo `bridge` com as portas mapeadas
explicitamente. Para um cenário mais próximo de um AD real (broadcast
NetBIOS, descoberta automática por clientes Windows/Linux na rede), pode-se
trocar para `network_mode: host` no `docker-compose.yml`.
