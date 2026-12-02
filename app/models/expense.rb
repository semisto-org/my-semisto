# Administratio (finances) — une DÉPENSE (argent sortant). Reprise de legacy `expenses`
# (métier only) : HT + taux de TVA du hub (config ISC-222) → TVA + TTC calculés,
# fournisseur (texte ou Contact), type, statut, mode de paiement, pôle, dates,
# justificatif. Hub-scopé (patron référentiel, exclu de l'API), montants en cents.
# Payée en ESPÈCES → poste un mouvement de caisse (débit du TTC) via le lien
# `cash_transaction` (rôle du legacy `Cash::Bookkeeper`).
class Expense < ApplicationRecord
  has_rich_text :notes
  require "bigdecimal"
  require "bigdecimal/util"

  BILLING_ZONES = %w[belgium intra_eu extra_eu].freeze
  # Priorité 5 (TVA) — une acquisition intracommunautaire avec autoliquidation va
  # en grille 86 (biens) ou 88 (services) de la déclaration.
  SUPPLY_NATURES = %w[services goods].freeze
  EXPENSE_TYPES = %w[services_and_goods salaries merchandise taxes financial exceptional other].freeze
  STATUSES      = %w[planned processing ready_for_payment paid].freeze
  PAYMENT_TYPES = %w[bank_card bank_transfer cash reimbursement other].freeze
  ZERO_VAT      = %w[0 exempt intracom non_deductible].freeze # taux sans TVA à décompter

  # #374 — une facture importée d'une source externe (Billit/Peppol) porte une
  # ventilation TVA MULTI-TAUX que `vat_rate` (taux unique) ne peut pas reproduire.
  # Quand ce drapeau est posé, les montants fournis font foi et ne sont PAS
  # recalculés. Réservé aux imports : la saisie humaine dérive toujours.
  attr_accessor :preserve_totals

  belongs_to :hub
  scope_regime :hub # ISC-204
  # Structure juridique porteuse de la pièce (2026-07-23) — défaut du hub à la
  # saisie ; le régime TVA de la structure pilote la déclaration périodique.
  belongs_to :structure
  validate :structure_in_hub
  validate :montants_lisibles
  belongs_to :supplier_contact, class_name: "Contact", optional: true
  # Semisto Experience (2026-10-08) — à QUI rembourser (`paid_by` reste un texte
  # libre), et le formateur qui l'a encodée depuis My Semisto.
  belongs_to :beneficiary_contact, class_name: "Contact", optional: true
  belongs_to :experience_trainer, optional: true
  # ISC-1546 — la personne qui a SIGNALÉ la dépense prévue depuis la lentille
  # Finances (nil pour tout ce qui est saisi dans Administratif ou importé).
  belongs_to :requested_by, class_name: "User", optional: true
  # DÉPRÉCIÉ en écriture web : `pole_id` est un miroir (= 1er pôle rattaché) gardé
  # pour l'API et l'importeur legacy. Source de vérité : `poles` (rattachement
  # multi-pôles — reprise du legacy `expenses.poles[]`). Même convergence que
  # `project_id` ↔ `allocations` (voir `sync_project_mirror`).
  belongs_to :pole, optional: true
  has_many :expense_poles, dependent: :destroy
  has_many :poles, through: :expense_poles
  # DÉPRÉCIÉ en écriture web : `project_id` est un miroir (= projet de la 1re
  # ventilation) gardé pour l'API et l'importeur legacy. Source de vérité :
  # `allocations` (ventilation multi-projets, montants HT — feature legacy reprise).
  # Priorité 6 — la dépense justifiée d'un subside (`Subsidy`).
  belongs_to :subsidy, optional: true
  validate { errors.add(:subsidy, :invalid) if subsidy && (subsidy.hub_id != hub_id || subsidy.structure_id != structure_id) }
  belongs_to :project, optional: true
  has_many :allocations, class_name: "ExpenseAllocation", dependent: :destroy
  # Dépense MULTI-TAUX : lignes (libellé + HT + taux) — reprise legacy vat_6/12/21.
  # Sans ligne : mono-taux inchangé. Avec lignes : totaux sommés, vat_rate = "multi".
  has_many :lines, class_name: "ExpenseLine", dependent: :destroy, inverse_of: :expense
  accepts_nested_attributes_for :lines, allow_destroy: true,
    reject_if: ->(attrs) { attrs["amount_euros"].blank? && attrs["label"].blank? && attrs["_destroy"].blank? }

  MULTI_RATE = "multi".freeze
  has_many :allocated_projects, through: :allocations, source: :project
  accepts_nested_attributes_for :allocations, allow_destroy: true,
    reject_if: ->(attrs) { attrs["project_id"].blank? && attrs["_destroy"].blank? }
  # Mouvement de caisse généré si la dépense est payée en espèces (nettoyé à la main).
  belongs_to :cash_transaction, class_name: "Transaction", optional: true
  # Revers du rapprochement (#404) : depuis 2026-07-23 une pièce peut être soldée
  # par PLUSIEURS mouvements (paiement en tranches), d'où `has_many`.
  has_many :reconciled_transactions, class_name: "Transaction", as: :reconciled_document,
           inverse_of: :reconciled_document
  include HasFinanceDocuments # #389 — plusieurs justificatifs par pièce
  # Audit comptable 2026-10-20 (priorité 1) — numéro de pièce et journal des
  # gestes : voir les deux concerns. Inclus APRÈS les associations, pour que la
  # garde de suppression passe avant leurs `dependent: :destroy`.
  include PieceNumbered
  include FinanceJournaled
  before_save :capture_journal_lines
  # Audit comptable (priorité 2) — une dépense d'un exercice clôturé est figée ;
  # son paiement et son affectation analytique restent libres.
  include FiscalYearGuarded
  include PieceDuplicable
  FISCAL_FREE_ATTRIBUTES = %w[status payment_date payment_type paid_by reimbursed cash_transaction_id
                              project_id pole_id requested_by_id billit_order_id external_ref subsidy_id].freeze

  # Défaut automatique : toute pièce sans structure explicite va à la structure
  # par défaut du hub — TOUS les chemins de création (UI, API, imports, jobs)
  # restent valides sans être modifiés un par un.
  before_validation -> { self.structure ||= Structure.default_for(hub) if hub }
  before_validation :compute_totals
  validate :allocations_within_total
  # Capturé AVANT le save : après, les lignes détruites ont quitté la collection
  # et on ne saurait plus distinguer « ventilations retirées » de « jamais ventilée ».
  before_save { @allocations_removed = allocations.any?(&:marked_for_destruction?) }
  after_save :sync_project_mirror
  after_save :sync_pole_mirror
  after_save :sync_cash_movement
  after_destroy :remove_cash_movement

  validates :name, presence: true
  # ISC-223 (reformulé 2026-08-18, décision #676 « Billit émet tout ») — la
  # séquence légale vit chez Billit ; ici on garantit l'INTÉGRITÉ : un numéro
  # de pièce importé est unique par hub. Deux pièces au même numéro dans un
  # même hub seraient deux réalités légales pour un seul document.
  validates :external_ref, uniqueness: { scope: :hub_id }, allow_blank: true
  # ISC-222 (volet TVA) — les taux valides sont ceux configurés sur LE hub de la
  # dépense (+ exempt/intracom), plus aucune liste pays en dur.
  validates :vat_rate, inclusion: { in: ->(expense) {
    (expense.hub&.expense_vat_rate_options || []) + (expense.multi_rate_lines.any? ? [ MULTI_RATE ] : [])
  } }
  # TVA à autoliquider : taux belge explicite. Hors Belgique (intracom/import),
  # vide = pièce à vérifier. En Belgique (2026-10-22, facture Technologue) : le
  # régime du cocontractant — travaux immobiliers facturés sans TVA avec la
  # mention « autoliquidation » (art. 20 AR n° 1) ; vide = pas d'autoliquidation.
  validates :eu_vat_rate, inclusion: { in: ->(e) { [ "" ] + (e.hub&.vat_rates || []) } }
  validate :domestic_reverse_charge_without_vat
  validates :billing_zone, inclusion: { in: BILLING_ZONES }
  validates :supply_nature, inclusion: { in: SUPPLY_NATURES }
  validates :expense_type, inclusion: { in: EXPENSE_TYPES }

  # États légaux (audit comptable, priorité 3) — la rubrique de dépenses du
  # modèle de comptes annuels d'une petite ASBL (AR du 29 avril 2019), tirée du
  # type de dépense.
  LEGAL_RUBRICS = %w[marchandises services_biens_divers remunerations autres_depenses].freeze
  LEGAL_RUBRIC_BY_TYPE = {
    "merchandise" => "marchandises", "services_and_goods" => "services_biens_divers", "salaries" => "remunerations"
  }.freeze

  def self.legal_rubric_for(expense_type) = LEGAL_RUBRIC_BY_TYPE.fetch(expense_type.to_s, "autres_depenses")
  def legal_rubric = self.class.legal_rubric_for(expense_type)
  validates :status, inclusion: { in: STATUSES }
  validates :payment_type, inclusion: { in: PAYMENT_TYPES }
  # Une pièce SAISIE est toujours positive. Une pièce IMPORTÉE peut être un AVOIR
  # (note de crédit Peppol, #374) : montants négatifs assumés, d'où l'exception
  # bornée à `preserve_totals` — que seuls les imports posent.
  validates :amount_excl_vat_cents, numericality: { only_integer: true }
  validates :amount_excl_vat_cents, numericality: { greater_than_or_equal_to: 0 }, unless: :preserve_totals

  scope :recent, -> { order(Arel.sql("COALESCE(expenses.invoice_date, expenses.created_at::date) DESC"), id: :desc) }
  scope :with_status, ->(s) { where(status: s) if s.present? }
  # Justificatif (2026-10-21) : une dépense en attend TOUJOURS un, dès qu'elle est
  # entrée dans les comptes (numérotée) — une dépense planifiée, pas encore.
  scope :sans_justificatif, -> { numbered.where.missing(:documents_attachments) }
  # ISC-1546 — les dépenses prévues que `user` peut RETIRER : les siennes, tant
  # qu'elles sont encore « prévues » (passées en traitement, elles appartiennent
  # aux comptes). Partagé par Finances et l'API (parité 2026-10-05).
  scope :planned_by, ->(user) { where(status: "planned", requested_by: user) }

  # ISC-1546 — « Signaler une dépense prévue » : montant saisi TVA COMPRISE, rangé
  # à taux 0 (Administratif posera la vraie ventilation à l'arrivée de la facture),
  # structure demandée sinon celle par défaut du hub, pôle facultatif. Renvoie la
  # dépense NON sauvegardée — l'écran la ré-affiche en erreur, l'API lève.
  # `structure_id`/`pole_id` se résolvent DANS le hub : un id étranger ne
  # sélectionne rien (ISC-204).
  def self.build_planned(hub:, requested_by:, attributes:, structure_id: nil, pole_id: nil)
    expense = hub.expenses.new(attributes.merge(
      status: "planned", vat_rate: "0", requested_by: requested_by, expense_type: "services_and_goods"
    ))
    expense.structure = hub.structures.find_by(id: structure_id) || Structure.default_for(hub)
    pole = hub.poles.find_by(id: pole_id)
    expense.pole_ids = [ pole.id ] if pole
    expense
  end

  # Semisto Experience — un frais encodé par le formateur depuis My Semisto :
  # montant payé TVA comprise, rangé à taux 0 (Administratif posera la vraie
  # ventilation à la réception du justificatif), « en traitement », en mode
  # remboursement, au formateur comme bénéficiaire, ventilé à 100 % sur la
  # session, au pôle Academy. Renvoie la dépense NON sauvegardée.
  def self.build_experience(proposal:, attributes:, unplanned:)
    activity = proposal.project
    trainer = proposal.experience_trainer
    hub = activity.hub
    expense = hub.expenses.new(attributes.merge(
      status: "processing", vat_rate: "0", payment_type: "reimbursement", expense_type: "services_and_goods",
      paid_by: trainer.name, beneficiary_contact: trainer.contact, experience_trainer: trainer,
      experience_unplanned: unplanned, project: activity
    ))
    expense.structure = Structure.default_for(hub)
    expense.journal_actor_name = trainer.name # sans compte : le journal le nomme
    pole = hub.poles.find_by(canonical_key: "academy")
    expense.pole_ids = [ pole.id ] if pole
    expense
  end

  # Filtres de l'API Administratio (ISC-224 — surface dédiée, hors API polymorphe).
  # `external_ref` porte le marqueur d'idempotence des imports (ex. « billit:42 »).
  scope :with_external_ref, ->(ref) { where(external_ref: ref) if ref.present? }
  scope :invoiced_from, ->(date) { where(invoice_date: date..) if date.present? }
  scope :invoiced_until, ->(date) { where(invoice_date: ..date) if date.present? }
  # Période comptable : date de facture, sinon date de création (même base que
  # l'Overview et la déclaration TVA).
  scope :for_period, ->(range) {
    where("COALESCE(expenses.invoice_date, expenses.created_at::date) BETWEEN ? AND ?", range.begin, range.end) if range
  }
  # Recherche plein-texte simple : objet, fournisseur (texte ou Contact), catégorie,
  # référence externe.
  scope :search, ->(q) {
    next all if q.blank?
    pattern = "%#{sanitize_sql_like(q.strip)}%"
    left_joins(:supplier_contact).where(
      "expenses.name ILIKE :p OR expenses.supplier ILIKE :p OR expenses.category ILIKE :p " \
      "OR expenses.external_ref ILIKE :p OR contacts.first_name ILIKE :p " \
      "OR contacts.last_name ILIKE :p OR contacts.organisation_name ILIKE :p " \
      "OR #{piece_reference_sql} ILIKE :p", p: pattern # numéro de pièce (2026-10-20)
    )
  }

  # Écriture web : la liste de pôles fait foi, MÊME VIDE. On note l'assignation
  # explicite pour distinguer « aucun pôle voulu » (formulaire, toutes cases
  # décochées) de « pôles jamais renseignés » (API/importeur qui ne pose que
  # `pole_id`) — sans ce drapeau, le miroir se reconstruirait tout seul.
  def pole_ids=(ids)
    @poles_assigned = true
    super
  end

  def cash? = payment_type == "cash"
  def paid? = status == "paid"
  def multi_rate? = vat_rate == MULTI_RATE
  # Lignes vivantes (hors _destroy) — base des totaux multi-taux.
  def multi_rate_lines = lines.reject(&:marked_for_destruction?)

  # ── Duplication (PieceDuplicable) ─────────────────────────────────────────
  DUPLICATED_ATTRIBUTES = %w[
    name supplier supplier_contact_id structure_id pole_id vat_included vat_rate billing_zone expense_type category
    payment_type paid_by eu_vat_rate supply_nature
  ].freeze
  def duplicata_defaults = { "invoice_date" => Date.current, "status" => "processing" }
  # Multi-pôles : la source de vérité est `expense_poles`, pas le miroir `pole_id`.
  def duplicata = super.tap { |copy| copy.pole_ids = pole_ids }

  # ── Numéro de pièce et journal (PieceNumbered, FinanceJournaled) ──────────
  def piece_kind = "expense"
  def justificatif_requis? = numbered?
  def justificatif_manquant? = !documents.attached?
  def piece_date = invoice_date || created_at&.to_date
  def in_register? = status != "planned"
  def journal_reconciled? = reconciled_transactions.exists?

  # ── Verrou d'exercice (FiscalYearGuarded) ─────────────────────────────────
  def fiscal_date = piece_date
  def fiscal_date_was = invoice_date_in_database || created_at&.to_date
  def fiscal_free_attributes = FISCAL_FREE_ATTRIBUTES
  def fiscal_payment_dates = will_save_change_to_payment_date? ? [ payment_date ] : []
  def fiscal_lines_touched?
    association(:lines).loaded? && lines.any? { |l| l.new_record? || l.changed? || l.marked_for_destruction? }
  end

  # ── Montants en euros (affichage/saisie FR ; stockage en cents) ─────────────
  def amount_excl_vat_euros = amount_excl_vat_cents ? amount_excl_vat_cents / 100.0 : nil

  # Saisir le HT, c'est dire que le HT fait foi (les scripts, l'API, l'espace formateur).
  # Un montant illisible n'est jamais lu 0 : il laisse le montant tel quel et
  # la pièce refuse de s'enregistrer (`montants_lisibles`). Les milliers se
  # lisent (« 12.345,67 », « 1 234,56 ») : voir `MontantSaisi`.
  def amount_excl_vat_euros=(value)
    self.vat_included = false
    cents = value.blank? ? 0 : MontantSaisi.cents(value)
    return montant_illisible!(:amount_excl_vat_euros) if cents.nil?
    @montants_illisibles = nil
    self.amount_excl_vat_cents = cents
  end

  # Montant SAISI au formulaire (arrondi TVA, 2026-10-20) : HT ou TTC selon
  # `vat_included`. La valeur est retenue telle quelle et posée à la bonne place
  # par `compute_totals`, quel que soit l'ordre d'affectation des paramètres.
  def amount_euros
    cents = vat_included? ? total_incl_vat_cents : amount_excl_vat_cents
    cents ? cents / 100.0 : nil
  end

  def amount_euros=(value)
    cents = value.blank? ? 0 : MontantSaisi.cents(value)
    return montant_illisible!(:amount_euros) if cents.nil?
    @montants_illisibles = nil
    @entered_amount_cents = cents
  end

  def vat_euros = vat_cents / 100.0
  def total_incl_vat_euros = total_incl_vat_cents / 100.0

  private

  def montant_illisible!(attribut)
    (@montants_illisibles ||= []) << attribut
    nil
  end

  def montants_lisibles
    Array(@montants_illisibles).uniq.each { |a| errors.add(a, :montant_illisible) }
  end

  # Les lignes multi-taux comptent pour le journal : leur état avant le save est
  # relu en base (`*_in_database`), leur état après dans la collection vivante.
  def journal_parts = { "lines" => lines.map { |l| journal_line(l) } }

  def journal_extra_changes
    return {} unless @journal_lines_before
    after = multi_rate_lines.map { |l| journal_line(l) }
    before = @journal_lines_before
    @journal_lines_before = nil
    before == after ? {} : { "lines" => [ before, after ] }
  end

  def capture_journal_lines
    touched = lines.any? { |l| l.new_record? || l.changed? || l.marked_for_destruction? }
    @journal_lines_before = touched ? lines.reject(&:new_record?).map { |l| journal_line(l, in_database: true) } : nil
  end

  def journal_line(line, in_database: false)
    read = ->(attr) { in_database ? line.attribute_in_database(attr) : line.public_send(attr) }
    { "label" => read.(:label), "amount_excl_vat_cents" => read.(:amount_excl_vat_cents), "vat_rate" => read.(:vat_rate) }
  end

  # Isolation (ISC-204) : la structure appartient au même hub que la pièce.
  def structure_in_hub
    errors.add(:structure, :invalid) if structure && structure.hub_id != hub_id
  end

  # TVA = HT × taux (0 pour exempt/intracom/0) ; TTC = HT + TVA. Un seul taux par
  # dépense (le mixte multi-lignes du legacy est différé — cf. PR). BigDecimal :
  # les taux configurés par hub peuvent être décimaux (5.5, 2.1 — ISC-222).
  def compute_totals
    return if preserve_totals # #374 — ventilation multi-taux d'une source externe
    lines_live = multi_rate_lines
    if lines_live.any?
      lines_live.each(&:valid?) # force le calcul de la TVA de chaque ligne
      self.amount_excl_vat_cents = lines_live.sum { |l| l.amount_excl_vat_cents.to_i }
      self.vat_cents = lines_live.sum { |l| l.vat_cents.to_i }
      self.vat_rate = MULTI_RATE
    else
      self.vat_rate = hub&.default_vat_rate || "21" if vat_rate == MULTI_RATE
      compute_mono_rate_totals
    end
    self.total_incl_vat_cents = amount_excl_vat_cents.to_i + vat_cents
    compute_eu_vat
  end

  # Un seul taux. Montant saisi HT (défaut) : TVA = HT × taux, arrondie au cent.
  # Saisi TVA COMPRISE (`vat_included`) : le TTC fait foi et la TVA s'en déduit
  # (HT = TTC / (1 + taux), TVA = TTC − HT) — 100,00 € TTC reste 100,00 €.
  # BigDecimal : taux décimaux possibles (config par hub, ISC-222).
  def compute_mono_rate_totals
    entered = @entered_amount_cents
    @entered_amount_cents = nil
    if vat_included?
      gross = entered || total_incl_vat_cents.to_i
      self.amount_excl_vat_cents, self.vat_cents = VatSplit.from_gross(gross, vat_rate)
    else
      self.amount_excl_vat_cents = entered if entered
      self.vat_cents = VatSplit.vat_from_net(amount_excl_vat_cents, vat_rate)
    end
  end

  # TVA autoliquidée explicite : HT × taux notionnel, quelle que soit la zone.
  def compute_eu_vat
    if eu_vat_rate.blank?
      self.eu_vat_rate = ""
      self.eu_vat_cents = 0
    else
      self.eu_vat_cents = (amount_excl_vat_cents.to_i * eu_vat_rate.to_s.to_d / 100).round
    end
  end

  # Autoliquidation belge : le fournisseur n'a pas facturé de TVA, c'est Semisto
  # qui l'acquitte. Une TVA payée en plus serait comptée deux fois.
  def domestic_reverse_charge_without_vat
    return unless billing_zone == "belgium" && eu_vat_rate.present? && eu_vat_rate.to_s.to_d.positive?
    return if ZERO_VAT.include?(vat_rate.to_s)
    errors.add(:eu_vat_rate, :domestic_reverse_charge_with_vat)
  end

  # La somme des ventilations ne peut pas dépasser le HT de la dépense.
  def allocations_within_total
    live = allocations.reject(&:marked_for_destruction?)
    return if live.empty?
    if live.sum { |a| a.amount_cents.to_i } > amount_excl_vat_cents.to_i
      errors.add(:base, :allocations_exceed_total)
    end
  end

  # Convergence des deux écritures :
  #   • ventilations présentes → `project_id` = miroir (1re ventilation), pour
  #     l'API et les lectures legacy ;
  #   • `project_id` posé SANS ventilation (API, importeur) → ventilation auto
  #     à 100 % du HT, pour que la source de vérité reste `allocations`.
  def sync_project_mirror
    live = allocations.reject(&:marked_for_destruction?)
    if live.any?
      mirror = live.first.project_id
      update_column(:project_id, mirror) if mirror != project_id
    elsif @allocations_removed
      # L'utilisateur vient de retirer toutes les ventilations : on vide le miroir.
      update_column(:project_id, nil) if project_id.present?
    elsif project_id.present?
      allocations.create!(project_id: project_id, amount_cents: amount_excl_vat_cents)
    end
  end

  # Convergence des deux écritures pour les pôles (même contrat que le miroir
  # projet ci-dessus) :
  #   • jointures présentes → `pole_id` = miroir (1er pôle), pour l'API et les
  #     lectures legacy ;
  #   • `pole_id` posé SANS jointure (API, importeur) → jointure auto, pour que la
  #     source de vérité reste `expense_poles`.
  def sync_pole_mirror
    ids = expense_poles.reload.order(:id).pluck(:pole_id)
    if ids.any?
      update_column(:pole_id, ids.first) if pole_id != ids.first
    elsif @poles_assigned
      # L'utilisateur vient de décocher tous les pôles : on vide le miroir.
      update_column(:pole_id, nil) if pole_id.present?
    elsif pole_id.present?
      expense_poles.create!(pole_id: pole_id)
    end
    @poles_assigned = false
  end

  # Synchronise le mouvement de caisse : une dépense cash débite la caisse du TTC.
  def sync_cash_movement
    if cash? && total_incl_vat_cents.to_i.positive?
      attrs = {
        amount_cents: -total_incl_vat_cents, currency: "EUR",
        date: (payment_date || invoice_date || Date.current),
        counterpart: supplier.presence || supplier_contact&.nom_civil.to_s, # #1176 (ISC-1104)
        memo: name, category: category, source: "cash_expense", status: "matched",
        updated_at: Time.current
      }
      if cash_transaction
        cash_transaction.update_columns(attrs) # bypass callbacks : amount déjà signé
      else
        # #405 — la caisse de LA structure de la pièce (une caisse par structure).
        tx = CashAccount.caisse_for(hub, structure: structure).transactions.create!(attrs.except(:updated_at))
        update_column(:cash_transaction_id, tx.id)
      end
    else
      remove_cash_movement
    end
  end

  def remove_cash_movement
    return if cash_transaction_id.blank?
    tx_id = cash_transaction_id
    # Détacher la référence AVANT de supprimer le mouvement (sinon la FK bloque).
    update_column(:cash_transaction_id, nil) if persisted? && !destroyed?
    Transaction.where(id: tx_id).delete_all
  end
end
