class HillChartSnapshot < ApplicationRecord
  include Recordable
  include HillChartBroadcasting

  # The rich note from the update composer ("Add extra details about your
  # changes…") — shared ActionText editor, no parallel architecture (ISC-145).
  has_rich_text :note

  # ISC-892 — un instantané change ce que le bloc AFFICHE (auteur, « Mis à jour
  # il y a… », compteur du pager) même quand aucun point n'a bougé : il se
  # diffuse donc pour lui-même, et pas seulement à travers les positions.
  after_create_commit :broadcast_hill_chart!

  # positions: { "<todolist_recording_id>" => Integer(0..100) } captured at
  # update time. Stored on the snapshot so history (ISC-142) is faithful even
  # if a list's live position changes afterwards.
  def position_for(recording_id) = positions[recording_id.to_s]&.to_i

  # ── Parité interface ↔ API (2026-10-05) ─────────────────────────────────────

  # Les listes suivies d'un todoset, dans l'ordre de l'écran.
  def self.tracked_lists(todoset)
    todoset.children.where(recordable_type: "Todolist").active.order(:position, :created_at)
           .select { |l| l.recordable.tracked_on_hill? }
  end

  # « Enregistrer cette mise à jour » (ISC-139/140/141) : poser la position de
  # chaque liste suivie qu'on a glissée (bornée 0..100), prendre UN instantané
  # daté de toute la colline, puis prévenir selon le choix « qui est prévenu ».
  # Vivait dans `HillChartsController#create` ; l'API polymorphe ne savait
  # poser qu'un instantané nu, sans déplacer les points ni prévenir personne.
  #
  # `dragged` : `{ "<todolist_recording_id>" => 0..100 }`.
  def self.record!(todoset, actor:, dragged:, note: nil, notify: nil, notify_user_ids: nil)
    dragged = dragged.to_h.transform_keys(&:to_s)
    positions = {}
    tracked_lists(todoset).each do |list|
      list.recordable.update!(hill_position: dragged[list.id.to_s].to_i.clamp(0, 100)) if dragged.key?(list.id.to_s)
      positions[list.id.to_s] = list.recordable.hill_position.to_i
    end

    snapshot = Recording.compose!(bucket: todoset.bucket, creator: actor, parent: todoset,
                                  recordable: new(positions: positions))
    snapshot.recordable.update!(note: note) if note.present?
    snapshot.subscribe!(actor)
    snapshot.record_event!(actor: actor, action: "hill_charted")
    notify_about(snapshot, todoset, actor, notify, notify_user_ids)
    snapshot
  end

  # ISC-140 « En publiant, prévenir… » : les abonnés du TODOSET (le défaut),
  # ceux qu'on choisit parmi les membres du projet, ou personne. Anti-clients
  # (ISC-144) : des membres du projet seulement, bornés au hub par construction.
  def self.notify_about(snapshot, todoset, actor, mode, user_ids)
    recipients =
      case mode.to_s
      when "none"     then []
      when "selected" then todoset.bucket.assignable_users.where(id: Array(user_ids).map(&:to_i))
      else todoset.subscriptions.map(&:user)
      end
    snapshot.notify!(kind: "hill_chart", actor: actor, recipients: recipients.to_a - [ actor ])
  end
  private_class_method :notify_about
end
