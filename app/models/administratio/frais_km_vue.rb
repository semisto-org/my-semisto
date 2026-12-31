# v2 : les FRAIS KILOMÉTRIQUES d'Administratif en React
# (`/app/administration/mileage`), tels que l'écran v1
# `Administratio::MileageClaimsController#index` les compose : les notes que la
# personne voit (un admin du hub voit tout, un membre les siennes), les onglets
# de statut comptés sur l'exercice, le tableau aux colonnes choisies par la
# personne et ses totaux sur tout le filtre. Lecture pure.
#
# L'exercice est celui que l'écran envoie (`AccueilVue#exercice_periode`) ; la
# période d'une note est un texte libre (« 01-03/2026 »), la note se range donc
# à sa date de création, comme en v1. Comme en v1, la structure choisie ne
# filtre pas les notes : elle ne change que les bornes de l'exercice.
#
# Les gestes (valider, refuser, payer, corriger, une cellule) et la fiche du
# tiroir passent par `/api/v1/administratio/mileage_claims` (#72), qui porte
# déjà les gardes de l'écran.
class Administratio::FraisKmVue
  PLAFOND = 5_000
  # Réglable pour les tests ; PLAFOND en production.
  class_attribute :plafond, default: PLAFOND
  TABLE = "mileage_claims".freeze
  CHAMPS = Api::V1::Administratio::MileageClaimsController::FIELDS

  attr_reader :hub, :user, :periode, :params

  def initialize(hub:, user:, periode:, params:)
    @hub, @user, @periode, @params = hub, user, periode, params
  end

  def as_json(*)
    admin = hub.memberships.exists?(user_id: user.id, role: "admin")
    visible = sur_exercice(MileageClaim.visible_to(user, hub))
    scope = visible.with_status(statut)
    accounts = visible.group(:status).count
    rows = scope.recent.includes(:user, :expense).limit(plafond).to_a
    total = scope.count
    {
      filtres: { status: statut },
      onglets: [ { cle: nil, libelle: I18n.t("administratio.mileage_claims.filter_all"), nombre: accounts.values.sum } ] +
               MileageClaim::STATUSES.map { |s| { cle: s, libelle: libelle_statut(s), nombre: accounts[s].to_i } },
      colonnes: Administratio::DepensesVue.colonnes_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      lignes: rows.map { |c| ligne(c, admin) },
      total: total,
      plafond: plafond,
      tronque: total > plafond,
      totaux: { amount: scope.sum(:amount_cents), kilometers: nombre(scope.sum(:kilometers)) },
      admin: admin,
      aucune: accounts.empty? && !MileageClaim.visible_to(user, hub).exists?,
      avis: I18n.t("administratio.mileage_claims.auto_notice")
    }
  end

  def statut = params[:status].presence_in(MileageClaim::STATUSES)

  private

  def sur_exercice(claims)
    return claims unless periode
    claims.where(created_at: periode.first.beginning_of_day..periode.last.end_of_day)
  end

  def libelle_statut(s) = I18n.t("administratio.mileage_claims.status_label.#{s}")

  def nombre(decimal)
    d = decimal.to_d
    d.frac.zero? ? d.to_i : d.to_f
  end

  # Une rangée du tableau v1 (`_rangee.html.erb`), et les cellules que la
  # personne peut corriger (mêmes refus que la v1 : note figée pour elle,
  # kilomètres d'une note liée à sa dépense, trajet sur plusieurs lignes).
  def ligne(c, admin)
    editable = c.editable_by?(user, hub_admin: admin)
    {
      id: c.id,
      reference: c.reference,
      requester: c.requester_display_name.presence,
      period: c.period.presence,
      journey: c.journey.presence,
      kilometers: nombre(c.kilometers),
      rate_cents: c.rate_cents,
      amount_cents: c.amount_cents,
      status: { cle: c.status, libelle: libelle_statut(c.status) },
      expense: c.expense && { id: c.expense.id, name: c.expense.name },
      created: c.created_at.to_date.iso8601,
      amount_locked: c.amount_locked?,
      edit_fields: editable ? CHAMPS.reject { |f| (f == "kilometers" && c.amount_locked?) || (f == "journey" && c.journey.to_s.include?("\n")) } : []
    }
  end
end
