# Administratio — un SUBSIDE (audit comptable 2026-10-20, priorité 6, partie 2).
# La décision d'un pouvoir subsidiant (Région, commune, fondation, UE) : un
# montant accordé, pour une période, versé en tranches, à justifier avant une
# date par des dépenses.
#
# Rien n'est recopié : les TRANCHES sont les recettes reliées au subside
# (`revenues.subsidy_id`, rubrique légale « subsides », hors champ TVA), les
# DÉPENSES JUSTIFIÉES sont les dépenses reliées (`expenses.subsidy_id`). Le
# subside en déduit ce qui reste à recevoir, ce qui reste à justifier, et
# l'échéance du rapport. À la clôture d'un exercice, ce qui reste à recevoir
# d'un subside accordé est un DROIT à porter à l'annexe (`annex_lines`).
class Subsidy < ApplicationRecord
  STATUSES = %w[requested granted refused closed].freeze
  # Une justification à rendre dans les 60 jours s'annonce.
  REPORT_WARNING_DAYS = 60

  belongs_to :hub
  scope_regime :hub # ISC-204
  include BelongsToStructure
  belongs_to :funder, class_name: "Contact", optional: true
  belongs_to :project, optional: true
  belongs_to :pole, optional: true
  has_many :revenues, dependent: :nullify
  has_many :expenses, dependent: :nullify
  include MontantsSaisis

  before_validation { self.funder_name = funder.display_name if funder && funder_name.blank? }
  validates :title, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :granted_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :same_hub
  validate :period_in_order

  scope :ordered, -> { order(Arel.sql("COALESCE(subsidies.decided_on, subsidies.created_at::date) DESC"), id: :desc) }
  scope :active, -> { where(status: %w[requested granted]) }

  # v2 : le montant accordé saisi en euros, lu par `MontantSaisi` (« 12 500 »,
  # « 12.500,50 ») : une saisie qui ne se lit pas (« 12,345 », « abc ») est
  # refusée sous `montant_illisible`, jamais arrondie ; vide, il vaut 0.
  def granted_euros = granted_cents.to_i / 100.0

  def granted_euros=(value)
    cents = lire_montant(:granted_euros, value)
    self.granted_cents = cents if cents
  end

  def granted? = status == "granted"
  def funder_label = funder&.display_name || funder_name.presence

  # Les tranches : reçues (encaissées) et annoncées (recette confirmée, pas
  # encore sur le compte). Les subsides sont hors champ TVA : HTVA = TTC.
  def received_cents = revenues.select(&:received?).sum { |r| r.total_incl_vat_cents.to_i }
  def announced_cents = revenues.reject(&:received?).reject { |r| r.status == "draft" }.sum { |r| r.total_incl_vat_cents.to_i }
  def to_receive_cents = granted? || status == "closed" ? [ granted_cents - received_cents, 0 ].max : 0
  def justified_cents = expenses.sum { |e| e.amount_excl_vat_cents.to_i }
  def to_justify_cents = [ granted_cents - justified_cents, 0 ].max

  # :done (rendu), :late, :soon (≤ 60 jours), :later, ou nil (pas de date, pas accordé).
  def report_state(today = Date.current)
    return :done if reported_on
    return nil unless report_due_on && granted?
    return :late if report_due_on < today
    report_due_on <= today + REPORT_WARNING_DAYS ? :soon : :later
  end

  # Les recettes qu'on peut relier : celles de la structure, sans subside,
  # rubrique « subsides » d'abord, puis par date.
  def candidate_revenues
    hub.revenues.where(structure_id: structure_id, subsidy_id: nil)
       .order(Arel.sql("CASE WHEN revenues.legal_rubric = 'subsides' THEN 0 ELSE 1 END"),
              Arel.sql("COALESCE(revenues.date, revenues.created_at::date) DESC")).limit(60)
  end

  # Les dépenses qu'on peut justifier : celles de la structure, sans subside,
  # dans la période (le projet ou le pôle du subside d'abord).
  def candidate_expenses
    scope = hub.expenses.where(structure_id: structure_id, subsidy_id: nil).where.not(status: "planned")
    date = Arel.sql("COALESCE(expenses.invoice_date, expenses.created_at::date)")
    scope = scope.where("#{date} >= ?", period_starts_on) if period_starts_on
    scope = scope.where("#{date} <= ?", period_ends_on) if period_ends_on
    priority = if project_id then Arel.sql(ActiveRecord::Base.sanitize_sql([ "CASE WHEN expenses.project_id = ? THEN 0 ELSE 1 END", project_id ]))
    elsif pole_id then Arel.sql(ActiveRecord::Base.sanitize_sql([ "CASE WHEN expenses.pole_id = ? THEN 0 ELSE 1 END", pole_id ]))
    end
    scope = scope.order(priority) if priority
    scope.order(Arel.sql("#{date} DESC")).limit(150)
  end

  # Ce que l'annexe d'un exercice doit dire : les subsides accordés à la
  # structure dont une part reste à recevoir à la date de clôture.
  def self.annex_lines(structure, on)
    where(structure_id: structure.id, status: "granted").where("decided_on IS NULL OR decided_on <= ?", on)
      .includes(:revenues, :funder).filter_map do |subsidy|
        received = subsidy.revenues.select { |r| r.received? && (r.received_at&.to_date || r.date || on) <= on }
                          .sum { |r| r.total_incl_vat_cents.to_i }
        remaining = subsidy.granted_cents - received
        next unless remaining.positive?
        I18n.t("administratio.subsidies.annex_line", title: subsidy.title, funder: subsidy.funder_label || "–",
               granted: ActiveSupport::NumberHelper.number_to_currency(subsidy.granted_cents / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u"),
               remaining: ActiveSupport::NumberHelper.number_to_currency(remaining / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u"))
      end
  end

  private

  def same_hub
    errors.add(:funder, :invalid) if funder && funder.hub_id != hub_id
    errors.add(:project, :invalid) if project && project.hub_id != hub_id
    errors.add(:pole, :invalid) if pole && pole.hub_id != hub_id
  end

  def period_in_order
    return unless period_starts_on && period_ends_on && period_ends_on < period_starts_on
    errors.add(:period_ends_on, :fiscal_year_after_start)
  end
end
