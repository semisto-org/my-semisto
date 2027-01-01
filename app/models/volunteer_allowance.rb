# Administratio — un DÉFRAIEMENT FORFAITAIRE de volontaire (audit comptable
# 2026-10-20, priorité 8 ; loi du 3 juillet 2005 relative aux droits des
# volontaires). Un forfait couvre des frais sans justificatif, dans les plafonds
# de l'année (`VolunteeringScale`) : par jour, par an, et sans frais réels en
# plus, sauf des déplacements jusqu'à 2 000 km par an.
#
# Les plafonds sont des GARDE-FOUS, pas des avertissements : un défraiement qui
# les dépasse fait de TOUT ce que la personne a reçu dans l'année un revenu
# imposable. L'enregistrement refuse donc ce qui sortirait du barème, pour ce que
# l'organisation sait (le plafond annuel vaut toutes organisations confondues :
# l'écran le rappelle).
#
# Le défraiement porte sa DÉPENSE (catégorie « Défraiements volontaires »,
# « prête au paiement »), qui se rapproche du virement comme toute pièce. Il ne
# se supprime que tant qu'elle n'est ni payée ni rapprochée.
class VolunteerAllowance < ApplicationRecord
  EXPENSE_CATEGORY = "Défraiements volontaires".freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  include BelongsToStructure
  belongs_to :user, optional: true
  belongs_to :expense, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  include EnteredAmounts

  validates :on, presence: true
  validates :days, numericality: { only_integer: true, greater_than: 0 }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validate :volunteer_present
  validate :within_scale, on: :create
  validate :fiscal_year_open, on: :create

  after_create :create_payment_expense!
  before_destroy :ensure_unpaid
  after_destroy :destroy_payment_expense

  scope :in_year, ->(year) { where(on: Date.new(year, 1, 1)..Date.new(year, 12, 31)) }

  def volunteer_label = user&.full_name || volunteer_name.to_s
  def volunteer_contact = user&.email_address || volunteer_email

  # La même clé que les notes de frais km (`YearlyVolunteering`). Une personne
  # extérieure se reconnaît à son e-mail quand il est donné, sans égard à la casse.
  def person_key = user_id ? "user-#{user_id}" : "ext-#{volunteer_email.to_s.downcase.presence || volunteer_name}"

  def amount_euros = amount_cents.to_i / 100.0

  # Saisie FR en euros, lue par `EnteredAmount` (« 44,02 », « 1 760,83 ») : une
  # saisie qui ne se lit pas (« 44,025 », « abc ») est refusée sous
  # `montant_illisible`, jamais arrondie ; vide, le montant manque.
  def amount_euros=(value)
    cents = read_amount(:amount_euros, value)
    return self.amount_cents = nil if value.blank?
    self.amount_cents = cents if cents
  end

  def paid_or_reconciled?
    return false unless expense
    expense.status == "paid" || Transaction.exists?(reconciled_document: expense)
  end

  private

  # Les autres défraiements et notes km de la même personne, la même année.
  def same_person_allowances
    scope = hub.volunteer_allowances.in_year(on.year).where.not(id: id)
    return scope.where(user_id: user_id) if user_id
    # Une personne extérieure : son e-mail seul quand il est donné (« ANNIE@ »
    # et « annie@ » sont la même personne), sinon son nom.
    return scope.where(user_id: nil).where("LOWER(volunteer_email) = ?", volunteer_email.downcase) if volunteer_email.present?
    scope.where(user_id: nil, volunteer_name: volunteer_name).where(volunteer_email: [ nil, "" ])
  end

  def same_person_kilometers
    claims = hub.mileage_claims.where(status: YearlyVolunteering::COUNTED_STATUSES)
                .where("COALESCE(paid_on, created_at::date) BETWEEN ? AND ?", Date.new(on.year, 1, 1), Date.new(on.year, 12, 31))
    claims = if user_id then claims.where(user_id: user_id)
    # Une personne extérieure : par son e-mail quand il est donné, comme ses forfaits.
    elsif volunteer_email.present? then claims.where(user_id: nil).where("LOWER(external_requester_email) = ?", volunteer_email.downcase)
    else claims.where(user_id: nil, external_requester_name: volunteer_name)
    end
    claims.sum(:kilometers).to_d
  end

  def volunteer_present
    errors.add(:base, :volunteer_missing) if user_id.nil? && volunteer_name.blank?
  end

  def within_scale
    return if on.nil? || amount_cents.to_i <= 0 || days.to_i <= 0
    flat_rate = VolunteeringScale.flat_rate(on.year)
    return errors.add(:on, :bareme_unknown, year: on.year) unless flat_rate

    day = (flat_rate[:day] * 100).to_i
    errors.add(:amount_cents, :over_day, max: format_eur(day * days)) if amount_cents > day * days
    yearly = VolunteeringScale.yearly_cap_cents(flat_rate, special: special_category)
    total = same_person_allowances.sum(:amount_cents) + amount_cents
    errors.add(:amount_cents, :over_year, max: format_eur(yearly), total: format_eur(total)) if total > yearly
    km = same_person_kilometers
    if km > VolunteeringScale::MAX_RUNNING_KM
      errors.add(:base, :over_km, km: km.round, max: VolunteeringScale::MAX_RUNNING_KM)
    end
  end

  # La dépense du défraiement s'écrit à sa date : dans un exercice clôturé,
  # elle serait refusée (et le refus perdu dans `after_create`). On le dit avant.
  def fiscal_year_open
    return if on.nil?
    year = FiscalYear.closed_covering(structure_id || Structure.default_for(hub)&.id, on) or return
    errors.add(:base, :fiscal_year_closed, label: year.label, structure: year.structure.name)
  end

  def format_eur(cents)
    ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u")
  end

  def create_payment_expense!
    expense = hub.expenses.create!(
      name: I18n.t("administratio.volunteers.allowance.expense_name", name: volunteer_label, date: I18n.l(on, format: "%d/%m/%Y")),
      supplier: volunteer_label, amount_excl_vat_cents: amount_cents, vat_rate: "exempt", billing_zone: "belgium",
      expense_type: "services_and_goods", category: EXPENSE_CATEGORY, structure: structure,
      status: "ready_for_payment", payment_type: "reimbursement", invoice_date: on
    )
    update_column(:expense_id, expense.id)
  end

  # Retirer un défraiement supprime sa dépense : pas dans un exercice clôturé
  # (le refus de la dépense serait perdu dans `after_destroy`), ni une fois payé.
  def ensure_unpaid
    if (year = FiscalYear.closed_covering(structure_id, on))
      errors.add(:base, :fiscal_year_closed, label: year.label, structure: year.structure.name)
      throw :abort
    end
    return unless paid_or_reconciled?
    errors.add(:base, :paid)
    throw :abort
  end

  def destroy_payment_expense
    return unless expense_id && (expense = Expense.find_by(id: expense_id))
    expense.deletion_reason = I18n.t("administratio.volunteers.allowance.deletion_reason") if expense.respond_to?(:deletion_reason=)
    expense.destroy!
  end
end
