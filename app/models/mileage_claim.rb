# Issue #372 — Administratio : une NOTE DE FRAIS KILOMÉTRIQUES d'un membre du hub
# (remplace la DB Notion « Remboursements de frais kilométriques » + le Tally).
# Patron référentiel hub-scopé (comme `CashAccount`/`MembershipFeeRate`) : PAS un
# recordable, montants en cents, identifiant séquentiel `KM-n` par hub.
#
# Le tarif/km est une configuration DU HUB (`Hub#mileage_rate_cents`, défaut 42 c/km)
# COPIÉE dans la note à la création : indexer le tarif du hub ne réécrit jamais les
# notes déjà introduites. Le montant est TOUJOURS dérivé (km × tarif), jamais saisi.
#
# Cycle de vie : submitted → approved → paid, ou submitted → rejected. Passer une
# note approuvée à « payée » génère l'`Expense` correspondante (remboursement), qui
# devient rapprochable d'un virement bancaire par la mécanique existante
# (`Transaction#reconciliation_candidates` / `#reconcile_with!`) — aucun code de
# rapprochement nouveau.
class MileageClaim < ApplicationRecord
  STATUSES = %w[submitted approved paid rejected].freeze
  EXPENSE_CATEGORY = "Déplacements".freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  include BelongsToStructure # #405 — la note est portée par UNE structure
  # Le demandeur. Optionnel depuis la reprise Notion (2026-10-20) : une note
  # historique d'une personne SANS COMPTE dans le hub garde son nom et son e-mail
  # (`external_requester_*`) — la base exige l'un ou l'autre.
  belongs_to :user, optional: true
  belongs_to :decided_by, class_name: "User", optional: true
  belongs_to :expense, optional: true                     # pièce générée au paiement
  # #749 — les lignes de temps couvertes par cette note. Le lien est POSÉ à la
  # génération et ne bouge plus : c'est lui qui empêche un kilomètre d'être
  # remboursé deux fois.
  has_many :timesheets, dependent: :nullify
  # Audit comptable 2026-10-20 — création, modification champ par champ et
  # suppression (avec instantané et motif) passent au journal des pièces.
  include FinanceJournaled
  # A12 : les kilomètres et le tarif TAPÉS se lisent comme un montant
  # (`MontantSaisi`) : « 95,5 », « 1 234,5 », « 0,42 ». Ce qui ne se lit pas,
  # ou porte plus de décimales que le stockage (une pour les km, deux pour le
  # tarif en euros), est refusé : jamais arrondi en silence, jamais 0.
  include MontantsSaisis

  before_validation :apply_hub_rate, on: :create
  before_validation :assign_sequence_number, on: :create
  before_validation :compute_amount

  # Décimaux admis (une décimale) : l'historique Notion en porte, et le montant
  # remboursé doit s'y retrouver au centime.
  validates :kilometers, numericality: { greater_than: 0 }
  validates :rate_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :period, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :sequence_number, uniqueness: { scope: :hub_id }
  validate :requester_present
  validate :amount_frozen_once_expensed, on: :update

  scope :recent, -> { order(created_at: :desc, id: :desc) }
  scope :with_status, ->(s) { where(status: s) if s.present? }

  # Les notes que `user` voit dans `hub` : un admin du hub voit tout, un membre
  # uniquement les siennes. Le filtre s'applique AVANT tout `find` — la note d'un
  # autre membre est donc introuvable (404), pas juste masquée. Partagé par l'écran
  # et l'API (parité interface ↔ API, 2026-10-05).
  def self.visible_to(user, hub)
    claims = hub.mileage_claims
    hub.memberships.exists?(user_id: user.id, role: "admin") ? claims : claims.where(user: user)
  end

  # Seul l'auteur retire sa propre note, et seulement tant qu'elle est à valider.
  def withdrawable_by?(someone) = user_id.present? && user_id == someone.id && submitted?

  # MODIFIER une note (2026-10-20, Michael : « modifier les notes depuis
  # l'interface et le MCP ») : un admin du hub, toujours ; l'auteur, tant que sa
  # note est à valider. Les kilomètres et le tarif se figent dès qu'une dépense
  # est liée (`amount_locked?`) — la période et le trajet restent corrigeables.
  # `hub_admin:` se passe quand on l'a déjà (une liste : une requête pour
  # toutes les lignes, pas une par note).
  def editable_by?(someone, hub_admin: hub_admin?(someone))
    return true if hub_admin
    withdrawable_by?(someone)
  end

  # SUPPRIMER : l'auteur qui retire sa note à valider, ou un admin du hub tant
  # qu'aucune dépense n'est liée. Une note adossée à une pièce comptable ne
  # s'efface pas (la dépense et son rapprochement resteraient orphelins) — cas de
  # KM-9, payée en 2024 sans pièce, que Michael veut pouvoir supprimer.
  def deletable_by?(someone)
    return false if expense_id.present?
    withdrawable_by?(someone) || hub_admin?(someone)
  end

  # Le montant est celui de la dépense liée, au centime : on ne le réécrit plus.
  def amount_locked? = expense_id.present?

  # Journal des pièces : une note adossée à sa dépense ne se supprime pas (la
  # garde du concern la refuse) ; l'auteur qui retire sa note à valider n'a pas
  # à se justifier, toute autre suppression laisse son motif au journal.
  def journal_reconciled? = expense_id.present?
  def deletion_reason_required? = !submitted?
  def piece_reference = reference

  # Le nom complet du demandeur, compte ou personne externe.
  def requester_name = user&.full_name || external_requester_name.to_s
  def requester_display_name = user&.display_name || external_requester_name.to_s

  # Les kilomètres tels qu'on les lit : « 120 », « 95,5 ».
  def kilometers_label
    ActiveSupport::NumberHelper.number_to_rounded(kilometers.to_d, precision: 1, strip_insignificant_zeros: true,
                                                                    separator: ",", delimiter: " ")
  end

  def submitted? = status == "submitted"
  def approved?  = status == "approved"
  def paid?      = status == "paid"
  def rejected?  = status == "rejected"

  # « KM-12 » — l'identifiant humain repris de Notion, préservé à l'import.
  def reference = "KM-#{sequence_number}"

  def amount_euros = amount_cents.to_i / 100.0
  def rate_euros   = rate_cents.to_i / 100.0

  # Des kilomètres tapés (« 95,5 ») : une décimale au plus, comme la colonne.
  def kilometers_saisis=(valeur)
    centiemes = lire_montant(:kilometers, valeur)
    if centiemes && (centiemes % 10).nonzero?
      @montants_illisibles << :kilometers
      return
    end
    self.kilometers = BigDecimal(centiemes) / 100 if centiemes
  end

  # Un tarif tapé en euros (« 0,42 ») : deux décimales au plus, le stockage
  # est en cents. Le barème fédéral à quatre décimales ne s'arrondit pas ici.
  def rate_euros=(valeur)
    cents = lire_montant(:rate_cents, valeur)
    self.rate_cents = cents if cents
  end

  # Un admin peut décider d'une note SAUF de la sienne — exception explicite du
  # cadrage (#372) : un hub n'ayant qu'UN SEUL admin (cas Semisto) s'auto-approuve,
  # sinon la note resterait bloquée pour toujours.
  def decidable_by?(decider)
    return false unless submitted?
    return false unless hub.memberships.exists?(user_id: decider.id, role: "admin")
    decider.id != user_id || hub.memberships.where(role: "admin").count == 1
  end

  # #749 — la note générée par le SYSTÈME le 1er du mois. Elle naît déjà
  # approuvée (décision Michael du 2026-08-19 : Michael n'a plus qu'à virer et
  # rapprocher), et sa dépense est créée dans la foulée, « prête au paiement ».
  #
  # `decided_by` reste NIL — c'est la marque d'une décision système, pas d'un
  # humain ; `decision_reason` le dit en clair pour qui lira la note dans six
  # mois. Le tarif est copié par `apply_hub_rate` comme pour toute note : indexer
  # le tarif du hub ne réécrira jamais celle-ci.
  #
  # Tout se passe dans UNE transaction : la note, sa dépense, ses ventilations et
  # le marquage des timesheets. Un échec au milieu ne laisse pas des kilomètres
  # marqués « remboursés » sans note en face.
  def self.generate_for!(hub:, user:, timesheets:, period:, structure: nil)
    lignes = Array(timesheets).select { |t| t.kilometers.to_i.positive? && t.mileage_claim_id.nil? }
    return nil if lignes.empty?

    transaction do
      note = hub.mileage_claims.create!(
        user: user,
        structure: structure || hub.ensure_default_structure!,
        kilometers: lignes.sum { |t| t.kilometers.to_i },
        period: period,
        journey: journey_for(lignes),
        status: "approved",
        decided_by: nil,
        decided_at: Time.current,
        decision_reason: I18n.t("administratio.mileage_claims.system_decision")
      )
      Timesheet.where(id: lignes.map(&:id)).update_all(mileage_claim_id: note.id)
      note.create_ready_expense!(lignes)
      note
    end
  end

  # Le TRAJET, lisible ligne par ligne : c'est la pièce justificative. Une note
  # qui ne dirait que « 340 km » ne serait pas contrôlable.
  def self.journey_for(timesheets)
    timesheets.sort_by(&:worked_on).map do |t|
      projet = t.recording&.bucket&.name
      [ I18n.l(t.worked_on, format: :default), projet, t.description.presence, "#{t.kilometers} km" ]
        .compact_blank.join(" · ")
    end.join("
")
  end

  # #749 — la dépense « prête au paiement » qui accompagne la note auto-approuvée.
  # Elle apparaît dans Administratio en attente de virement ; c'est `mark_paid!`
  # qui la basculera ensuite en « payée », SANS en créer une seconde.
  #
  # Ventilée par PROJET au pro-rata des kilomètres : les lectures « dépenses par
  # projet » passent par les allocations, et une dépense non ventilée y serait
  # invisible. Le dernier projet absorbe l'arrondi — la somme des ventilations
  # égale le total au centime près, toujours.
  def create_ready_expense!(timesheets)
    depense = hub.expenses.create!(
      build_expense_attributes(Date.current).merge(status: "ready_for_payment", payment_date: nil)
    )
    allocate_by_kilometers!(depense, timesheets)
    update!(expense: depense)
    depense
  end

  def allocate_by_kilometers!(depense, timesheets)
    par_projet = timesheets.group_by { |t| t.recording&.bucket }.reject { |projet, _| projet.nil? }
    return if par_projet.empty?

    total_km = timesheets.sum { |t| t.kilometers.to_i }
    reparti = 0
    lignes = par_projet.map { |projet, list| [ projet, list.sum { |t| t.kilometers.to_i } ] }
    lignes.each_with_index do |(projet, km), i|
      montant = if i == lignes.size - 1
        amount_cents.to_i - reparti # le dernier absorbe l'arrondi
      else
        (amount_cents.to_i * km / total_km.to_f).round
      end
      reparti += montant
      depense.allocations.create!(project: projet, amount_cents: montant)
    end
  end

  def approve!(by:)
    update!(status: "approved", decided_by: by, decided_at: Time.current, decision_reason: nil)
  end

  def reject!(by:, reason: nil)
    update!(status: "rejected", decided_by: by, decided_at: Time.current, decision_reason: reason.presence)
  end

  # Marque la note comme PAYÉE et génère la pièce comptable : une dépense de
  # remboursement, TTC = montant de la note (pas de TVA sur un remboursement de
  # frais), statut `paid`. Idempotent : une note déjà payée ne recrée rien.
  def mark_paid!(on: Date.current)
    return self if paid?
    raise ActiveRecord::RecordInvalid, self unless approved?

    self.class.transaction do
      # #749 — une note générée porte DÉJÀ sa dépense, « prête au paiement » :
      # payer la met à jour au lieu d'en créer une seconde (sinon le hub
      # décaisserait deux fois dans sa comptabilité). Une note soumise à la main
      # avant la bascule n'en a pas — celle-là naît ici, comme avant.
      generated = expense
      if generated
        generated.update!(status: "paid", payment_date: on, invoice_date: generated.invoice_date || on)
      else
        generated = hub.expenses.create!(build_expense_attributes(on))
      end
      update!(status: "paid", expense: generated, paid_on: on)
    end
    self
  end

  # Attributs de l'`Expense` de remboursement. TTC = montant de la note : on pose
  # le HT et un taux SANS TVA (`exempt`), `Expense#compute_totals` en dérive
  # TVA = 0 et TTC = HT — donc un montant exact pour le rapprochement bancaire.
  def build_expense_attributes(payment_date)
    {
      name: I18n.t("administratio.mileage_claims.expense_name", reference: reference, period: period),
      supplier: requester_name, # #1063 (ISC-968 b) — pièce comptable : nom complet
      amount_excl_vat_cents: amount_cents,
      vat_rate: "exempt",
      billing_zone: "belgium",
      expense_type: "services_and_goods",
      category: EXPENSE_CATEGORY,
      # #405 — la dépense de remboursement est portée par LA structure de la note,
      # pas par la structure par défaut du hub : c'est elle qui décaisse.
      structure: structure,
      status: "paid",
      payment_type: "reimbursement",
      invoice_date: payment_date,
      payment_date: payment_date
    }
  end

  private

  def apply_hub_rate
    self.rate_cents = hub&.mileage_rate_cents if rate_cents.blank? || rate_cents.to_i.zero?
  end

  # Séquence `KM-n` par hub. Pas de `SEQUENCE` Postgres : l'import Notion doit
  # pouvoir imposer ses propres numéros historiques (idempotence de la reprise).
  def assign_sequence_number
    return if sequence_number.present?
    return if hub_id.blank?
    self.sequence_number = (self.class.where(hub_id: hub_id).maximum(:sequence_number) || 0) + 1
  end

  def compute_amount
    self.amount_cents = (kilometers.to_d * rate_cents.to_i).round
  end

  def requester_present
    errors.add(:user, :blank) if user.nil? && external_requester_name.blank?
  end

  def hub_admin?(someone) = someone.present? && hub.memberships.exists?(user_id: someone.id, role: "admin")

  def amount_frozen_once_expensed
    return unless expense_id_was.present?
    errors.add(:kilometers, :locked_by_expense) if will_save_change_to_kilometers?
    errors.add(:rate_cents, :locked_by_expense) if will_save_change_to_rate_cents?
  end
end
