# Histórico de partos no prontuário — desenho

Data: 01/12/2026 · Branch: `feat/historico-partos` (de `dev`)

## Por quê

No prontuário de uma fêmea, ver **todos os partos** dela: quando pariu,
**qual filhote** (nome, brinco, sexo) e a **origem** (touro ou sêmen),
quantas bezerras e bezerros teve, e um gráfico. Hoje não existe histórico: o
parto só grava na vaca a data do último parto e soma `totalPartos`; o filhote
guarda a mãe e o pai **como texto** (`vaca` = "Nome - Brinco", `touro`).

## Decisões do usuário

- **A + B:** daqui para frente cada parto grava um registro próprio (A); os
  partos antigos são recuperados pelos filhotes cujo campo "mãe" bate com a
  vaca (B), marcados "recuperado do cadastro do filhote".
- **Layout do card de parto** (sugestão do usuário): nome e brinco do filhote
  **grandes**; embaixo, a **data do parto** e o **sêmen/touro**.

## Gravação (A)

- Todo parto lançado (`RegistrarPartoWidget`, usado por Secas, Lista
  completa, Recria e Roda) grava uma **ação "Parto"** (`AcaoEntity`,
  `acao: 'Parto'`) na vaca, com ou sem filhote cadastrado:
  `dataVisita`/`dataDaAcao` (como as outras ações), **data do parto**
  (`dtParto`, novo), origem em `touroInseminacao` = touro/sêmen da última
  inseminação (o widget já recebe; ler **antes** de o parto apagar o campo),
  e, se o filhote foi cadastrado: `filhoteUidAnimalOffline`, `filhoteNome`,
  `filhoteBrinco`, `filhoteSexo` ('Bezerras'/'Bezerros').
- Campos novos na `AcaoEntity` e no Firestore (`toFirestore`/`fromFirestore`).
  Versões antigas ignoram. Regras do Firestore das ações não validam campos
  (conferir as **publicadas** antes de testar entre aparelhos).

## Histórico antigo (B)

- Filhotes da **mesma propriedade** cujo `vaca` bate com a mãe, na mesma
  regra usada ao gravar: `"Nome - Brinco"` (os dois preenchidos), só
  `"Brinco"` ou só `"Nome"`; comparação sem diferença de maiúsculas/espaços.
- Data = `dtNascimento` do filhote; origem = `touro` do filhote; sexo pelo
  grupo atual (Bezerras/Novilhas/Vacas = fêmea; Bezerros/Touros = macho).
- Filhote já apontado por uma ação "Parto" (`filhoteUidAnimalOffline`) não
  aparece em dobro.

## Prontuário (só fêmeas: Vacas, Novilhas, "Novilha", Bezerras)

- Seção **"Partos"** com "Ver mais", depois das seções existentes:
  1. card de resumo: `N partos · X bezerras · Y bezerros`;
  2. os **3 partos mais recentes**, cada um num card:
     - avatar + **título grande** "Nome - Brinco" (só nome; "Brinco N";
       sem filhote: "Filhote não cadastrado") + selo **Fêmea** (rosa) /
       **Macho** (azul) à direita;
     - faixa (`FaixaInfoAnimal`): **Data do parto** · **Sêmen / Touro**
       ("—" se vazio);
     - recuperado: linha pequena "recuperado do cadastro do filhote";
     - tocar num filhote cadastrado abre o prontuário dele.
  3. vazio: "Nenhum parto registrado".
- **"Ver mais"** abre a página de partos: resumo, todos os cards (mais
  recente primeiro) e, no fim, o **gráfico** (fl_chart): barras por ano,
  bezerras (rosa) e bezerros (azul) empilhados; parto sem sexo conhecido conta
  só no total.

## Fora do escopo

Editar/excluir parto pelo histórico; mudar o lançamento de parto além de
gravar a ação; parto induzido (indução de lactação não é parto).
