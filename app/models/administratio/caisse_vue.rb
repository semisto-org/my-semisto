# v2 (A7) : la Caisse d'Administratif, composée pour l'écran React
# (`/app/administratif/caisse`), jumelle de l'écran v1
# (`Administratio::CaisseController#show`, `administratio/caisse/show`).
#
# Une caisse PAR structure (#405), créée à la demande comme en v1. La carte de
# solde porte sur TOUS les mouvements (le solde reste le solde), les
# mouvements et leurs totaux sur l'exercice de la barre. Tout est en cents,
# sommé en base : aucun calcul en virgule flottante.
#
# Le verrou d'exercice : chaque ligne dit si elle est dans un exercice clôturé
# (`fiscal_locked`) et ce qui s'y modifie encore ; `clotures` donne les plages
# fermées de la structure, pour que l'écran prévienne avant d'envoyer une
# saisie que le modèle refuserait (`FiscalYearGuarded`).
class Administratio::CaisseVue
  TABLE = "caisse".freeze
  PLAFOND = 5_000

  attr_reader :hub, :user, :structure, :periode

  def initialize(hub:, user:, structure:, periode:, plafond: PLAFOND)
    @hub = hub
    @user = user
    @structure = structure
    @periode = periode
    @plafond = plafond
  end

  def caisse = @caisse ||= CashAccount.caisse_for(hub, structure: structure)

  def as_json(*)
    tous = caisse.transactions
    mouvements = periode ? tous.where(date: periode) : tous
    total = mouvements.count
    solde = tous.sum(:amount_cents)
    clotures = Administratio::MouvementLigne.clotures(hub)
    {
      caisse: { id: caisse.id, nom: caisse.name, structure_id: caisse.structure_id },
      solde: { cents: solde, entrees: tous.credits.sum(:amount_cents), sorties: tous.debits.sum(:amount_cents).abs, negatif: solde.negative? },
      periode: periode && { du: periode.first.iso8601, au: periode.last.iso8601 },
      totaux: { nombre: total, entrees: mouvements.credits.sum(:amount_cents),
                sorties: mouvements.debits.sum(:amount_cents).abs, net: mouvements.sum(:amount_cents) },
      colonnes: Administratio::DepensesVue.colonnes_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      lignes: mouvements.recent.includes(:cash_account, :reconciled_document).limit(@plafond)
                        .map { |tx| Administratio::MouvementLigne.as_json(tx, clotures) },
      plafond: @plafond,
      tronque: total > @plafond,
      clotures: hub.fiscal_years.closed.where(structure_id: caisse.structure_id).order(:starts_on)
                   .map { |fy| { du: fy.starts_on.iso8601, au: fy.ends_on.iso8601, libelle: fy.label } },
      categories: hub.transactions.where.not(category: [ nil, "" ]).distinct.order(:category).limit(200).pluck(:category),
      grand_livre_url: Rails.application.routes.url_helpers.administratio_transactions_path(cash_account_id: caisse.id)
    }
  end
end
