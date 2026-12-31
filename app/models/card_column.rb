class CardColumn < ApplicationRecord
  include Recordable

  KINDS = %w[triage normal not_now done].freeze
  SYSTEM_KINDS = %w[triage not_now done].freeze
  # Pastille palette offered in the column ••• menu (ISC-131.2). Name → hex in ApplicationHelper#card_column_hex.
  COLORS = %w[gray red orange amber green teal blue indigo purple pink].freeze

  validates :kind, inclusion: { in: KINDS }
  validates :color, inclusion: { in: COLORS }, allow_blank: true

  def done? = kind == "done"
  def triage? = kind == "triage"
  def not_now? = kind == "not_now"
  def normal? = kind == "normal"

  # Basecamp restriction matrix (art. 1063, verbatim):
  #   "Triage, Not Now, and Done can't be put on hold, archived, deleted, or collapsed.
  #    Not Now and Done also can't be renamed."
  # Two ORTHOGONAL locks — the inherited `fixed?` wrongly fused them (Triage is system yet renamable):
  #   structural lock (archive/trash/on-hold/collapse) → work columns only
  #   rename lock                                       → Not Now & Done only (Triage stays editable)
  def system?      = SYSTEM_KINDS.include?(kind)
  def renamable?   = !done? && !not_now?   # triage + normal
  def removable?   = normal?               # archive OR trash (ISC-131.3)
  def holdable?    = normal?               # On Hold area (ISC-129, Phase 5)
  def collapsible? = normal?               # collapse/expand (ISC-131.4, Phase 4)

  # ── Parité interface ↔ API (2026-10-05) ─────────────────────────────────────
  #
  # Les gestes de colonne vivaient dans `CardColumnsController` (placement avant
  # « Terminé », réglages gardés, réordonnancement reconstruit) : l'API ne
  # pouvait que les recopier. Ils descendent ici ; l'écran et le jeton les
  # appellent tous les deux.

  # Un réglage interdit par la matrice (renommer « Terminé », mettre en attente
  # une colonne système) : l'écran répond 403, l'API 403 nommé.
  class Locked < StandardError; end

  # ISC-131 — une nouvelle colonne DE TRAVAIL atterrit avant « Terminé » :
  # « Terminé » reste la dernière.
  def self.add_to!(table, creator:, title:)
    siblings = table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at)
    done = siblings.find { |c| c.recordable.done? }
    position = done ? done.position : siblings.size
    done&.update!(position: done.position + 1)
    Recording.compose!(bucket: table.bucket, creator: creator, parent: table,
                       recordable: new(kind: "normal"), title: title, position: position)
  end

  # Renommer (ISC-131.1, si `renamable?`), recolorer (ISC-131.2), ouvrir la zone
  # « En attente » (ISC-129, colonnes de travail seulement). Seules les clés
  # PRÉSENTES bougent, dans l'ordre de l'écran.
  def configure!(attrs)
    attrs = attrs.to_h.with_indifferent_access
    if attrs.key?(:title)
      raise Locked, "rename" unless renamable?
      recording.update!(title: attrs[:title])
    end
    update!(color: attrs[:color].presence) if attrs.key?(:color)
    if attrs.key?(:on_hold_enabled)
      raise Locked, "on_hold" unless holdable?
      update!(on_hold_enabled: ActiveModel::Type::Boolean.new.cast(attrs[:on_hold_enabled]))
    end
    recording
  end

  # ISC-131.3 — une colonne ne part à la corbeille que VIDE.
  def holds_cards? = recording.children.where(recordable_type: "Card").active.exists?

  # ISC-362 — réordonner les colonnes DE TRAVAIL. La séquence est RECONSTRUITE :
  # Triage, les colonnes de travail dans l'ordre demandé, Pas-maintenant,
  # Terminé. Une colonne système ne bouge donc jamais, et un id étranger au
  # tableau est ignoré. `update_column` saute les callbacks : la permission
  # d'écrire se demande ici (#1170, même refus que la garde du modèle).
  def self.reorder_in!(table, ids, actor:)
    # Lues dans l'ordre affiché : une colonne non citée garde sa place parmi
    # les autres (sans ORDER BY, PostgreSQL rend l'ordre de son tas).
    columns = table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).includes(:recordable).to_a
    work = columns.select { |c| c.recordable.normal? }

    ordered_work = Array(ids).map(&:to_i).filter_map { |id| work.find { |c| c.id == id } }
    ordered_work += (work - ordered_work) # une colonne non citée garde sa place, à la fin

    sequence = columns.select { |c| c.recordable.triage? } + ordered_work +
               columns.select { |c| c.recordable.not_now? } + columns.select { |c| c.recordable.done? }

    Recording.transaction do
      if (project = sequence.first&.bucket) && !project.writable_by?(actor)
        raise Project::ReadOnlyAccess, project
      end
      sequence.each_with_index { |column, position| column.update_column(:position, position) }
    end
    sequence
  end

  # Non-renamable system columns derive their localized label from `kind`;
  # renamable columns use the stored Recording title (i18n constraint).
  def display_name
    return title if renamable? && title.present?
    I18n.t("card_columns.kinds.#{kind}")
  end
end
