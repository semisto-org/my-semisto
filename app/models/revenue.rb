# Administratio (finances) — une RECETTE (argent entrant). Miroir de `Expense` : HT +
# taux de TVA → TVA + TTC calculés, client (Contact), catégorie, statut (draft→received),
# mode d'encaissement, pôle, dates. Hub-scopé (exclu de l'API), montants en cents.
# Encaissée en ESPÈCES → CRÉDITE la caisse du TTC (source `cash_revenue`).
class Revenue < ApplicationRecord
  has_rich_text :notes
  require "bigdecimal"
  require "bigdecimal/util"

  STATUSES         = %w[draft confirmed received].freeze
  # 2026-10-21 — l'app EST la pièce justificative de ces recettes (vente du
  # comptoir, paiement d'une inscription ou d'une cotisation, don payé sur la
  # marketplace des membres) : rien à joindre.
  INTERNAL_ORIGINS = %w[comptoir inscription cotisation don bon_cadeau].freeze
  PAYMENT_METHODS  = %w[bank_card bank_transfer cash other].freeze
  ZERO_VAT         = %w[0 exempt intracom].freeze
  # États légaux (audit comptable, priorité 3) — les quatre rubriques de recettes
  # du modèle de comptes annuels d'une petite ASBL (AR du 29 avril 2019).
  LEGAL_RUBRICS    = %w[cotisations dons_legs subsides autres].freeze

  # #374 — voir Expense#preserve_totals : une facture importée d'une source externe
  # (Billit/Peppol) porte une ventilation TVA multi-taux que `vat_rate` ne peut pas
  # reproduire. Les montants fournis font alors foi. Réservé aux imports.
  attr_accessor :preserve_totals

  belongs_to :hub
  scope_regime :hub # ISC-204
  # Structure juridique porteuse de la pièce (2026-07-23) — défaut du hub à la
  # saisie ; le régime TVA de la structure pilote la déclaration périodique.
  belongs_to :structure
  validate :structure_in_hub
  include EnteredAmounts
  belongs_to :contact, optional: true
  # 2026-10-27 — la facture émise qui la justifie : une recette facturée ne se
  # supprime pas (la facture, elle, ne s'efface jamais).
  has_many :sales_invoices, dependent: :restrict_with_error
  # 2026-12-02 : une recette déduite comme ACOMPTE sur une facture de vente ne
  # se supprime pas non plus (la ligne d'acompte la cite).
  has_many :advance_lines, class_name: "SalesInvoiceLine", foreign_key: :advance_revenue_id,
                           inverse_of: :advance_revenue, dependent: :restrict_with_error
  belongs_to :pole, optional: true
