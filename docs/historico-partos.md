# Histórico de partos (prontuário)

Seção **"Partos"** no prontuário das fêmeas (Vacas, Novilhas, Bezerras).

- **Daqui para frente (A):** todo parto lançado (`RegistrarPartoWidget`) grava
  uma ação `acao: 'Parto'` na vaca com `dtParto`, origem em
  `touroInseminacao` (touro/sêmen da última inseminação, lido antes de o parto
  limpar o campo) e, se o filhote foi cadastrado, `filhoteUidAnimalOffline`,
  `filhoteNome`, `filhoteBrinco`, `filhoteSexo`. Parto sem filhote também
  grava ("Filhote não cadastrado").
- **Partos antigos (B):** filhotes da mesma propriedade cujo campo `vaca`
  bate com a mãe ("Nome - Brinco", só brinco, só nome, ou "Nome - -1" quando
  a vaca não tem brinco). Aparecem com "recuperado do cadastro do filhote";
  filhote já ligado por ação não se repete.
- **Seção:** resumo "N partos · X bezerras · Y bezerros" e os 3 mais recentes
  (card com nome/brinco grandes, selo Fêmea/Macho, data do parto e
  sêmen/touro; tocar abre o prontuário do filhote). "Ver mais": todos os
  partos e o gráfico de barras por ano (bezerras rosa, bezerros azul).
- A ação "Parto" não aparece na seção "Ações" (tem seção própria).

Arquivos: regras `lib/domain/animais/historico_partos.dart` e
`acao_parto.dart`; serviço
`lib/features/prontuario/application/historico_partos_service.dart`; widgets
em `lib/features/prontuario/presentation/widgets/partos/`; página
`pron_partos_page.dart`.
Desenho: `docs/superpowers/specs/2026-12-01-historico-partos-design.md`.
