# Audit comptable (priorité 8) — la LISTE NOMINATIVE ANNUELLE des défraiements :
# qui a été défrayé, de combien, sous quel régime, et ce qui sort du barème
# légal (`VolunteeringScale`). La loi demande à l'organisation de tenir cette
# liste, et c'est elle qui protège le volontaire d'une requalification en
# revenu imposable.
#
# Une ligne par personne : ses notes de frais km de l'année (approuvées ou
# payées, rangées à leur date de paiement, sinon de création) et ses
# défraiements forfaitaires (`VolunteerAllowance`), avec les contrôles — un
# tarif au-dessus du plafond légal à la date de la note, des forfaits au-delà
# du plafond annuel, un forfait cumulé avec plus de 2 000 km de frais réels.
class YearlyVolunteering
  COUNTED_STATUSES = %w[approved paid].freeze

  Payment = Struct.new(:person_key, :name, :email, :date, :regime, :reference, :kilometers, :rate_cents, :amount_cents,
                       :over_rate, :days, :allowance, keyword_init: true) do
    def flat_rate? = regime == "forfait"
  end
  Row = Struct.new(:key, :name, :email, :payments, :year, keyword_init: true) do
    def kilometers = payments.reject(&:flat_rate?).sum { |p| p.kilometers.to_d }
    def amount_cents = payments.sum(&:amount_cents)
    def flat_rate_cents = payments.select(&:flat_rate?).sum(&:amount_cents)
    def flat_rate? = payments.any?(&:flat_rate?)
    def over_rate? = payments.any?(&:over_rate)
    def over_km? = kilometers > VolunteeringScale::MAX_RUNNING_KM
    # Forfait ET plus de 2 000 km de frais réels : hors barème.
    def overlap_violation? = flat_rate? && over_km?

    # Forfaits au-delà du plafond annuel (le majoré dès qu'un forfait relève
    # d'une catégorie spéciale).
    def over_flat_rate_year?
      rate_scale = VolunteeringScale.flat_rate(year) or return false
      special = payments.any? { |p| p.flat_rate? && p.allowance&.special_category }
      flat_rate_cents > ((special ? rate_scale[:an_majore] : rate_scale[:an]) * 100).to_i
    end

    def alert? = over_rate? || overlap_violation? || over_flat_rate_year?
  end

  attr_reader :hub, :year, :structure

  # `claims` : les notes que la personne qui regarde peut voir
  # (`MileageClaim.visible_to`) — un membre ne voit que sa propre ligne.
  def initialize(hub, year, structure: nil, claims: hub.mileage_claims, allowances: hub.volunteer_allowances)
    @hub = hub
    @year = year.to_i
    @structure = structure
    @scope = claims
    @allowances = allowances
  end

  def period = Date.new(year, 1, 1)..Date.new(year, 12, 31)
  def flat_rate = VolunteeringScale.flat_rate(year)

  def payments
    @payments ||= claims.map do |claim|
      date = claim.paid_on || claim.created_at.to_date
      Payment.new(person_key: claim.user_id ? "user-#{claim.user_id}" : "ext-#{claim.external_requester_email.to_s.downcase.presence || claim.external_requester_name}",
                  name: claim.requester_name, email: claim.user&.email_address || claim.external_requester_email,
                  date: date, regime: "km", reference: claim.reference, kilometers: claim.kilometers,
                  rate_cents: claim.rate_cents, amount_cents: claim.amount_cents.to_i,
                  over_rate: VolunteeringScale.rate_above?(claim.rate_cents, date) == true)
    end.concat(allowance_payments).sort_by { |p| [ p.date, p.reference ] }
  end

  def rows
    @rows ||= payments.group_by(&:person_key).map do |key, list|
      Row.new(key: key, name: list.first.name, email: list.first.email, payments: list, year: year)
    end.sort_by { |row| row.name.to_s.downcase }
  end

  def total_cents = rows.sum(&:amount_cents)
  def total_kilometers = rows.sum(&:kilometers)
  def alerts? = rows.any?(&:alert?)

  CSV_HEADERS = %w[nom email date regime reference jours km tarif_eur_km montant_eur hors_bareme].freeze

  # La liste nominative, une ligne par défraiement (ce que la loi demande de garder).
  def to_csv
    require "csv"
    CSV.generate(col_sep: ";") do |csv|
      csv << CSV_HEADERS
      payments.each do |p|
        csv << [ p.name, p.email, p.date.iso8601, p.regime, p.reference, p.days, p.kilometers&.to_s&.tr(".", ","),
                 (p.rate_cents && format("%.2f", p.rate_cents / 100.0).tr(".", ",")), format("%.2f", p.amount_cents / 100.0).tr(".", ","),
                 p.over_rate ? "tarif" : "" ]
      end
    end
  end

  private

  # `allowances` : les forfaits que la personne qui regarde peut voir.
  def allowance_payments
    scope = @allowances.in_year(year).includes(:user)
    scope = scope.where(structure_id: structure.id) if structure
    scope.map do |a|
      Payment.new(person_key: a.person_key, name: a.volunteer_label, email: a.volunteer_contact, date: a.on, regime: "forfait",
                  reference: I18n.t("administratio.volunteers.allowance.reference", id: a.id), days: a.days,
                  amount_cents: a.amount_cents, over_rate: false, allowance: a)
    end
  end

  def claims
    scope = @scope.where(status: COUNTED_STATUSES).includes(:user)
    scope = scope.where(structure_id: structure.id) if structure
    scope.where("COALESCE(paid_on, created_at::date) BETWEEN ? AND ?", period.first, period.last).to_a
  end
end
