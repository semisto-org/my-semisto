# Administratio — une STRUCTURE JURIDIQUE du hub (ASBL, SRL…). Chaque pièce
# comptable (dépense, recette) et chaque compte de trésorerie appartient à une
# structure. Le régime TVA décide de la déclaration périodique : `normal` =
# assujettie (grilles), `franchise` = franchise de la taxe (pas de déclaration).
# Une seule structure par défaut par hub (pré-sélection des formulaires).
class Structure < ApplicationRecord
  VAT_REGIMES = %w[normal franchise].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  has_many :expenses, dependent: :restrict_with_error
  has_many :revenues, dependent: :restrict_with_error
  has_many :sales_invoices, dependent: :restrict_with_error
  has_many :cash_accounts, dependent: :restrict_with_error
  has_many :fiscal_years, dependent: :destroy
  has_many :budgets, dependent: :destroy
  has_many :subsidies, dependent: :destroy
  has_many :administrative_deadlines, dependent: :destroy
  has_many :volunteer_allowances, dependent: :destroy
  has_many :board_mandates, dependent: :destroy
  has_many :vat_declarations, dependent: :restrict_with_error
  has_many :general_assemblies
  has_many :member_enrollments

  # Ce qui empêche de supprimer la structure : ses pièces, ses comptes, et ses
  # REGISTRES légaux (assemblées, membres, mandats au CA, défraiements,
  # exercices clôturés, budgets votés). Sans cette garde, les `dependent:
  # :destroy` effaçaient un exercice clôturé ou un mandat avec la structure, et
  # une assemblée ou une adhésion levait une violation de clé étrangère. Le hub
  # qui disparaît l'emporte, lui (`destroyed_by_association`).
  REGISTRES = {
    expenses: -> { expenses }, revenues: -> { revenues }, sales_invoices: -> { sales_invoices },
    cash_accounts: -> { cash_accounts }, vat_declarations: -> { vat_declarations },
    general_assemblies: -> { general_assemblies }, member_enrollments: -> { member_enrollments },
    board_mandates: -> { board_mandates }, volunteer_allowances: -> { volunteer_allowances },
    closed_fiscal_years: -> { fiscal_years.closed }, approved_budgets: -> { budgets.where(status: "approved") }
  }.freeze

  def registres_portes = REGISTRES.select { |_cle, rel| instance_exec(&rel).exists? }.keys
  def deletable? = registres_portes.empty?

  before_destroy prepend: true do
    next if destroyed_by_association
    portes = registres_portes
    next if portes.empty?
    errors.add(:base, :registres_portes, registres: portes.map { |cle| I18n.t("activerecord.errors.models.structure.registres.#{cle}") }.to_sentence)
    throw :abort
  end

  validates :name, presence: true, uniqueness: { scope: :hub_id }
  validates :vat_regime, inclusion: { in: VAT_REGIMES }
  # 2026-10-27 — la suite des factures de vente ne recule jamais : un numéro déjà
  # émis ne se réattribue pas.
  validates :next_invoice_number, numericality: { only_integer: true, greater_than: 0 }
  validate do
    last = persisted? ? sales_invoices.maximum(:number) : nil
    errors.add(:next_invoice_number, :greater_than, count: last) if last && next_invoice_number.to_i <= last
  end
  # Ces deux-là finissent en `href` sur un devis lu par un client : seul le web
  # y a sa place. Sans la garde, un `javascript:…` saisi dans le formulaire
  # deviendrait un lien exécutable (Brakeman le dit, et il a raison).
  validates :terms_url, :website, format: { with: %r{\Ahttps?://\S+\z}i, allow_blank: true }

  after_save :ensure_single_default

  scope :ordered, -> { order(:position, :id) }

  def franchise? = vat_regime == "franchise"

  # ── LE REGISTRE UBO (gouvernance, priorité 4) ──────────────────────────────
  # Les bénéficiaires effectifs d'une ASBL sont ses administrateurs et ses
  # représentants. Le registre se CONFIRME chaque année, et se met à jour dans
  # le mois de tout changement au conseil. Ce qu'on suit ici : la date de la
  # dernière confirmation, et ce qu'elle laisse à faire.
  #   :never    — jamais confirmé ;
  #   :changed  — le conseil a changé depuis (nomination ou fin de mandat) ;
  #   :overdue  — confirmé il y a plus d'un an ;
  #   :ok       — à jour (le prochain rendez-vous : un an après).
  def ubo_status(on = Date.current)
    return :never if ubo_confirmed_on.nil?
    last_change = BoardMandate.last_change_on(self)
    return :changed if last_change && last_change > ubo_confirmed_on && last_change <= on
    return :overdue if ubo_confirmed_on + 1.year < on
    :ok
  end

  def ubo_due_on = ubo_confirmed_on && ubo_confirmed_on + 1.year

  # ── L'IDENTITÉ COMMERCIALE (vague devis, réponse 8) ───────────────────────
  # Un devis dit qui l'émet, où lui écrire, où le payer et à quelles conditions.
  # Ces champs étaient absents : la structure ne portait que de quoi tenir une
  # compta. `postal_lines` sert les documents (une ligne par ligne d'adresse) ;
  # `complete_for_quoting?` dit à l'écran ce qui manque plutôt que d'imprimer un
  # devis à trous.
  def postal_lines = address.to_s.split("\n").map(&:strip).reject(&:empty?)

  QUOTING_FIELDS = %i[address email enterprise_number iban].freeze

  # Priorité 5 (TVA) — le numéro de TVA belge est le numéro d'entreprise : dix
  # chiffres, sans « BE » ni points (« 0790.631.657 » → « 0790631657 »).
  def vat_digits
    digits = enterprise_number.to_s.gsub(/\D/, "")
    digits.size == 9 ? "0#{digits}" : digits
  end

  # L'adresse en trois morceaux pour Intervat : la dernière ligne « 5530 Yvoir »
  # donne le code postal et la localité, les autres la rue.
  def postal_parts
    lines = postal_lines
    m = lines.last.to_s.match(/\A(?:B-?|BE-?)?(\d{4})\s+(.+)\z/i)
    return { street: lines.join(", "), post_code: "", city: "" } unless m
    { street: lines[0...-1].join(", "), post_code: m[1], city: m[2] }
  end

  def missing_for_quoting = QUOTING_FIELDS.reject { |field| public_send(field).to_s.strip.present? }
  def complete_for_quoting? = missing_for_quoting.empty?

  def self.default_for(hub) = hub.structures.find_by(default: true) || hub.structures.ordered.first

  private

  # Une seule structure par défaut par hub : poser le défaut ici retire l'autre.
  def ensure_single_default
    return unless default? && saved_change_to_default?
    hub.structures.where.not(id: id).where(default: true).update_all(default: false)
  end
end
