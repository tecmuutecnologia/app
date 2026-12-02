#!/usr/bin/env node
/**
 * Substitui uma das listas do calendário sanitário do app (coleção
 * `calendario_sanitario`: doenças, vacinas e exames, separados por `tipo`)
 * pela lista de um arquivo de texto (um nome por linha).
 *
 * Só o `tipo` pedido é tocado. As ações sanitárias já registradas guardam o
 * nome como texto, então o histórico dos animais não muda.
 *
 * As regras do Firestore proíbem o app de alterar/apagar essa coleção; por
 * isso o script usa uma conta de serviço (Admin SDK, ignora as regras).
 *
 * Uso (na pasta firebase/scripts) — prefira os atalhos rodar_doencas.sh e
 * rodar_vacinas.sh:
 *   GOOGLE_APPLICATION_CREDENTIALS=/caminho/conta-servico.json \
 *     node atualizar_lista_sanitaria.js --tipo Vacina --lista vacinas.txt
 *       → só MOSTRA o que mudaria (não grava nada)
 *   ... --aplicar
 *       → salva um backup JSON da lista atual e aplica a troca
 *
 * Item que já existe com o mesmo nome é mantido (mesmo documento); os que
 * não estão na lista nova são apagados; os novos são criados.
 */
'use strict';

const fs = require('fs');
const path = require('path');
const admin = require('firebase-admin');

const PROJETO = 'project-tecmuu-app';
const COLECAO = 'calendario_sanitario';
const aplicar = process.argv.includes('--aplicar');

function argumento(nome) {
  const i = process.argv.indexOf(nome);
  return i >= 0 ? process.argv[i + 1] : undefined;
}

const TIPOS = ['Doença', 'Vacina', 'Exame'];
const TIPO = argumento('--tipo');
const LISTA = argumento('--lista');
if (!TIPOS.includes(TIPO) || !LISTA) {
  console.error(`Uso: --tipo ${TIPOS.join('|')} --lista arquivo.txt [--aplicar]`);
  process.exit(1);
}

/** Chave de comparação: sem diferença de maiúsculas/espaços. */
const chave = (s) => String(s || '').trim().replace(/\s+/g, ' ').toLowerCase();

function lerListaNova() {
  const texto = fs.readFileSync(path.resolve(__dirname, LISTA), 'utf8');
  const vistas = new Map();
  for (const linha of texto.split(/\r?\n/)) {
    const nome = linha.trim().replace(/\s+/g, ' ');
    if (nome && !vistas.has(chave(nome))) vistas.set(chave(nome), nome);
  }
  return vistas;
}

async function main() {
  if (!process.env.GOOGLE_APPLICATION_CREDENTIALS) {
    console.error(
      'Defina GOOGLE_APPLICATION_CREDENTIALS com o JSON da conta de serviço.');
    process.exit(1);
  }
  admin.initializeApp({
    credential: admin.credential.applicationDefault(),
    projectId: PROJETO,
  });
  const db = admin.firestore();

  const nova = lerListaNova();
  const snap = await db.collection(COLECAO).where('tipo', '==', TIPO).get();
  const atuais = snap.docs.map((d) => ({ id: d.id, ...d.data() }));

  const manter = atuais.filter((d) => nova.has(chave(d.descricao)));
  const apagar = atuais.filter((d) => !nova.has(chave(d.descricao)));
  const existentes = new Set(manter.map((d) => chave(d.descricao)));
  const criar = [...nova.entries()]
    .filter(([k]) => !existentes.has(k))
    .map(([, nome]) => nome);

  // Documentos repetidos com o mesmo nome: fica um, os outros saem.
  const vistos = new Set();
  for (const d of [...manter]) {
    const k = chave(d.descricao);
    if (vistos.has(k)) {
      manter.splice(manter.indexOf(d), 1);
      apagar.push(d);
    }
    vistos.add(k);
  }

  console.log(`Projeto: ${PROJETO} · coleção: ${COLECAO} · tipo: ${TIPO}`);
  console.log(`Hoje no Firestore: ${atuais.length} itens`);
  console.log(`Lista nova (${LISTA}): ${nova.size} itens\n`);
  console.log(`Mantidas (mesmo nome): ${manter.length}`);
  manter.forEach((d) => console.log(`  = ${d.descricao}`));
  console.log(`\nApagadas: ${apagar.length}`);
  apagar.forEach((d) => console.log(`  - ${d.descricao}  (${d.id})`));
  console.log(`\nCriadas: ${criar.length}`);
  criar.forEach((n) => console.log(`  + ${n}`));

  if (!aplicar) {
    console.log('\nNada foi gravado. Rode com --aplicar para fazer a troca.');
    return;
  }

  const backup = path.join(
    __dirname,
    `backup_${chave(TIPO).normalize('NFD').replace(/[^a-z]/g, '')}_` +
      `${new Date().toISOString().replace(/[:.]/g, '-')}.json`);
  fs.writeFileSync(backup, JSON.stringify(atuais, null, 2));
  console.log(`\nBackup da lista atual: ${backup}`);

  // Lotes de até 450 operações (limite do Firestore: 500).
  const ops = [
    ...apagar.map((d) => (b) => b.delete(db.collection(COLECAO).doc(d.id))),
    ...criar.map((n) => (b) =>
      b.set(db.collection(COLECAO).doc(), { tipo: TIPO, descricao: n })),
  ];
  for (let i = 0; i < ops.length; i += 450) {
    const lote = db.batch();
    ops.slice(i, i + 450).forEach((op) => op(lote));
    await lote.commit();
  }

  const depois = await db.collection(COLECAO).where('tipo', '==', TIPO).get();
  console.log(`Pronto. Agora há ${depois.size} itens do tipo ${TIPO}.`);
}

main().catch((e) => {
  console.error('Falhou:', e.message || e);
  process.exit(1);
});
