# v2 : les VOLONTAIRES d'Administratif en React (`/app/administration/volunteers`),
# tels que l'écran v1 `Administratio::VolunteersController` les compose : la
# liste nominative annuelle des défraiements (une ligne par personne, notes de
# frais km et forfaits), confrontée au barème légal de l'année
# (`VolunteeringScale`), et la fiche d'une personne pour le tiroir.
#
# Même calcul que la v1 (`YearlyVolunteering`), même visibilité : un admin du
# hub voit tout le monde ; un membre ne voit que ses propres notes et forfaits.
# Lecture pure.
class Administratio::VolunteersView
  TABLE = "volunteers".freeze

  attr_reader :hub, :user, :structure, :year, :admin

  def initialize(hub:, user:, structure:, year:)
    @hub, @user, @structure, @year = hub, user, structure, year
    @admin = hub.memberships.exists?(user_id: user.id, role: "admin")
  end

  def list
    @selected_list ||= YearlyVolunteering.new(hub, year, structure: structure,
                                                 claims: MileageClaim.visible_to(user, hub),
                                                 allowances: admin ? hub.volunteer_allowances : hub.volunteer_allowances.where(user: user))
  end

  def as_json(*)
    rows = list.rows
    {
      year: year,
      subtitle: t("subtitle", year: year),
      fee_scale: fee_scale,
      obligations: %i[list proof inform no_slip].map { |key| t("obligations.#{key}") },
      totals: {
        people: rows.size, km: number(list.total_kilometers), amount_cents: list.total_cents,
        flat_rate_cents: rows.sum(&:flat_rate_cents), payments: rows.sum { |r| r.payments.size }
      },
      columns: Administratio::ExpensesView.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      rows: rows.map { |row| row(row) },
      empty: rows.empty? ? t("empty", year: year) : nil,
      csv: Rails.application.routes.url_helpers.administratio_volunteers_path(format: :csv, structure_id: structure&.id, exercice: year),
      gestures: { add: admin },
      form: admin ? form : nil
    }
  end

  # Une personne de la liste (sa clé `user-12` ou `ext-…`), ou nil si elle n'y
  # est pas pour celui qui regarde.
  def record_sheet(key)
    row = list.rows.find { |r| r.key == key.to_s } or return nil
    {
      key: row.key, name: row.name, email: row.email.presence, year: year,
      done: { km: number(row.kilometers), amount_cents: row.amount_cents, flat_rate_cents: row.flat_rate? ? row.flat_rate_cents : nil, payments: row.payments.size },
      checks: checks(row),
      payments: row.payments.map { |p| payment(p) }
    }
  end

  private

  def fee_scale
    flat_rate = VolunteeringScale.flat_rate(year)
    period = VolunteeringScale.car_km_period
    {
      car_km: VolunteeringScale.car_km&.to_s("F"),
      car_km_from: period&.first&.iso8601, car_km_to: period&.last&.iso8601,
      hub_rate_cents: hub.mileage_rate_cents,
      hub_rate_above: VolunteeringScale.rate_above?(hub.mileage_rate_cents),
      flat_rate: flat_rate && {
        day_cents: (flat_rate[:day] * 100).to_i, an_cents: (flat_rate[:an] * 100).to_i,
        an_majore_cents: flat_rate[:an_majore] && (flat_rate[:an_majore] * 100).to_i, bike: flat_rate[:bike]&.to_s("F")
      },
      unknown_flat_rate: flat_rate ? nil : t("bareme.forfait_unknown", year: year),
      max_cumulated_km: VolunteeringScale::MAX_RUNNING_KM,
      running_total: t("bareme.cumul", km: ActiveSupport::NumberHelper.number_to_delimited(VolunteeringScale::MAX_RUNNING_KM, delimiter: " "))
    }
  end

  # Le formulaire « Enregistrer un défraiement forfaitaire » (admins) : les
  # membres du hub, les structures, la structure proposée.
  def form
    structures = hub.structures.ordered.to_a
    {
      members: hub.users.order(:first_name, :last_name).map { |u| { id: u.id, name: u.full_name } },
      structures: structures.map { |s| { id: s.id, name: s.name } },
      structure_id: (structure || Structure.default_for(hub))&.id,
      day_cents: VolunteeringScale.flat_rate(year) && (VolunteeringScale.flat_rate(year)[:day] * 100).to_i
    }
  end

  def row(row)
    {
      key: row.key, name: row.name, email: row.email.presence, payments: row.payments.size,
      flat_rate_cents: row.flat_rate? ? row.flat_rate_cents : nil, km: number(row.kilometers), amount_cents: row.amount_cents,
      checks: checks(row)
    }
  end

  # Les contrôles de la v1 (`_controle`) : tarif, plafond annuel, cumul.
  def checks(row)
    km = ActiveSupport::NumberHelper.number_to_delimited(VolunteeringScale::MAX_RUNNING_KM, delimiter: " ")
    list = []
    list << { key: "tarif", label: t("over_rate"), tone: "alerte" } if row.over_rate?
    list << { key: "plafond_annuel", label: t("over_year"), tone: "alerte" } if row.over_flat_rate_year?
    if row.overlap_violation?
      list << { key: "cumul", label: t("cumul_violation", km: km), tone: "alerte" }
    elsif row.over_km?
      list << { key: "km", label: t("over_km", km: km), tone: "attention" }
    end
    list << { key: "ok", label: t("ok"), tone: "ok" } if list.empty?
    list
  end

  def payment(p)
    a = p.allowance
    {
      date: p.date.iso8601, reference: p.reference, regime: p.regime,
      days: p.days, km: p.kilometers && number(p.kilometers), rate_cents: p.rate_cents, amount_cents: p.amount_cents,
      above: p.over_rate, subject: a&.purpose.presence, special_category: a ? a.special_category : nil,
      flat_rate_id: a&.id,
      retirable: a ? (admin && !a.paid_or_reconciled?) : false
    }
  end

  # Un nombre de kilomètres sans « .0 » inutile.
  def number(value)
    v = value.to_d
    v.frac.zero? ? v.to_i : v.to_f
  end

  def t(key, **args) = I18n.t("administratio.volunteers.#{key}", **args)
end
