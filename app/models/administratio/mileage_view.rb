# v2 : les FRAIS KILOMÉTRIQUES d'Administratif en React
# (`/app/administration/mileage`), tels que l'écran v1
# `Administratio::MileageClaimsController#index` les compose : les notes que la
# personne voit (un admin du hub voit tout, un membre les siennes), les onglets
# de statut comptés sur l'exercice, le tableau aux colonnes choisies par la
# personne et ses totaux sur tout le filtre. Lecture pure.
#
# L'exercice est celui que l'écran envoie (`HomeView#fiscal_year_period`) ; la
# période d'une note est un texte libre (« 01-03/2026 »), la note se range donc
# à sa date de création, comme en v1. Comme en v1, la structure choisie ne
# filtre pas les notes : elle ne change que les bornes de l'exercice.
#
# Les gestes (valider, refuser, payer, corriger, une cellule) et la fiche du
# tiroir passent par `/api/v1/administratio/mileage_claims` (#72), qui porte
# déjà les gardes de l'écran.
class Administratio::MileageView
  CAP = 5_000
  # Réglable pour les tests ; PLAFOND en production.
  class_attribute :cap, default: CAP
  TABLE = "mileage_claims".freeze
  FIELDS = Api::V1::Administratio::MileageClaimsController::FIELDS

  attr_reader :hub, :user, :period, :params

  def initialize(hub:, user:, period:, params:)
    @hub, @user, @period, @params = hub, user, period, params
  end

  def as_json(*)
    admin = hub.memberships.exists?(user_id: user.id, role: "admin")
    visible = on_fiscal_year(MileageClaim.visible_to(user, hub))
    scope = visible.with_status(status)
    accounts = visible.group(:status).count
    rows = scope.recent.includes(:user, :expense).limit(cap).to_a
    total = scope.count
    {
      filters: { status: status },
      tabs: [ { key: nil, label: I18n.t("administratio.mileage_claims.filter_all"), number: accounts.values.sum } ] +
               MileageClaim::STATUSES.map { |s| { key: s, label: status_label(s), number: accounts[s].to_i } },
      columns: Administratio::ExpensesView.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      rows: rows.map { |c| row(c, admin) },
      total: total,
      cap: cap,
      truncated: total > cap,
      totals: { amount: scope.sum(:amount_cents), kilometers: number(scope.sum(:kilometers)) },
      admin: admin,
      none: accounts.empty? && !MileageClaim.visible_to(user, hub).exists?,
      review: I18n.t("administratio.mileage_claims.auto_notice")
    }
  end

  def status = params[:status].presence_in(MileageClaim::STATUSES)

  private

  def on_fiscal_year(claims)
    return claims unless period
    claims.where(created_at: period.first.beginning_of_day..period.last.end_of_day)
  end

  def status_label(s) = I18n.t("administratio.mileage_claims.status_label.#{s}")

  def number(decimal)
    d = decimal.to_d
    d.frac.zero? ? d.to_i : d.to_f
  end

  # Une rangée du tableau v1 (`_rangee.html.erb`), et les cellules que la
  # personne peut corriger (mêmes refus que la v1 : note figée pour elle,
  # kilomètres d'une note liée à sa dépense, trajet sur plusieurs lignes).
  def row(c, admin)
    editable = c.editable_by?(user, hub_admin: admin)
    {
      id: c.id,
      reference: c.reference,
      requester: c.requester_display_name.presence,
      period: c.period.presence,
      journey: c.journey.presence,
      kilometers: number(c.kilometers),
      rate_cents: c.rate_cents,
      amount_cents: c.amount_cents,
      status: { key: c.status, label: status_label(c.status) },
      expense: c.expense && { id: c.expense.id, name: c.expense.name },
      created: c.created_at.to_date.iso8601,
      amount_locked: c.amount_locked?,
      edit_fields: editable ? FIELDS.reject { |f| (f == "kilometers" && c.amount_locked?) || (f == "journey" && c.journey.to_s.include?("\n")) } : []
    }
  end
end
