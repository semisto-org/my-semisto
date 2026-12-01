# v2 : « Mes Semos », en lecture, comme l'écran My Semisto
# (`MySemisto::SemosController#show` et sa vue `my_semisto/semos/show`).
#
# Aucune règle n'est réécrite ici, on reprend celles de la v1 :
#   · l'espace est réservé aux membres de l'association (`Member#asbl_member?`,
#     la porte `require_asbl_member!` du portail) ;
#   · le portefeuille est GLOBAL, domicilié dans un hub (`SemosAccount.wallet_of`) :
#     la v1 l'affiche quel que soit le hub de la session, l'accueil v2 aussi ;
#   · sans portefeuille, le hub dont la règle s'applique est celui que choisit
#     `Semos::Wallet.hub_for` (le plus ancien hub d'adhésion où les Semos sont
#     ouverts) ; sans lui, les Semos ne sont « pas encore ouverts » ;
#   · le relevé est `Semos::Wallet.statement` : le plus récent d'abord, avec le
#     solde après chaque mouvement, et de l'autre partie seulement ce que la v1
#     en dit (son nom, dans `detail`).
# Les montants sortent en centi-Semos, tels quels : l'écran les formate comme
# `Semos.amount`. Rien ne s'écrit ici.
class MesSemos
  ETATS = %w[portefeuille activation pas_ouvert].freeze

  attr_reader :user

  def initialize(user)
    @user = user
  end

  def member = user.member

  # La porte du portail : pas de membre (compte IA) ou pas d'adhésion à l'ASBL.
  def reserve? = member.nil? || !member.asbl_member?

  def wallet
    return @wallet if defined?(@wallet)
    @wallet = SemosAccount.wallet_of(member)
  end

  def hub
    return @hub if defined?(@hub)
    @hub = Semos::Wallet.hub_for(member)
  end

  def policy
    return @policy if defined?(@policy)
    @policy = hub && SemosPolicy.current_for(hub)
  end

  def charter
    return @charter if defined?(@charter)
    @charter = policy && SemosCharter.new(policy)
  end

  def etat
    if wallet then "portefeuille"
    elsif charter then "activation"
    else "pas_ouvert"
    end
  end

  def as_json(*)
    {
      etat: etat,
      aujourdhui: Date.current,
      portefeuille: (portefeuille if wallet),
      activation: (activation if etat == "activation")
    }
  end

  # Le relevé, page par page. `nil` sans portefeuille.
  def releve(limit:, offset:)
    return nil unless wallet
    lignes = Semos::Wallet.statement(wallet)
    { lignes: lignes.drop(offset).first(limit).map { ligne(_1) }, total: lignes.size, limit: limit, offset: offset }
  end

  private

  def portefeuille
    demurrage = Semos::MonthEnd.next_demurrage(wallet)
    {
      status: wallet.status,
      balance_cents: wallet.balance_cents,
      floor_cents: wallet.floor_cents,
      pending_hours_cents: Semos::Emission.pending_for(wallet),
      held_hours_cents: Semos::Emission.held_for(wallet),
      pending_client_share_cents: Semos::InvoiceShares.pending_for(wallet),
      next_demurrage: demurrage && { on: demurrage.on, amount_cents: demurrage.amount_cents },
      historique_reconnu: historique_reconnu,
      # La v1 demande l'accord à une nouvelle version seulement si la règle du
      # hub du portefeuille est en vigueur (`@needs_acceptance && @charter`).
      nouvelle_charte: (charter.version if charter && Semos::Wallet.needs_acceptance?(member))
    }
  end

  def historique_reconnu
    plan = Semos::History.plan_for(wallet)
    return nil unless plan
    { cutoff_on: plan.cutoff_on, hours_cents: plan.hours_cents, total_cents: plan.total_cents,
      granted_cents: plan.granted_cents, left_cents: plan.left_cents, spread_months: plan.spread_months,
      spread_text: SemosCharter.spread_text(plan.spread_months), months_elapsed: plan.months_elapsed,
      next_on: plan.next_on, next_cents: plan.next_cents }
  end

  # Le crédit d'activation ne s'annonce qu'à qui n'a jamais eu de portefeuille
  # (il ne se donne qu'une fois dans une vie, `Semos::Wallet.activate!`).
  def activation
    credit = policy.initial_credit_cents
    premier = !SemosAccount.wallets.exists?(member_id: member.id)
    { charter_version: charter.version, initial_credit_cents: (credit if credit.positive? && premier) }
  end

  def ligne(line)
    { id: line.entry.id, occurred_on: line.entry.occurred_on, kind: line.entry.kind, label: line.label,
      detail: line.detail.presence, amount_cents: line.amount_cents, balance_after_cents: line.balance_cents }
  end
end
