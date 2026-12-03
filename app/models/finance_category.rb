# Administratio — référentiel GÉRÉ des catégories de dépenses/recettes du hub
# (reprise du legacy `expense_categories`). Sert à cadrer la SAISIE : les
# formulaires proposent ces libellés en datalist, mais `Expense#category` /
# `Revenue#category` restent des colonnes TEXTE libres — pas de FK, donc aucune
# rupture pour l'API ni pour les imports, et une valeur hors référentiel reste
# possible. Hub-scopé (patron référentiel, exclu de l'API comme les autres).
#
# 2026-10-22 — l'utilisateur d'Administratif GÈRE ce référentiel (Administratif ›
# Catégories) : créer, renommer, ordonner, archiver, supprimer. Comme le libellé
# est un texte recopié sur chaque pièce, renommer et supprimer DÉPLACENT les
# pièces (`reassign_pieces!`), une par une à travers leur modèle : chaque
# changement est journalisé et le verrou d'exercice tient — une pièce d'un
# exercice clôturé garde son libellé.
class FinanceCategory < ApplicationRecord
  KINDS = %w[expense revenue both].freeze

  # Ce que `rename!`, `remove!` et `reassign_pieces!` ont fait : pièces
  # déplacées, pièces gardées (exercice clôturé, ou pièce que son modèle refuse),
  # et l'issue d'une suppression (:deleted, ou :archived quand des pièces gardent
  # le libellé).
  Outcome = Data.define(:moved, :kept, :result) do
    def self.none(result = nil) = new(moved: 0, kept: 0, result: result)
  end

  belongs_to :hub
  scope_regime :hub # ISC-204

  validates :label, presence: true, uniqueness: { scope: :hub_id, case_sensitive: false }
  validates :kind, inclusion: { in: KINDS }
  validate :system_label_kept, on: :update
  before_destroy :system_label_kept_for_destroy

  scope :active, -> { where(enabled: true) }
  scope :ordered, -> { order(:position, :label) }
  # `both` répond aux deux surfaces ; sinon on filtre sur le côté demandé.
  scope :for_kind, ->(kind) { where(kind: [ kind.to_s, "both" ]) }

  # Libellés proposés en datalist pour une surface donnée (dépense ou recette).
  def self.labels_for(hub, kind)
    hub.finance_categories.active.for_kind(kind).ordered.pluck(:label)
  end

  # Le label est saisi à la main : on normalise les espaces pour que l'unicité
  # attrape « Matériel » et « Matériel  » comme un seul et même doublon.
  def label=(value)
    super(value.is_a?(String) ? value.strip : value)
  end

  # ── Libellés posés par My Semisto lui-même ─────────────────────────────────
  # Les notes km, Billit, Stripe, le comptoir, les inscriptions et les devis
  # écrivent ces libellés en dur sur les pièces qu'ils créent : les renommer ou
  # les supprimer ferait renaître l'ancien libellé à la pièce suivante. Ils
  # s'ordonnent, changent de côté et s'archivent, c'est tout.
  def self.system_labels
    [ MileageClaim::EXPENSE_CATEGORY, VolunteerAllowance::EXPENSE_CATEGORY, Shop::Sale::REVENUE_CATEGORY,
      BillitInvoice::REVENUE_CATEGORY, BillitInvoice::EXPENSE_CATEGORY,
      "Frais bancaires", "Cotisations", "Formations", MarketplaceOrder::REVENUE_CATEGORY,
      I18n.t("conceptio.quotes.revenue_category", locale: :fr) ]
  end

  def self.system_label?(label)
    texte = label.to_s.strip
    system_labels.any? { |s| s.casecmp?(texte) }
  end

  def system? = self.class.system_label?(label_in_database || label)

  # ── Usage : combien de pièces portent chaque libellé ───────────────────────
  # Hash{libellé en minuscules => { expenses:, revenues:, label: } } — une
  # requête groupée par table, casse et espaces ignorés (le libellé est tapé).
  def self.usage_for(hub)
    usage = Hash.new { |h, k| h[k] = { expenses: 0, revenues: 0, label: nil } }
    { expenses: hub.expenses, revenues: hub.revenues }.each do |cle, scope|
      cle_sql = Arel.sql("LOWER(TRIM(category))")
      scope.where.not(category: [ nil, "" ]).group(cle_sql)
           .pluck(cle_sql, Arel.sql("MIN(TRIM(category))"), Arel.sql("COUNT(*)"))
           .each do |cle_libelle, libelle, n|
        next if cle_libelle.blank?
        usage[cle_libelle][cle] += n
        usage[cle_libelle][:label] ||= libelle
      end
    end
    usage
  end

  def self.pieces_scopes(hub, label)
    cle = label.to_s.strip.downcase
    [ hub.expenses, hub.revenues ].map { |scope| scope.where("LOWER(TRIM(category)) = ?", cle) }
  end

  def self.pieces_count(hub, label) = pieces_scopes(hub, label).sum(&:count)

  # Déplace les pièces du hub qui portent `from` vers `to`, une par une à
  # travers leur modèle (journal + verrou d'exercice). Une pièce que le verrou
  # ou une validation refuse garde son libellé : elle est comptée dans `kept`.
  def self.reassign_pieces!(hub, from:, to:)
    moved = kept = 0
    pieces_scopes(hub, from).each do |scope|
      scope.find_each do |piece|
        if piece.fiscal_locked?
          kept += 1
        elsif piece.update(category: to)
          moved += 1
        else
          kept += 1
        end
      end
    end
    Outcome.new(moved: moved, kept: kept, result: nil)
  end

  # Renommer (et, au passage, changer de côté ou d'état) : le référentiel ET
  # les pièces qui portaient l'ancien libellé.
  def modify!(attrs)
    attrs = attrs.to_h.symbolize_keys.slice(:label, :kind, :enabled)
    transaction do
      ancien = label
      update!(attrs)
      next Outcome.none if ancien == label
      self.class.reassign_pieces!(hub, from: ancien, to: label)
    end
  end

  # Supprimer. Sans pièce : la ligne part. Avec des pièces : il faut une
  # catégorie de remplacement, qui les reçoit ; si certaines gardent le libellé
  # (exercice clôturé), la catégorie est archivée plutôt que supprimée — un
  # libellé encore porté par une pièce reste dans le référentiel.
  def remove!(replacement: nil)
    if system?
      errors.add(:base, :system_label)
      raise ActiveRecord::RecordInvalid, self
    end
    count = self.class.pieces_count(hub, label)
    return Outcome.new(moved: 0, kept: 0, result: destroy! && :deleted) if count.zero?

    if replacement.nil? || replacement == self || replacement.hub_id != hub_id
      errors.add(:base, :in_use, count: count)
      raise ActiveRecord::RecordInvalid, self
    end
    transaction do
      moved = self.class.reassign_pieces!(hub, from: label, to: replacement.label)
      if moved.kept.positive?
        update!(enabled: false)
        moved.with(result: :archived)
      else
        destroy!
        moved.with(result: :deleted)
      end
    end
  end

  # Monter ou descendre d'un cran parmi les catégories du même état (actives
  # entre elles, archivées entre elles), puis renuméroter toute la liste.
  def move!(direction)
    toutes = hub.finance_categories.ordered.to_a
    soeurs = toutes.each_index.select { |i| toutes[i].enabled == enabled }
    rang = soeurs.index { |i| toutes[i].id == id }
    voisin = direction.to_s == "up" ? rang - 1 : rang + 1
    return false if voisin.negative? || voisin >= soeurs.size

    a, b = soeurs[rang], soeurs[voisin]
    toutes[a], toutes[b] = toutes[b], toutes[a]
    transaction do
      toutes.each_with_index { |c, pos| c.update_columns(position: pos) unless c.position == pos }
    end
    true
  end

  private

  def system_label_kept
    return unless will_save_change_to_label? && self.class.system_label?(label_in_database)
    errors.add(:base, :system_label)
  end

  def system_label_kept_for_destroy
    return if destroyed_by_association || !self.class.system_label?(label_in_database)
    errors.add(:base, :system_label)
    throw :abort
  end
end
