# Relatório de Vendas de Animais — desenho

Data: 01/12/2026 · Branch: `feat/relatorio-vendas-animais` (a partir de `dev`)

## Por quê

O produtor e o técnico precisam **enviar** um relatório das vendas de animais
de um período (para contador, comprador, banco…). Hoje a aba "Vendas" do
Financeiro só mostra tudo, mês a mês, e não gera nada para enviar. O visual da
aba também ficou abaixo do card de leite, que o usuário considera o padrão
bonito da tela.

Validação feita antes (teste100, 01/12/2026): a venda de **novilha** grava o
histórico normalmente — registro próprio em `vendasAnimais` (nome, brinco,
grupo, data, valor, id do animal) + marcas no animal (`Descarte`/`venda`,
data, valor, id da venda, status anterior). Nada a corrigir na gravação.

## Objetivos

1. Renomear as abas do Financeiro: **"Relatório Leite"** (antiga
   "Relatórios") e **"Relatório Vendas Animais"** (antiga "Vendas").
2. Na aba de vendas: **escolher o período** e ver as vendas dele, com
   **quantidade, total e média**; cada venda mostra animal, categoria, data e
   valor.
3. **Visual da aba no padrão do card de leite** (`_cardRelatorio` em
   `relatorio_financeiro_page.dart`): `AppCard`, bloco de data
   (`brandTint`/`brand`), título Readex Pro w600 16, subtítulo 12
   `secondaryText`, faixa `FaixaInfoAnimal`.
4. Botão **"Gerar PDF"** que gera o PDF **exatamente do período e das vendas
   que estão na tela**.
5. **PDF caprichado**, com **logo e nome do app ("Tecmuu")** no cabeçalho de
   todas as páginas.

## Fora do escopo

- Excel/CSV; editar ou desfazer venda pela aba (continua pela lista de
  animais); outras receitas além das vendas de animais; mexer na aba de leite
  além do nome.

## Anti-objetivos

- PDF diferente do que a tela mostra (período/total divergentes).
- Depender de internet para gerar (o app é offline-first; logo e fontes vêm
  dos assets).

## Abordagens consideradas

- **A — período na própria aba + "Gerar PDF" do que está na tela.**
  **Escolhida pelo usuário.** Confere antes de enviar; tela e PDF sempre
  batem.
- B — aba como está + botão que abre janela de período e gera o PDF direto.
  Mexe menos na tela, mas não mostra o resultado antes.

## Tela — aba "Relatório Vendas Animais"

```
 [Relatório Leite] [Relatório Vendas Animais]
 ┌─ Período ──────────────────────────────┐
 │ (Este mês)(Mês passado)(Este ano)(Tudo)(📅 Personalizar) │
 │ 01/01/2026 a 31/12/2026                 │
 └────────────────────────────────────────┘
 ┌────────────────────────────────────────┐
 │ Vendidos │   Total (destaque) │  Média │   ← FaixaInfoAnimal
 │    2     │  R$ 7.000,00       │ R$ 3.500│
 └────────────────────────────────────────┘
 DEZEMBRO 2026 ··························· R$ 3.500,00
 ┌────────────────────────────────────────┐
 │ ┌──┐ 1854                 R$ 3.500,00  │
 │ │01│ Novilhas · Brinco 1854            │
 │ │DEZ│                                  │
 └────────────────────────────────────────┘
 NOVEMBRO 2026 ··························· R$ 3.500,00
 ┌ Darth · Vacas · 23/NOV · R$ 3.500,00 ┐
 ═══════════ [ 📄 Gerar PDF ] ═══════════   ← rodapé fixo, como "Novo relatório"
```

- **Período:** pílulas Este mês · Mês passado · Este ano · Tudo ·
  Personalizar (abre `showDateRangePicker` em pt-BR). Abaixo, o intervalo por
  extenso ("01/01/2026 a 31/12/2026"; em "Tudo", "Todas as vendas").
  *Minha escolha:* padrão **"Este ano"**; ao trocar de aba ou sair, não
  precisa lembrar.
- **Resumo** (`FaixaInfoAnimal`): Vendidos (quantidade) · **Total**
  (destaque) · Média por animal.
- **Lista:** vendas do período, mais recente primeiro, com **rótulo leve de
  mês** (mês + total do mês) separando os grupos — *minha escolha*, mantém a
  leitura por mês que já existia.
- **Card da venda** no desenho do card de leite: bloco de data (dia + mês
  abreviado) à esquerda; título = `tituloNomeBrinco(nome, brinco)`
  ("Animal sem nome" se vazio); subtítulo = "Categoria · Brinco N" (sem a
  parte do brinco quando ele já é o título ou é ≤ 0); valor à direita, w700,
  `AppTokens.positivo`. Sem chevron e sem toque (não há tela de detalhe).
- **Vazio:** no padrão do vazio da aba de leite (`MenuIconTile` + título +
  texto). Dois textos: sem vendas nenhuma ("Venda um animal pela lista de
  animais…") e sem vendas **no período** ("Nenhuma venda neste período" +
  dica para mudar o período).
- **Rodapé "Gerar PDF"** fixo (mesmo componente/estilo do "Novo relatório"),
  só na aba de vendas; desabilitado quando o período não tem vendas; mostra
  carregando enquanto gera.
