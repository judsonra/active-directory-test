#!/usr/bin/env bash
set -euo pipefail

CSV_FILE="${CSV_FILE:-user-list.csv}"
SERVICE_NAME="${SERVICE_NAME:-samba-ad-dc}"
USER_LIMIT="${USER_LIMIT:-}"

samba_exec() {
    docker compose exec -T "$SERVICE_NAME" "$@" </dev/null
}

if [[ ! -f "$CSV_FILE" ]]; then
    echo "ERRO: arquivo CSV nao encontrado: $CSV_FILE" >&2
    exit 1
fi

if [[ -n "$USER_LIMIT" && ! "$USER_LIMIT" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERRO: USER_LIMIT deve ser um numero inteiro positivo" >&2
    exit 1
fi

if ! docker compose config --services | grep -qx "$SERVICE_NAME"; then
    echo "ERRO: servico Docker Compose nao encontrado: $SERVICE_NAME" >&2
    exit 1
fi

if ! samba_exec true >/dev/null 2>&1; then
    echo "ERRO: nao foi possivel acessar o servico $SERVICE_NAME. Execute: docker compose up -d --build" >&2
    exit 1
fi

exec 3< "$CSV_FILE"

IFS=, read -r header_login header_email header_name header_password header_extra <&3 || {
    echo "ERRO: arquivo CSV vazio: $CSV_FILE" >&2
    exit 1
}

header_password="${header_password%$'\r'}"
if [[ "$header_login" != "login" || "$header_email" != "email" || "$header_name" != "name" || "$header_password" != "password" || -n "${header_extra:-}" ]]; then
    echo "ERRO: cabecalho esperado: login,email,name,password" >&2
    exit 1
fi

processed=0
created=0
skipped=0
line_number=1

while IFS=, read -r login email name password extra || [[ -n "${login:-}" ]]; do
    line_number=$((line_number + 1))

    password="${password%$'\r'}"
    extra="${extra%$'\r'}"

    if [[ -n "$USER_LIMIT" && "$processed" -ge "$USER_LIMIT" ]]; then
        break
    fi

    if [[ -z "${login:-}" && -z "${email:-}" && -z "${name:-}" && -z "${password:-}" ]]; then
        continue
    fi

    if [[ -z "${login:-}" || -z "${email:-}" || -z "${name:-}" || -z "${password:-}" || -n "${extra:-}" ]]; then
        echo "ERRO: linha $line_number invalida; esperado exatamente 4 colunas preenchidas" >&2
        exit 1
    fi

    read -r -a name_parts <<< "$name"
    if [[ "${#name_parts[@]}" -lt 2 ]]; then
        echo "ERRO: linha $line_number invalida; name deve ter pelo menos primeiro nome e sobrenome" >&2
        exit 1
    fi

    given_name="${name_parts[0]}"
    surname="${name_parts[$((${#name_parts[@]} - 1))]}"

    if samba_exec samba-tool user show "$login" >/dev/null 2>&1; then
        echo "SKIP   $login"
        skipped=$((skipped + 1))
    else
        samba_exec samba-tool user create "$login" "$password" \
            --given-name="$given_name" \
            --surname="$surname" \
            --mail-address="$email" >/dev/null
        echo "CREATE $login"
        created=$((created + 1))
    fi

    processed=$((processed + 1))
done <&3

echo "Resumo: processados=$processed criados=$created ignorados=$skipped"
