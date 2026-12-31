class Card < ApplicationRecord
  include Recordable
  include SafeRichAttachments # corps riche : pièces triées à l'écriture, v1 comprise
  include BodyMentions # #786 — citer quelqu'un dans le corps le prévient, abonné ou non
  mentions_in :content
  has_rich_text :content

  # Multi-assignee — mirrors the Todo / todo_assignments pattern (no parallel architecture).
  has_many :card_assignments, dependent: :destroy
  has_many :assignees, through: :card_assignments, source: :user

  # A card's column is the recordable of its parent recording.
  def column = recording&.parent&.recordable
  # Completion is column membership (Done-kind), not a flag.
  def done? = column.is_a?(CardColumn) && column.done?

  # Subtasks are child Todo recordings (same recursive pattern as To-do subtasks).
  def subtask_recordings = recording ? recording.children.where(recordable_type: "Todo").order(:position, :created_at) : Recording.none

  # Déplacer une carte vers une colonne (ISC-134.1/128, généralisé ISC-440).
  #
  # Ce n'est PAS une simple écriture de `parent_id` : entrer dans une colonne
  # « Terminé » horodate la complétion (et en sortir l'efface), la mise en attente
  # est un état de la carte, et le déplacement laisse une trace DATÉE au fil.
  # Écrit ici plutôt que dans le contrôleur, pour que le web et l'API fassent
  # exactement le même geste — recopier ces trois règles ailleurs, c'est se
  # garantir qu'une des deux copies en oubliera une.
  #
  # Renvoie true si quelque chose a bougé (donc si l'événement a été posé).
  def move_to!(column_recording, actor:, on_hold: false, position: nil)
    card_recording = recording
    moved = card_recording.parent_id != column_recording.id || self.on_hold? != on_hold

    card_recording.update!(parent: column_recording)
    target = column_recording.recordable
    arrived_in_finished = target.is_a?(CardColumn) && target.done?
    update!(on_hold: on_hold,
            completed_at: (arrived_in_finished ? (completed_at || Time.current) : nil))
    reposition!(card_recording, column_recording, position) if position.present?

    if moved
      card_recording.record_event!(actor: actor, action: "moved",
                                   details: { column: destination_label(column_recording, on_hold) })
    end
    moved
  end

  # Le libellé de destination tel qu'il apparaît au fil : « Montée » ou
  # « Montée : en attente ».
  def destination_label(column_recording, on_hold)
    column = column_recording.recordable
    name = column.is_a?(CardColumn) ? column.display_name : column_recording.title
    on_hold ? "#{name} : #{I18n.t("ui.on_hold")}" : name
  end

  # ── Parité interface ↔ API (2026-10-05) ─────────────────────────────────────

  # Poser une carte dans une colonne : contenu, assignés, sous-tâches tapées au
  # formulaire (ISC-124/126), trace, et l'avis aux guetteurs de la colonne
  # (ISC-130 — l'auteur exclu). Vivait dans `CardsController#create` ; l'API
  # polymorphe composait une carte nue, sans prévenir la colonne.
  #
  # `subtasks` : une liste de `{ title:, due_on:, assignee_ids: [] }`, dans
  # l'ordre de l'auteur ; une ligne sans titre est ignorée.
  def self.post!(column, creator:, title:, due_on: nil, content: nil, assignee_ids: nil, subtasks: [])
    # 3e relecture #292 : avant TOUTE écriture, la carte ET ses sous-tâches sont
    # bornées aux personnes qui voient le projet (`NotProjectMembers`, 422 / alerte).
    TodoComposer.clamp_assignees!(column.bucket, assignee_ids, *subtask_assignee_lists(subtasks))
    recording = Recording.compose!(
      bucket: column.bucket, creator: creator, parent: column,
      recordable: new(due_on: due_on.presence, content: content), title: title
    )
    recording.recordable.assign!(assignee_ids)
    Array(subtasks).each_with_index do |attrs, position|
      next if attrs.blank?

      attrs = attrs.to_h.with_indifferent_access
      next if attrs[:title].blank?

      subtask = Recording.compose!(bucket: recording.bucket, creator: creator, parent: recording,
                                   recordable: Todo.new(due_on: attrs[:due_on].presence),
                                   title: attrs[:title], position: position)
      ids = Array(attrs[:assignee_ids]).reject(&:blank?)
      subtask.recordable.assignee_ids = ids if ids.any?
    end
    recording.record_event!(actor: creator, action: "created")
    column.notify!(kind: "card_added", actor: creator, recipients: column.subscriptions.map(&:user) - [ creator ])
    recording
  end

  # Les `assignee_ids` des lignes de sous-tâches qui seront réellement posées
  # (une ligne sans titre est ignorée).
  def self.subtask_assignee_lists(subtasks)
    Array(subtasks).filter_map do |attrs|
      next if attrs.blank?

      attrs = attrs.to_h.with_indifferent_access
      attrs[:assignee_ids] if attrs[:title].present?
    end
  end
  private_class_method :subtask_assignee_lists

  # #252 — corriger une carte PAR CLÉ PRÉSENTE : un patch partiel n'écrase jamais
  # les clés absentes (le contenu passait à nil sur un patch d'échéance seule).
  def revised!(attrs)
    attrs = attrs.to_h.with_indifferent_access
    # Avant TOUTE écriture : un assigné déjà présent reste accepté au renvoi.
    TodoComposer.clamp_assignees!(recording.bucket, attrs[:assignee_ids], already: assignee_ids) if attrs.key?(:assignee_ids)
    recording.update!(title: attrs[:title]) if attrs.key?(:title)
    updates = {}
    updates[:due_on]  = attrs[:due_on].presence if attrs.key?(:due_on)
    updates[:content] = attrs[:content]         if attrs.key?(:content)
    update!(updates) if updates.any?
    assign!(attrs[:assignee_ids]) if attrs.key?(:assignee_ids)
    recording
  end

  # Remplacer les assignés ; `nil` ne touche à rien (clé absente du formulaire).
  def assign!(ids)
    return if ids.nil?

    self.assignee_ids = Array(ids).reject(&:blank?)
  end

  # [completed, total] of the card's subtasks, or nil when there are none (drives the fraction badge).
  def subtask_progress
    subs = subtask_recordings.includes(:recordable).to_a
    return nil if subs.empty?
    [ subs.count { |s| s.recordable.completed? }, subs.size ]
  end

  private

  # Insère la carte à l'index demandé et renumérote ses voisines.
  def reposition!(card_recording, column_recording, index)
    neighbours = column_recording.children.where(recordable_type: "Card").active
                               .where.not(id: card_recording.id).order(:position, :created_at).to_a
    neighbours.insert(index.to_i.clamp(0, neighbours.length), card_recording)
    neighbours.each_with_index { |rec, i| rec.update_column(:position, i) }
  end
end