- Ao abrir a aba continua chamando `puxarVendas` (vendas de outro aparelho).

## PDF — "Relatório de Vendas de Animais"

A4 retrato, `pw.MultiPage`, fontes **Roboto** dos assets
(`assets/fonts/Roboto-Regular.ttf`/`Roboto-Bold.ttf`, já no projeto) para
acentos e "·"/"–" saírem certos. Cores da marca: laranja `#F75E38`
(mesma dos PDFs atuais) e cinzas claros.

```
┌──────────────────────────────────────────────────────────┐
│ [logo] Tecmuu                    Relatório de Vendas      │  ← cabeçalho
│        Gestão de rebanho leiteiro      de Animais         │    em TODAS
│                                  Período: 01/01 a 31/12/26│    as páginas
│━━━━━━━━━━━━━━━━━━━━━ (faixa laranja fina) ━━━━━━━━━━━━━━━━│
│ PROPRIEDADE              │ TÉCNICO                        │  ← só na 1ª
│ teste100                 │ Nome · Empresa                 │
│ Endereço – Cidade        │ Telefone · E-mail              │
│ ┌─────────┐ ┌──────────────┐ ┌──────────────┐             │
│ │Vendidos │ │ Total        │ │ Média/animal │  (cartões)  │
│ │   2     │ │ R$ 7.000,00  │ │ R$ 3.500,00  │             │
│ └─────────┘ └──────────────┘ └──────────────┘             │
│ Data      Animal        Brinco  Categoria      Valor      │ ← cabeçalho
│ 23/11/26  Darth            —    Vacas     R$ 3.500,00     │   laranja,
│ 01/12/26  1854          1854    Novilhas  R$ 3.500,00     │   linhas
│ ─────────────────────────────────────────────────────     │   zebradas
│                         TOTAL (2 animais)  R$ 7.000,00    │
│ Por categoria: Vacas 1 · R$ 3.500 | Novilhas 1 · R$ 3.500 │
│──────────────────────────────────────────────────────────│
│ Gerado pelo Tecmuu em 01/12/2026 21:40       Página 1 de 1│ ← rodapé
└──────────────────────────────────────────────────────────┘
```

- **Cabeçalho (todas as páginas):** logo `assets/images/logo-2.png` à
  esquerda + **"Tecmuu"** em destaque e subtítulo curto; à direita o título
  do relatório e o período; filete laranja embaixo.
- **Bloco propriedade/técnico (1ª página):** mesmos dados e fontes do Resumo
  do Rebanho (propriedade: nome, endereço – cidade; técnico: nome, empresa,
  telefone, e-mail). Campo vazio não aparece.
- **Cartões de resumo:** Vendidos · Total (laranja) · Média por animal.
- **Tabela:** Data | Animal | Brinco | Categoria | Valor (à direita).
  Ordem **cronológica crescente** no PDF (leitura de extrato) — *minha
  escolha*; a tela fica com o mais recente primeiro. A tabela pagina e repete
  o cabeçalho da tabela. Linha final de TOTAL.
- **Por categoria:** quantidade e soma por grupo (só aparece com 2+
  categorias) — *minha escolha*.
- **Rodapé:** "Gerado pelo Tecmuu em dd/MM/aaaa HH:mm" e "Página X de Y".
- **Saída:** arquivo no diretório temporário
  `vendas-animais_<propriedade>_<aaaa-mm-dd>_a_<aaaa-mm-dd>.pdf` (nome
  sanitizado), aberto com `OpenFile` — mesmo caminho dos outros PDFs; o
  usuário compartilha pelo visualizador.

## Regras e estrutura

- **Domínio puro** (`lib/domain/financeiro/`), com testes:
  - período: `PeriodoVendas` (início/fim inclusivos, só dia) e os atalhos
    (este mês, mês passado, este ano, tudo) a partir de "hoje";
  - filtrar vendas (`!isDeleted`, data válida dentro do período; data
    inválida só entra em "Tudo");
  - resumo: quantidade, total, média (0 sem vendas), soma por categoria;
  - reaproveitar `agruparVendasPorMes`, `parseDataBr`, `formatarReais` de
    `vendas_por_mes.dart`.
- **PDF:** função que monta os bytes (`Future<Uint8List>`) separada da que
  grava/abre o arquivo, para testar sem plataforma (teste: gera, não vazio,
  começa com `%PDF`; com 0 e com muitas vendas para paginar).
- **Tela:** a `VendasPorMesView` evolui (ou é substituída por uma view nova
  na mesma pasta) mantendo os injetáveis de teste (`vendas`, `aoAbrir`).
  Dados de propriedade/técnico para o PDF vêm do ObjectBox, como no Resumo
  do Rebanho.
- Funciona **offline** (ObjectBox + assets).

## Deixado para quem implementa

- Nomes de classes/arquivos, divisão em widgets, textos exatos do vazio.
- Ajustes finos de espaçamento do PDF, desde que siga o esboço.
- Se `AbasPilula` com os nomes longos não couber na largura, ela já rola na
  horizontal (mudança de 25/11) — conferir no iPhone 17 Pro.