# DÉPRÉCIÉ en écriture web : `project_id` est un miroir (= projet de la 1re
# ventilation) gardé pour l'importeur et les lectures anciennes. Source de
# vérité : `allocations` (ventilation multi-projets, montants HT) — même
# contrat que `Expense#project_id` ↔ `Expense#allocations`.
# Priorité 6 — la tranche d'un subside (`Subsidy`).
belongs_to :subsidy, optional: true
validate { errors.add(:subsidy, :invalid) if subsidy && (subsidy.hub_id != hub_id || subsidy.structure_id != structure_id) }
belongs_to :project, optional: true
has_many :allocations, class_name: "RevenueAllocation", dependent: :destroy, inverse_of: :revenue
has_many :allocated_projects, through: :allocations, source: :project
accepts_nested_attributes_for :allocations, allow_destroy: true,
  reject_if: ->(attrs) { attrs["project_id"].blank? && attrs["project"].blank? && attrs["_destroy"].blank? }
  belongs_to :cash_transaction, class_name: "Transaction", optional: true
  belongs_to :shop_sale, class_name: "Shop::Sale", optional: true # comptoir 8.3b — recette générée par une vente
  # Revers du rapprochement (#404) : depuis 2026-07-23 une pièce peut être soldée
  # par PLUSIEURS mouvements (paiement en tranches), d'où `has_many`.
  has_many :reconciled_transactions, class_name: "Transaction", as: :reconciled_document,
           inverse_of: :reconciled_document
  # Recette MULTI-TAUX : des lignes (libellé + HT + taux) — ex. vente shop =
  # produit 6 % + livraison 21 %. Sans ligne : mono-taux via `vat_rate` (inchangé).
  # Avec lignes : HT/TVA/TTC = somme des lignes, `vat_rate` = "multi".
  has_many :lines, class_name: "RevenueLine", dependent: :destroy, inverse_of: :revenue
  accepts_nested_attributes_for :lines, allow_destroy: true,
    reject_if: ->(attrs) { attrs["amount_euros"].blank? && attrs["label"].blank? && attrs["_destroy"].blank? }

  MULTI_RATE = "multi".freeze
  include HasFinanceDocuments # #389 — plusieurs justificatifs par pièce
  # Audit comptable 2026-10-20 (priorité 1) — numéro de pièce et journal des
  # gestes : voir les deux concerns. Inclus APRÈS les associations, pour que la
  # garde de suppression passe avant leurs `dependent: :destroy`.
  include NumberedRecord
  include FinanceJournaled
  before_save :capture_journal_lines
  # Audit comptable (priorité 2) — une recette d'un exercice clôturé est figée ;
  # son encaissement et son affectation analytique restent libres.
  include FiscalYearGuarded
  include DuplicableRecord
  FISCAL_FREE_ATTRIBUTES = %w[status received_at payment_method cash_transaction_id project_id pole_id
                              contribution_cents billit_order_id external_ref subsidy_id].freeze

  # Défaut automatique : toute pièce sans structure explicite va à la structure
  # par défaut du hub — TOUS les chemins de création (UI, API, imports, jobs)
  # restent valides sans être modifiés un par un.
  before_validation -> { self.structure ||= Structure.default_for(hub) if hub }
  before_validation :compute_totals
  before_validation :guess_legal_rubric
  validate :allocations_within_total
  # Capturé AVANT le save : après, les lignes détruites ont quitté la collection.
  before_save do
    @allocations_removed = allocations.any?(&:marked_for_destruction?)
    @allocations_touched = allocations.any? { _1.new_record? || _1.changed? || _1.marked_for_destruction? }
  end
  after_save :sync_project_mirror
  after_save :sync_cash_movement
  # RÈGLE MÉTIER (Michael, 2026-08-13) — « Un client du Design Labs devient en
  # réalité membre pour un an à titre gratuit à dater de l'émission de sa
  # première facture. » Posée sur le MODÈLE et non sur un contrôleur : une
  # recette se confirme depuis l'écran, depuis un import ou depuis un script, et
  # la règle ne doit pas dépendre du chemin. `after_commit` : rien ne part
  # (courriel de bienvenue compris) tant que la pièce n'est pas écrite.
  after_commit :grant_design_client_membership, on: [ :create, :update ]
  # 2026-12-15 : la recette d'une facture de commande entreprise de bons-cadeaux
  # passe « encaissée » (rapprochement, ou geste manuel) : les bons partent.
  after_commit :fulfil_gift_voucher_orders, on: :update, if: -> { saved_change_to_status? && received? }
  after_destroy :remove_cash_movement

  validates :name, presence: true
  # ISC-223 (reformulé 2026-08-18, décision #676 « Billit émet tout ») — la
  # séquence légale vit chez Billit ; ici on garantit l'INTÉGRITÉ : un numéro
  # de pièce importé est unique par hub. Deux pièces au même numéro dans un
  # même hub seraient deux réalités légales pour un seul document.
  validates :external_ref, uniqueness: { scope: :hub_id }, allow_blank: true
  # ISC-222 (volet TVA) — taux valides = config du hub (+ exempt/intracom).
  validates :vat_rate, inclusion: { in: ->(revenue) {
    (revenue.hub&.vat_rate_options || []) + (revenue.multi_rate_lines.any? ? [ MULTI_RATE ] : [])
  } }
  validates :status, inclusion: { in: STATUSES }
  validates :origine_interne, inclusion: { in: INTERNAL_ORIGINS }, allow_nil: true
  validates :payment_method, inclusion: { in: PAYMENT_METHODS }
  validates :legal_rubric, inclusion: { in: LEGAL_RUBRICS }
  # Une pièce SAISIE est toujours positive. Une pièce IMPORTÉE peut être un AVOIR
  # (note de crédit Peppol, #374) : montants négatifs assumés, d'où l'exception
  # bornée à `preserve_totals` — que seuls les imports posent.
  validates :amount_excl_vat_cents, numericality: { only_integer: true }
  validates :amount_excl_vat_cents, numericality: { greater_than_or_equal_to: 0 }, unless: :preserve_totals
  # #388 — part reversée au fonctionnement de l'ASBL (legacy
  # `contribution_semisto_amount`). Indicateur porté par la recette : elle ne peut
  # pas reverser plus qu'elle n'a encaissé, d'où le plafond au TTC.
  validates :contribution_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :contribution_within_total

  scope :recent, -> { order(Arel.sql("COALESCE(revenues.date, revenues.created_at::date) DESC"), id: :desc) }
  scope :with_status, ->(s) { where(status: s) if s.present? }
  # Période comptable : date de la recette, sinon date de création (même base que
  # l'Overview et la déclaration TVA).
  scope :for_period, ->(range) {
    where("COALESCE(revenues.date, revenues.created_at::date) BETWEEN ? AND ?", range.begin, range.end) if range
  }
  # Recherche plein-texte simple : objet, catégorie, client (Contact), numéro de
  # pièce (« R-2026-0107 », 2026-10-20).
  scope :search, ->(q) {
    next all if q.blank?
    pattern = "%#{sanitize_sql_like(q.strip)}%"
    left_joins(:contact).where(
      "revenues.name ILIKE :p OR revenues.category ILIKE :p OR contacts.first_name ILIKE :p " \
      "OR contacts.last_name ILIKE :p OR contacts.organisation_name ILIKE :p " \
      "OR CONCAT_WS(' ', contacts.first_name, contacts.last_name) ILIKE :p " \
      "OR #{record_reference_sql} ILIKE :p", p: pattern
    )
  }

  # #388 — total des contributions sur un scope de recettes (Vue d'ensemble).
  scope :contributions_cents, -> { sum(:contribution_cents) }

  # Justificatif (2026-10-21) : une recette d'origine interne n'en attend pas, un
  # brouillon pas encore (il n'est pas entré dans les comptes, il n'a pas de numéro).
  scope :without_receipt, -> { numbered.where(origine_interne: nil).where.missing(:documents_attachments) }
  def receipt_required? = origine_interne.blank? && numbered?
  def receipt_missing? = receipt_required? && !documents.attached?

  def cash? = payment_method == "cash"
  def received? = status == "received"
  def multi_rate? = vat_rate == MULTI_RATE
  # Lignes vivantes (hors _destroy) — base des totaux multi-taux.
  def multi_rate_lines = lines.reject(&:marked_for_destruction?)

  # ── Montants en euros (affichage/saisie FR ; stockage en cents) ─────────────
  def amount_excl_vat_euros = amount_excl_vat_cents ? amount_excl_vat_cents / 100.0 : nil

  # Saisir le HT, c'est dire que le HT fait foi (les scripts, l'API, l'espace formateur).
  # Un montant illisible n'est jamais lu 0 : il laisse le montant tel quel et
  # la recette refuse de s'enregistrer (`EnteredAmounts`).
  def amount_excl_vat_euros=(value)
    self.vat_included = false
    cents = read_amount(:amount_excl_vat_euros, value)
    self.amount_excl_vat_cents = cents if cents
  end

  # Montant SAISI au formulaire (arrondi TVA, 2026-10-20) : HT ou TTC selon
  # `vat_included`. La valeur est retenue telle quelle et posée à la bonne place
  # par `compute_totals`, quel que soit l'ordre d'affectation des paramètres.
  def amount_euros
    cents = vat_included? ? total_incl_vat_cents : amount_excl_vat_cents
    cents ? cents / 100.0 : nil
  end

  def amount_euros=(value)
    cents = read_amount(:amount_euros, value)
    @entered_amount_cents = cents if cents
  end

  # #388 — contribution au fonctionnement de l'ASBL (saisie FR ; stockage en cents).
  def contribution_euros = contribution_cents ? contribution_cents / 100.0 : nil

  def contribution_euros=(value)
    cents = read_amount(:contribution_euros, value)
    self.contribution_cents = cents if cents
  end

  def vat_euros = vat_cents / 100.0
  def total_incl_vat_euros = total_incl_vat_cents / 100.0

  # ── Numéro de pièce et journal (NumberedRecord, FinanceJournaled) ──────────
  def record_kind = "revenue"
  def record_date = date || created_at&.to_date
  def in_register? = status != "draft"

  # La rubrique légale qu'une catégorie libre laisse deviner (« Cotisations »,
  # « Dons », « Subsides »…) ; tout le reste est une « autre recette ».
  # Une rubrique donnée (formulaire, API) l'emporte sur la devinette.
  def legal_rubric=(value)
    @legal_rubric_chosen = value.presence
    super(value.presence || legal_rubric)
  end

  def self.legal_rubric_for(category)
    case category.to_s
    when /cotis/i then "cotisations"
    when /(\A|[^[:alpha:]])dons?([^[:alpha:]]|\z)|legs|m[ée]c[ée]nat|libéralit/i then "dons_legs"
    when /subsid|subvention/i then "subsides"
    else "autres"
    end
  end

  # ── Duplication (DuplicableRecord) ─────────────────────────────────────────
  DUPLICATED_ATTRIBUTES = %w[
    name contact_id structure_id pole_id vat_included vat_rate category legal_rubric payment_method registration_income
  ].freeze
  def duplicata_defaults = { "date" => Date.current, "status" => "draft" }
  def duplicata_extra_amounts = %w[contribution_cents]

  # ── Verrou d'exercice (FiscalYearGuarded) ─────────────────────────────────
  def fiscal_date = record_date
  def fiscal_date_was = date_in_database || created_at&.to_date
  def fiscal_free_attributes = FISCAL_FREE_ATTRIBUTES
  def fiscal_payment_dates = will_save_change_to_received_at? ? [ received_at ] : []
  def fiscal_lines_touched?
    association(:lines).loaded? && lines.any? { |l| l.new_record? || l.changed? || l.marked_for_destruction? }
  end
  def journal_reconciled? = reconciled_transactions.exists?

  private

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

  # La somme des ventilations ne dépasse pas le HT de la recette. Un avoir
  # importé (HT négatif, #374) se ventile en négatif, borné de la même façon.
  def allocations_within_total
    live = allocations.reject(&:marked_for_destruction?)
    return if live.empty?

    total = amount_excl_vat_cents.to_i
    sum = live.sum { |a| a.amount_cents.to_i }
    errors.add(:base, :allocations_exceed_total) if total >= 0 ? sum > total : sum < total
  end

  # Convergence des deux écritures (même contrat qu'Expense#sync_project_mirror) :
  #   • ventilations présentes → `project_id` = miroir (1re ventilation) ;
  #   • `project_id` posé SANS ventilation (importeur, script) → ventilation
  #     auto à 100 % du HT, pour que la source de vérité reste `allocations`.
  # Les bons d'une commande entreprise payée par cette recette (2026-12-15).
  def fulfil_gift_voucher_orders
    GiftVoucherOrder.paid_by(self).find_each(&:fulfil!)
  end

  def sync_project_mirror
    live = allocations.reject(&:marked_for_destruction?)
    if live.any?
      mirror = live.first.project_id
      update_column(:project_id, mirror) if mirror != project_id
    elsif @allocations_removed
      update_column(:project_id, nil) if project_id.present?
    elsif project_id.present?
      allocations.create!(project_id: project_id, amount_cents: amount_excl_vat_cents)
    end
  end

  # L'adhésion offerte au client d'un chantier de design, à la première facture.
  # Ne se déclenche qu'au PASSAGE hors brouillon (ou à la création d'une pièce
  # déjà facturée) : une recette qu'on retouche ensuite ne rejoue rien, et le
  # service est de toute façon idempotent.
  def grant_design_client_membership
    # Rattacher un projet design à une pièce déjà facturée compte aussi : c'est
    # à ce moment qu'elle devient la facture d'un chantier de design.
    return unless saved_change_to_status? || previously_new_record? || @allocations_touched
    DesignClientMembership.grant_from_revenue!(self)
  rescue StandardError => e
    # Une adhésion qui échoue ne doit pas empêcher d'enregistrer une recette :
    # la compta passe d'abord, on trace et on rattrape (rake `design_clients`).
    Rails.logger.warn("Adhésion client design non créée pour la recette #{id} : #{e.class} #{e.message}")
  end

  # Isolation (ISC-204) : la structure appartient au même hub que la pièce.
  def structure_in_hub
    errors.add(:structure, :invalid) if structure && structure.hub_id != hub_id
  end

  # On ne reverse pas plus que ce qui est entré. Le TTC est déjà calculé à ce stade
  # (`compute_totals` tourne en before_validation), la comparaison est donc juste.
  def contribution_within_total
    # Sans contribution, rien à plafonner — et il FAUT sortir ici : un AVOIR importé
    # (#374) porte un TTC négatif, sur lequel « 0 ≤ TTC » serait faux.
    return if contribution_cents.to_i.zero?
    return if contribution_cents.to_i <= total_incl_vat_cents.to_i
    errors.add(:contribution_cents, :contribution_exceeds_total)
  end

  def compute_totals
    return if preserve_totals # #374 — ventilation multi-taux d'une source externe
    lines_live = multi_rate_lines
    if lines_live.any?
      # Multi-taux : les lignes font foi — HT/TVA sommés, taux marqué « multi ».
      lines_live.each(&:valid?) # force le calcul de la TVA de chaque ligne
      self.amount_excl_vat_cents = lines_live.sum { |l| l.amount_excl_vat_cents.to_i }
      self.vat_cents = lines_live.sum { |l| l.vat_cents.to_i }
      self.vat_rate = MULTI_RATE
    else
      self.vat_rate = hub&.default_vat_rate || "0" if vat_rate == MULTI_RATE # dernières lignes retirées
      compute_mono_rate_totals
    end
    self.total_incl_vat_cents = amount_excl_vat_cents.to_i + vat_cents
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

  # Une recette encaissée en espèces CRÉDITE la caisse (montant positif).
  def sync_cash_movement
    if cash? && total_incl_vat_cents.to_i.positive?
      attrs = {
        amount_cents: total_incl_vat_cents, currency: "EUR",
        date: (received_at || date || Date.current),
        counterpart: contact&.civil_name.to_s, # #1176 (ISC-1104) — pièce comptable : casse civile memo: name, category: category,
        source: "cash_revenue", status: "matched", updated_at: Time.current
      }
      if cash_transaction
        cash_transaction.update_columns(attrs)
      else
        # #405 — la caisse de LA structure de la pièce (une caisse par structure).
        tx = CashAccount.cash_register_for(hub, structure: structure).transactions.create!(attrs.except(:updated_at))
        update_column(:cash_transaction_id, tx.id)
      end
    else
      remove_cash_movement
    end
  end

  def remove_cash_movement
    return if cash_transaction_id.blank?
    tx_id = cash_transaction_id
    update_column(:cash_transaction_id, nil) if persisted? && !destroyed?
    Transaction.where(id: tx_id).delete_all
  end

  # Tant que personne n'a choisi la rubrique, elle suit la catégorie : à la
  # création, et quand la catégorie change sur une recette dont la rubrique
  # était encore celle que l'ancienne catégorie laissait deviner.
  def guess_legal_rubric
    return if @legal_rubric_chosen.present?
    if new_record?
      self.legal_rubric = self.class.legal_rubric_for(category)
    elsif will_save_change_to_category? && legal_rubric == self.class.legal_rubric_for(category_in_database)
      self.legal_rubric = self.class.legal_rubric_for(category)
    end
    @legal_rubric_chosen = nil
  end
end
