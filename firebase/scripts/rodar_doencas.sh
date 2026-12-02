#!/usr/bin/env bash
# Atalho para atualizar a lista de doenças no Firestore.
#
#   ./rodar_doencas.sh ~/chaves/conta-servico.json            → só mostra o que muda
#   ./rodar_doencas.sh ~/chaves/conta-servico.json --aplicar  → aplica (com backup)
#
# A chave vem do Console do Firebase: Configurações do projeto → Contas de
# serviço → Gerar nova chave privada. Guarde-a FORA do repositório.
set -euo pipefail
cd "$(dirname "$0")"

CHAVE="${1:-}"
if [[ -z "$CHAVE" || ! -f "$CHAVE" ]]; then
  echo "Informe o caminho do JSON da conta de serviço."
  echo "Ex.: ./rodar_doencas.sh ~/chaves/conta-servico.json"
  exit 1
fi

[[ -d node_modules/firebase-admin ]] || npm install --silent

GOOGLE_APPLICATION_CREDENTIALS="$CHAVE" node atualizar_lista_sanitaria.js \
  --tipo "Doença" --lista doencas.txt "${@:2}"
