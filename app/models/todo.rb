class Todo < ApplicationRecord
  include Recordable
  # #601 — « Répéter » (Basecamp art. 1077). La palette, les rôles et les
  # libellés sont ceux du calendrier : un seul vocabulaire dans l'app.
  include Recurring

  has_rich_text :notes # détails / pièces jointes (page tâche, design « Projet et homepage »)

  # ISC-611 — mentionner quelqu'un dans les NOTES notifie, comme dans un
  # commentaire (art. 1086 : « They'll be notified when you mention them »).
  # Posé au MODÈLE et non aux contrôleurs : les notes s'écrivent par trois
  # portes au moins (création #598, édition inline T-d, page tâche) plus la
  # spine API — même raison que `completion_watcher_ids=`. `after_save_commit`
  # et non `after_save` : le diff relit `notes` APRÈS que l'autosave ActionText
  # l'a écrit.
  # #786 — le scan est désormais partagé (BodyMentions) : messages, cartes et
  # documents citaient dans le vide pendant que la note de to-do, elle, notifiait.
  include BodyMentions
  mentions_in :notes

  belongs_to :completer, class_name: "User", optional: true
  has_many :todo_assignments, dependent: :destroy
  has_many :assignees, through: :todo_assignments, source: :user
  # #600 — « Quand c'est fait » : les personnes à prévenir à l'ACHÈVEMENT, et à
  # rien d'autre (cf. `TodoCompletionWatcher` pour le choix contre `Subscription`).
  has_many :todo_completion_watchers, dependent: :destroy
  has_many :completion_watchers, through: :todo_completion_watchers, source: :user

  # #601 — la SÉRIE (🔄) porte le planning ; chaque occurrence (🗓️) est une
  # tâche ordinaire qui pointe sur elle. `dependent: :nullify` et non `destroy` :
  # une occurrence accomplie garde son existence propre même si la série meurt —
  # c'est du travail réellement fait, pas une projection.
  belongs_to :series_parent, class_name: "Todo", foreign_key: :series_id, optional: true
  has_many :series_instances, class_name: "Todo", foreign_key: :series_id, dependent: :nullify

  scope :open, -> { where(completed: false) }

  # v2 — une tâche née d'une réunion (ou l'une de ses sous-tâches) cochée ou
  # décochée : la section Tâches de la page réunion se relit chez tous ceux
  # qui l'ont ouverte (`ScheduleEntry#broadcast_meeting_live!`).
  after_update_commit :signal_meeting_page, if: :saved_change_to_completed?

  # Une échéance est UNE date (Michael, 2026-10-27 : « je ne comprends pas ce
  # principe de plage de dates. Une échéance c'est une date fixe. »). La plage
  # start+due de l'it. 3 est retirée : `starts_on` reste en base le temps que
  # les anciennes tâches soient réenregistrées, mais plus rien ne le lit ni ne
  # l'écrit, et toute sauvegarde l'efface. Posé au MODÈLE pour que l'écran,
  # l'API et Nova tombent sur la même règle.
  before_save { self.starts_on = nil }

  # #600 — bornage à qui PEUT VOIR le projet, posé au modèle et non au
  # formulaire : une personne sans accès recevrait la notification d'une tâche
  # qu'elle ne peut pas ouvrir. Sur invitation, les membres ; ouvert à tout le
  # hub, tout le hub (`Project#assignable_users`, 2026-10-31). Un POST forgé et
  # la spine API tombent sur la même règle — même raison que `complete!`.
  def completion_watcher_ids=(ids)
    membres = recording&.bucket&.assignable_users&.ids || []
    super(Array(ids).reject(&:blank?).map(&:to_i).uniq & membres)
  end

  def complete!(by:)
    update!(completed: true, completed_at: Time.current, completer: by)
    recording&.record_event!(actor: by, action: "completed")
    notify_parent_subscribers_of_completion(by)
    notify_completion_watchers(by)
  end

  def reopen!
    update!(completed: false, completed_at: nil, completer: nil)
  end

  private

  # ISC-133 — la complétion d'une SOUS-TÂCHE prévient les abonnés de la carte qui
  # la porte. Posé au modèle et non au contrôleur : la complétion passe par ici
  # quel que soit le chemin (fiche carte, fiche to-do, API).
  #
  # Une to-do de premier niveau ne déclenche rien : ses notifications propres sont
  # un autre chemin, hors du périmètre d'ISC-133.
  def notify_parent_subscribers_of_completion(actor)
    parent = recording&.parent
    return unless parent&.recordable_type == "Card"

    parent.notify!(kind: "subtask_completed", actor: actor,
                   recipients: parent.subscriptions.map(&:user) - [ actor ])
  end

  # #600 — « Quand c'est fait → prévenir ces personnes ». Posé au MODÈLE (comme
  # ISC-133) pour que l'écran, la spine API et un futur job passent par le même
  # entonnoir : `complete!` est le seul chemin de l'achèvement.
  #
  # Décision Michael du 2026-08-04 : on prévient à CHAQUE achèvement — rouvrir
  # puis re-cocher, c'est un second événement réel, il se dit. `reopen!`, lui,
  # ne notifie rien et n'annule rien.
  #
  # ISC-44 — on CONSOMME `Recording#notify!` : mutes, Shhh et préférences
  # (#108/#132) s'y appliquent déjà. L'acteur est retiré des destinataires ; le
  # `uniq` du moteur garantit une seule notification par personne et par salve.
  def notify_completion_watchers(actor)
    return if recording.nil?

    recipients = completion_watchers.to_a - [ actor ]
    return if recipients.empty?

    recording.notify!(kind: "todo_completed", actor: actor, recipients: recipients)
  end


  def signal_meeting_page
    ids = [ recording&.id, recording&.parent_id ].compact
    return if ids.empty?

    MeetingAction.where(todo_recording_id: ids).includes(:schedule_entry).map(&:schedule_entry).uniq.each(&:broadcast_meeting_live!)
  end
end
