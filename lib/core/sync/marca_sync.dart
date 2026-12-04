/// Regras da marca "até quando já li" do pull incremental.
///
/// Bug que motivou (03/12/2026): um aparelho que ficou dias parado voltava
/// "congelado" até deslogar. A marca avançava para `DateTime.now()` do
/// aparelho depois de qualquer consulta — inclusive quando o Firestore
/// respondia do CACHE (internet instável ao religar) ou quando o relógio do
/// aparelho estava errado. A partir daí o delta nunca mais pedia o que mudou
/// enquanto ele esteve fora.
library;

/// Nova marca: o `lastModified` mais recente que REALMENTE chegou (hora do
/// servidor). Sem nada novo, a marca fica onde estava; nunca recua.
DateTime? marcaApos({
  required DateTime? atual,
  required Iterable<DateTime?> lastModifiedRecebidos,
}) {
  DateTime? maior = atual?.toUtc();
  for (final d in lastModifiedRecebidos) {
    if (d == null) continue;
    final u = d.toUtc();
    if (maior == null || u.isAfter(maior)) maior = u;
  }
  return maior;
}

/// Tempo sem conseguir falar com o servidor a partir do qual o aparelho refaz
/// o download completo sozinho (rede de segurança do pull incremental).
const Duration kLimiteSemSincronizar = Duration(days: 7);

/// `true` quando o último pull bem-sucedido NO SERVIDOR foi há mais de
/// [limite]. Sem registro (instalação anterior a esta regra) não força: o
/// download completo custa caro (milhares de leituras numa conta de técnico).
/// Registro "no futuro" (relógio errado) também não.
bool precisaRessincronizar({
  required DateTime? ultimoPullServidor,
  required DateTime agora,
  Duration limite = kLimiteSemSincronizar,
}) {
  if (ultimoPullServidor == null) return false;
  final diferenca = agora.toUtc().difference(ultimoPullServidor.toUtc());
  return diferenca > limite;
}
