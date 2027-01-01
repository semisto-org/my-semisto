# T5 Réunions (ISC-813/814, #997) — une action relevée pendant (ou autour d')une
# réunion : « qui fait quoi », posée à la volée dans le panneau de la sidebar.
# Annexe hors-spine d'un ScheduleEntry, comme l'ODJ — mais SANS garde
# organisateurs : D2 ouvre création, édition, suppression et attribution à
# quiconque a accès à l'événement (la frontière d'accès reste la visibilité du
# recording, tenue par les contrôleurs web et API via `Recording.visible_to`).
#
# Trois états, exclusifs dans la lecture :
#   • ouverte — ni réglée, ni promue : le tri d'après-réunion la propose ;
#   • réglée en séance (`done_inline_at`) — faite pendant qu'on en parlait,
#     elle ne deviendra jamais un to-do ; dé-cochable (on se trompe de ligne) ;
#   • promue (`todo_recording_id`) — un VRAI Todo de la spine est né dans un
#     projet choisi (ISC-814/D14), et le lien est bidirectionnel : la ligne
#     pointe vers le to-do, le to-do raconte sa réunion d'origine dans ses
#     notes. Une action promue ne se re-promeut pas.
class MeetingAction < ApplicationRecord
  # ISC-1072 (#1170) — « aucune action qui crée des données sur le projet ».
  # Cette annexe hors-spine vit dans un projet comme le reste : elle passe donc
  # par la même garde, et un lecteur non membre s'y voit refuser au MODÈLE.
  include ProjectWriteGuarded

  # Les refus nommés — l'API les traduit (403/409/422), jamais un fourre-tout.
  class AlreadyPromoted < StandardError; end
  class ProjectOffLimits < StandardError; end
  class NoTodolist < StandardError; end
  # ISC-1055 (#1167) — ranger une tâche qui n'existe pas n'est pas un rangement.
  class NoTodo < StandardError; end
  # T6 (ISC-817) — les deux refus de la REPRISE.
  class NotPreviousEdition < StandardError; end
  class AlreadySettled < StandardError; end

  belongs_to :schedule_entry
  belongs_to :owner, class_name: "User", optional: true
  belongs_to :created_by, class_name: "User"
  belongs_to :todo_recording, class_name: "Recording", optional: true
  belongs_to :abandoned_by, class_name: "User", optional: true

  # T6 (ISC-817) — la PROVENANCE : l'action de l'édition précédente dont
  # celle-ci est la reprise. `nullify` et pas `destroy` : effacer l'édition
  # source ne doit pas emporter le travail qui reste à faire aujourd'hui.
  belongs_to :carried_from, class_name: "MeetingAction", optional: true
  has_many :carried_to, class_name: "MeetingAction", foreign_key: :carried_from_id, dependent: :nullify,
                        inverse_of: :carried_from

  validates :body, presence: true
  validate :admissible_holder

  # Michael (2026-11-11, 2027-01-01) — à la création, la tâche peut naître
  # DIRECTEMENT là où est son sujet : dans un projet ou une activité Academy
  # (ses tâches libres), ou dans une liste de « Tâches ». Attributs de passage, lus
  # une fois par `born_with_todo` : après la naissance, c'est la tâche elle-même
  # qui dit où elle vit.
  attribute :target_project_id, :integer
  attribute :target_list_id, :integer
  validate :admissible_target_project, on: :create, if: -> { target_project_id.present? }
  validate :admissible_target_list, on: :create, if: -> { target_list_id.present? }

  scope :ordered, -> { order(:position, :id) }

  # ── Live (D6, record-level) ────────────────────────────────────────────────
  # Toute mutation rejoue la LISTE ENTIÈRE chez tous les abonnés de la page —
  # même mécanique que l'ODJ (AgendaItem) : le HTML diffusé est rendu une fois
  # pour tous, hors requête, donc user-agnostique par construction. Déclaration
  # COMBINÉE, jamais trois macros sur le même symbole (piège mesuré en T2 :
  # elles se dédupliquent et seule la dernière survit).
  after_commit :broadcast_actions, on: [ :create, :update, :destroy ]

  # ── ISC-1053 (#1167) — UNE ACTION NAÎT TO-DO ───────────────────────────────
  # Renversement du 2026-09-09 : la promotion n'est plus un geste de tri
  # d'après-réunion, c'est la NAISSANCE. Dans la même transaction que l'action,
  # un vrai `Todo` de la spine est composé dans la liste de son sujet
  # (`ScheduleEntry#default_task_list!`), par le chemin EXISTANT (`Recording.compose!`, patron de
  # `promote!`). `promoted?` est donc vrai dès la première seconde.
  after_create :born_with_todo
  # ISC-1057 — le to-do SUIT son action : supprimer la ligne met sa tâche à la
  # corbeille du projet, d'où elle se restaure comme n'importe quel recording.
  after_destroy :move_todo_to_trash

  def done_inline? = done_inline_at.present?
  def promoted?    = todo_recording_id.present?
  # « Ouverte » AU SENS DU TRI d'après-réunion (T5) : ni réglée, ni promue —
  # c'est l'état qui mérite encore un geste PENDANT le tri. À ne pas confondre
  # avec `outstanding?` ci-dessous, qui répond à une autre question, trois mois
  # plus tard : « ce truc est-il fait ? ».
  def open? = !done_inline? && !promoted?

  # ── L'ÉTAT D'UNE ACTION, vu de la réunion SUIVANTE (T6, ISC-817) ────────────
  # SOLDÉE = réglée en séance, OU promue en to-do et ce to-do est TERMINÉ. Un
  # to-do promu mais jamais coché ne solde rien : c'est précisément la dette que
  # « La dernière fois » doit remonter, et la raison d'être de la tranche.
  # Posé au MODÈLE et pas dans la vue : l'écran, la modale de détail et l'API
  # comptent tous les trois, et deux comptes qui divergent valent moins que pas
  # de compte du tout.
  def todo_done? = promoted? && todo_recording&.recordable&.completed? || false
  def settled?     = done_inline? || todo_done?
  # ABANDONNÉE (Michael, 2026-12-24) = on a dit en réunion que personne ne la
  # ferait, ou sa tâche a été jetée. Ni faite, ni ouverte : elle sort des bilans.
  def abandoned?   = !settled? && (abandoned_at.present? || todo_recording&.status == "trashed")
  def outstanding? = !settled? && !abandoned?

  # L'état LISIBLE, en un mot — la clé i18n de la pastille de la modale de
  # détail. Quatre cas exclusifs, dans l'ordre où on les lit.
  def state
    return :done_inline if done_inline?
    return :todo_done if todo_done?
    return :abandoned if abandoned?
    return :todo_open if promoted?

    :outstanding
  end

  # Les scopes SQL correspondants — le même partage, en base, pour les lectures
  # qui ne veulent pas charger toute la liste. `done_inline_at IS NOT NULL OU
  # to-do terminé » : la seconde branche passe par une sous-requête sur les
  # recordings, jamais par une jointure mergée (leçon `meeting_siblings`).
  scope :settled, -> { where.not(done_inline_at: nil).or(where(todo_recording_id: completed_todo_recordings)) }
  scope :outstanding, -> { where.not(id: settled.select(:id)).where.not(id: dropped.select(:id)) }
  scope :dropped, lambda {
    where.not(abandoned_at: nil).or(where(todo_recording_id: Recording.where(recordable_type: "Todo", status: "trashed").select(:id)))
  }

  def self.completed_todo_recordings
    Recording.where(recordable_type: "Todo", recordable_id: Todo.where(completed: true).select(:id)).select(:id)
  end

  # « Réglé en séance » — idempotent dans les deux sens : re-cocher une ligne
  # déjà cochée ne rajeunit pas son horodatage (deux onglets, deux clics).
  def settle!   = update!(done_inline_at: done_inline_at || Time.current)
  def unsettle! = update!(done_inline_at: nil)

  # ── LE TRI d'ouverture de réunion (Michael, 2026-12-24) ─────────────────────
  # « Faite » : la tâche elle-même est terminée, pas seulement sa ligne, sinon
  # elle resterait à faire dans « Mes tâches ». Sans tâche née, la ligne suffit.
  def complete_task!(by:)
    raise AlreadySettled unless outstanding?

    todo = todo_recording&.recordable
    todo ? todo.complete!(by: by) : settle!
    touch
  end

  def reopen_task!
    todo = todo_recording&.recordable
    todo.reopen! if todo&.completed?
    unsettle!
    touch
  end

  # « Abandonnée » : personne ne la fera. Sa tâche part à la corbeille (elle s'en
  # restaure), la ligne garde qui l'a décidé et quand.
  def stopped!(by:)
    raise AlreadySettled unless outstanding?

    transaction do
      todo_recording&.trash!
      update!(abandoned_at: Time.current, abandoned_by: by)
    end
  end

  def take_back!
    transaction do
      todo_recording.restore! if todo_recording&.status == "trashed"
      update!(abandoned_at: nil, abandoned_by: nil)
    end
  end

  # ── Promotion en to-do (ISC-814, D14) ──────────────────────────────────────
  # LA porte de la promotion — écran, API et console passent toutes ici (règle
  # spine) : le projet cible est borné AU MODÈLE à ce que le PROMOTEUR peut
  # ouvrir (`Project.accessible_to`), jamais à la liste que l'écran a bien
  # voulu proposer. Le to-do né est un VRAI recordable de la spine : composé
  # dans une liste du projet, assigné, journalisé — indiscernable d'un to-do
  # saisi à la main, à ses notes d'origine près.
  #
  # `due_on` n'a AUCUN défaut : la modale l'envoie vide et il reste vide — une
  # échéance inventée serait un mensonge de calendrier (décision Michael).
  def promote!(by:, project_id: nil, todolist_recording_id: nil, assignee_id: nil, due_on: nil)
    raise AlreadyPromoted if promoted?

    list = admissible_target(by, project_id, todolist_recording_id)
    compose_todo!(list, by: by, assignee_id: assignee_id.presence || owner_id, due_on: due_on)
  end

  # ── ISC-1053 (#1167) — LA NAISSANCE ────────────────────────────────────────
  # Le to-do naît AVEC l'action, dans la liste choisie, sinon là où la réunion
  # range les siennes (`default_task_list!`). Aucun choix n'est imposé à cet
  # instant : on note, on range après (ISC-1055).
  #
  # ROBUSTE PAR DESSEIN : un projet sans outil To-dos ne fait pas échouer la
  # création de l'action — une réunion ne s'arrête pas parce qu'un projet est
  # mal outillé. La ligne porte alors le geste « En faire un to-do » d'hier, qui
  # rattrape. Le savepoint (`requires_new: true`) est ce qui permet de
  # RATTRAPER une erreur sans emporter la transaction de l'action avec elle :
  # en PostgreSQL, une erreur SQL non isolée avorte tout ce qui l'entoure.
  def born_with_todo
    return if promoted?

    self.class.transaction(requires_new: true) do
      list = target_list || (target_project ? target_project_loose_list : schedule_entry.default_task_list!(creator: created_by))
      compose_todo!(list, by: created_by, assignee_id: owner_id)
    end
  rescue NoTodolist, ProjectOffLimits, ActiveRecord::RecordInvalid => e
    # Rattrapé, mais jamais AVALÉ : le journal dit quelle réunion n'a pas pu
    # poser sa liste, sinon « pas de to-do » devient un mystère sans trace.
    Rails.logger.warn("[meeting_action #{id}] to-do non composé à la naissance : #{e.class} #{e.message}")
    nil
  end

  # ── ISC-1055 (#1167) — RANGER LA TÂCHE ─────────────────────────────────────
  # Le to-do EXISTE déjà (il est né avec l'action) : ce geste le DÉPLACE vers le
  # bon projet, pendant la réunion. Même résolution de cible que `promote!` —
  # `admissible_target`, donc la même borne au modèle : le projet d'arrivée est
  # borné à ce que le DÉPLACEUR peut ouvrir, jamais à ce que l'écran a proposé.
  #
  # `move_to_list!` porte déjà le déménagement de la spine : le bucket suit
  # TOUTE la descendance (sous-tâches, commentaires), et la tâche atterrit au
  # pied de la liste cible. Rien à réécrire ici — c'est le sens de « pas
  # d'architecture parallèle ».
  def reparent_todo!(by:, project_id: nil, todolist_recording_id: nil)
    raise NoTodo unless promoted?

    list = admissible_target(by, project_id, todolist_recording_id)
    if list.bucket.is_a?(Library) && todo_recording.bucket.is_a?(Project)
      # Michael, 2026-12-17 : « Ranger » dans les Tâches du collectif. Le même
      # chemin que « Déplacer vers Tâches » d'une liste de projet.
      todo_recording.move_to_hub_tasks!(list.bucket, actor: by, destination: list)
    else
      todo_recording.move_to_list!(list, actor: by, clamp_assignees: false)
      todo_recording.record_event!(actor: by, action: "moved")
    end
    # La ligne rejoue chez tout le monde : sa pilule « Projet · Liste » a changé.
    touch
    todo_recording
  end

  # ── ISC-1058 (#1167) — « il ne verra pas cette tâche » ──────────────────────
  # L'assignation n'est PAS bloquée quand l'assigné n'a pas accès au projet où
  # vit la tâche : on assigne quand même, et l'écran le DIT. C'est un signal,
  # pas une garde — l'assignation reste un fait, l'accès se règle à côté.
  #
  # Vrai aussi quand il n'y a rien à signaler (pas de to-do, pas d'assigné) :
  # « rien à dire » et « tout va bien » se lisent pareil à l'écran.
  def assignee_has_project_access? = todo_assignees_without_access.empty?

  # Les assignés RÉELS de la tâche née (pas le porteur pressenti de la ligne) —
  # c'est eux que l'avertissement nomme, ceux qui n'ont pas accès au projet.
  def todo_assignee = todo_assignees_without_access.first
  def todo_assignees_without_access
    project = todo_recording&.bucket
    return [] if project.nil?
    # « Tâches » (hors projet) s'ouvre à tous les membres actifs du hub.
    return assignees.reject { |person| LibraryAccess.can_see?(person, todo_recording) } if project.is_a?(Library)

    assignees.reject { |person| Project.accessible_to(person, project.hub).exists?(id: project.id) }
  end

  # ── Retour Michael (2026-10-13) — PLUSIEURS assignés ──────────────────────
  # Une action se confie à une OU PLUSIEURS personnes. Comme elle naît to-do
  # (ISC-1053), ses assignés sont ceux de SA tâche — le même fait, lu au même
  # endroit que la fiche to-do. Sans tâche (projet sans To-dos), il ne reste que
  # le porteur pressenti. `owner` reste tenu à jour sur le PREMIER assigné : le
  # bilan, « La dernière fois » et la projection le lisent depuis T5.
  def assignees
    return Array(owner) unless todo_recording

    todo_recording.recordable.assignees.by_name.to_a
  end

  def assignee_ids = assignees.map(&:id)

  # LA porte de l'assignation — écran et API. Même filtre que le porteur
  # (#876) : un humain du hub de l'événement, sinon il est ignoré. L'ordre
  # demandé est gardé, pour que le premier choisi devienne le porteur.
  # Sans tâche, une seule personne peut porter l'action : le premier choisi.
  def assign!(ids)
    wanted = Array(ids).reject(&:blank?).map(&:to_i).uniq
    admissible = schedule_entry.designatable_ids(wanted)
    retained = wanted.select { |id| admissible.include?(id) }
    transaction do
      todo_recording.recordable.assignee_ids = retained if todo_recording
      # `updated_at` force l'écriture — donc la diffusion — même quand le
      # porteur ne change pas et que seule la tâche a bougé.
      update!(owner_id: retained.first, updated_at: Time.current)
    end
  end

  # ── ISC-1056 (#1167) — LA DESCRIPTION, et le paragraphe qu'on ne perd pas ───
  #
  # `Todo` n'a pas de champ « description » (relevé dans `app/models/todo.rb`,
  # 2026-09-11) : le champ que la fiche tâche affiche s'appelle `notes`. C'est
  # donc lui qu'on édite — et c'est lui qui porte déjà le lien retour vers la
  # réunion (`origin_note`). Les deux cohabitent par une règle simple, tenue
  # ici et nulle part ailleurs : **le paragraphe d'origine reste en tête**, la
  # description humaine vit dessous. L'écran n'édite jamais le premier.
  #
  # Reconnu par son TEXTE (le préfixe de la clé i18n), et non par un attribut
  # HTML : ActionText assainit, et un `data-` posé à l'écriture ne survivrait
  # pas à la relecture.
  def todo_description_html
    body = todo_recording&.recordable&.notes&.body&.to_html.to_s
    without_origin(body)
  end

  # Ce qu'on écrit dans `notes` quand l'humain enregistre sa description : le
  # paragraphe d'origine, puis elle. Idempotent — repasser deux fois n'empile
  # pas deux paragraphes d'origine.
  def notes_with_origin(html)
    "#{origin_note}#{without_origin(html)}"
  end

  # ── ISC-1056 — LA MODALE DE DÉTAIL, ses trois écritures ────────────────────
  # Descendues du contrôleur de l'écran pour que l'API les emprunte telles
  # quelles (parité interface ↔ API) : la description, une sous-tâche, la coche
  # d'une sous-tâche. Les trois exigent la tâche née — sans elle, `NoTodo`, que
  # l'écran traduit en 422 nu et l'API en 422 `no_todo`. Les trois rejouent le
  # relevé chez tous les abonnés, comme avant.

  # La DESCRIPTION, écrite dans `Todo#notes` sous le paragraphe d'origine
  # (`notes_with_origin` le garde en tête).
  def write_todo_description!(html)
    todo = todo_recording&.recordable
    raise NoTodo if todo.nil?

    todo.update!(notes: notes_with_origin(html.to_s))
    self.class.broadcast(schedule_entry)
    todo
  end

  # Une SOUS-TÂCHE de la tâche née, composée par le chemin de la spine (comme
  # `SubtasksController`). Un titre vide ne compose rien et rend nil.
  def add_todo_subtask!(title, by:)
    parent = todo_recording
    raise NoTodo if parent.nil?

    the_title = title.to_s.squish
    return nil if the_title.blank?

    under = Recording.compose!(bucket: parent.bucket, creator: by, parent: parent,
                              recordable: Todo.new, title: the_title,
                              position: parent.children.where(recordable_type: "Todo").count)
    self.class.broadcast(schedule_entry)
    under
  end

  # La coche d'une sous-tâche — `Todo#complete!` / `reopen!`, les portes du
  # modèle (guetteurs #600 compris). Bornée aux ENFANTS de CETTE tâche : un id
  # forgé pointant ailleurs lève `RecordNotFound`.
  def toggle_todo_subtask!(subtask_recording_id, by:)
    parent = todo_recording
    raise NoTodo if parent.nil?

    under = parent.children.where(recordable_type: "Todo").find(subtask_recording_id).recordable
    under.completed? ? under.reopen! : under.complete!(by: by)
    self.class.broadcast(schedule_entry)
    under
  end

  # « À ranger » : née sans qu'on ait choisi sa liste (ou encore dans une liste
  # datée d'avant 2027). La liste d'une activité Academy est déjà la bonne.
  def to_file?
    list = todo_recording&.parent&.recordable
    return false unless list.is_a?(Todolist)
    return true if list.schedule_entry_id.present?
    return false unless list.loose

    bucket = todo_recording.bucket
    bucket.is_a?(Library) || (bucket == schedule_entry&.recording&.bucket && !bucket.academy?)
  end

  # « Projet · Liste » — où vit la tâche, en un coup d'œil. Nil sans tâche.
  def todo_location
    return nil unless todo_recording

    [ todo_place, todo_recording.parent&.title ].compact.join(" · ").presence
  end

  # Le projet de la tâche, ou « Tâches du collectif » quand elle vit hors projet.
  def todo_place
    bucket = todo_recording&.bucket
    bucket.is_a?(Library) ? I18n.t("meeting_actions.hub_tasks") : bucket&.name
  end

  # ── La REPRISE (ISC-817) ───────────────────────────────────────────────────
  # Le geste qui donne le sentiment de continuité : une action restée ouverte à
  # l'édition précédente redevient une ligne vivante de l'édition d'aujourd'hui,
  # même libellé, même porteur, et le fil de sa provenance intact.
  #
  # Deux gardes, AU MODÈLE comme le reste de la vague (l'écran, l'API et la
  # console passent toutes ici) :
  #   • on ne reprend QUE depuis une ÉDITION ANTÉRIEURE de la cible (toutes, et
  #     plus seulement la précédente : Michael, 2026-12-24), telle que
  #     CE LECTEUR la voit — un id d'action forgé, pris dans une réunion d'un
  #     projet fermé, ne franchit pas la porte (l'isolation ne se délègue pas à
  #     la liste que l'écran a bien voulu proposer, #876) ;
  #   • on ne reprend que ce qui est RESTÉ OUVERT — reprendre une action soldée
  #     serait rouvrir un dossier clos.
  #
  # IDEMPOTENT : reprendre deux fois la même action (deux onglets, un double
  # clic, un rejeu d'API) retourne LA reprise existante au lieu d'en empiler
  # une seconde — même parti pris que `settle!`.
  #
  # Le porteur ne voyage que s'il est encore un humain du hub de la cible :
  # quelqu'un qui a quitté l'équipe entre deux éditions laisse une action sans
  # porteur, pas une action impossible à créer.
  #
  # C'est la MÊME tâche qui continue (2026-12-24) : la reprise porte le to-do de
  # sa source au lieu d'en faire naître un second, sinon la personne voyait sa
  # tâche en double dans « Mes tâches » à chaque réunion. Elle reste dans sa liste ;
  # seule une tâche encore dans une liste datée d'avant 2027 rejoint celle de son sujet. `assignee_id` : la confier à quelqu'un d'autre au passage.
  def carry_forward!(to:, by:, assignee_id: nil)
    raise NotPreviousEdition unless to&.earlier_meetings(by)&.exists?(id: schedule_entry_id)
    raise AlreadySettled unless outstanding?

    existing = MeetingAction.find_by(schedule_entry_id: to.id, carried_from_id: id)
    return existing if existing

    wanted = assignee_id.present? ? [ assignee_id.to_i ] : [ owner_id, *assignee_ids ].compact.uniq
    people = wanted & to.designatable_ids(wanted)
    transaction do
      leave_dated_list!(to, by)
      resumption = MeetingAction.create!(
        schedule_entry: to, body: body, created_by: by, carried_from: self,
        owner_id: people.first,
        todo_recording: todo_recording,
        position: (MeetingAction.where(schedule_entry_id: to.id).maximum(:position) || -1) + 1
      )
      # Tous les assignés voyagent, pas seulement le porteur (2026-10-13).
      resumption.assign!(people) if resumption.assignee_ids.sort != people.sort
      resumption
    end
  end

  # « Est-elle déjà reprise dans CETTE édition ? » — la question que pose
  # chaque ligne d'« Encore ouvertes » pour choisir entre « Reprendre » et la
  # mention « Reprise ». Une seule requête pour toute la liste, côté appelant.
  def self.carried_source_ids(entry)
    where(schedule_entry_id: entry.id).where.not(carried_from_id: nil).pluck(:carried_from_id).to_set
  end

  # Les cibles OFFERTES par la modale, GROUPÉES PAR PROJET (ISC-1453) :
  # `[[projet, [listes]], …]`, projets par nom, listes dans l'ordre du todoset.
  # C'est la forme que le `<select>` à `<optgroup>` consomme — et donc celle que
  # `select-search` lit pour bâtir sa liste : un seul tri, celui-ci. Le même
  # scope que la garde de `promote!` : l'écran ne promet rien que le modèle
  # refuserait.
  def self.promotion_groups(user, hub)
    projects = Project.accessible_to(user, hub).active.where(is_template: false)
    Recording.active.where(recordable_type: "Todolist", bucket_type: "Project", bucket_id: projects.select(:id))
             .without_loose_todolist.includes(:bucket)
             .group_by(&:bucket)
             .sort_by { |project, _| project.name.to_s.downcase }
             .map { |project, lists| [ project, lists.sort_by { |l| [ l.position || 0, l.id ] } ] }
  end

  # Les projets proposés au formulaire d'ajout (2026-11-11) : la même offre que
  # « Mes tâches » (`Project.task_targets_for`), et la même borne que la garde.
  def self.target_projects(user, hub) = Project.task_targets_for(user, hub)

  # La même offre, À PLAT : chaque couple « Projet · Liste » en une paire
  # libellé/id — la forme d'avant le groupement, gardée pour qui n'a pas de
  # `<optgroup>` à remplir. Dérivée de `promotion_groups`, jamais recalculée :
  # deux listes qui ne se ressembleraient plus seraient un défaut à venir.
  # Michael, 2026-12-17 : les listes des « Tâches du collectif » (la section
  # hors projet, #415), offertes en tête de « Ranger » à qui en est membre
  # actif. Chaque liste avec son nombre de tâches ouvertes.
  def self.hub_todoset_for(user, hub)
    library = hub&.library
    library&.todoset_recording if library&.writable_by?(user)
  end

  def self.hub_task_lists(user, hub)
    todoset = hub_todoset_for(user, hub)
    return [] unless todoset

    lists = LibraryAccess.without_closed(todoset.children.active.where(recordable_type: "Todolist").without_loose_todolist, user).order(:position, :id).to_a
    open = Recording.active.where(recordable_type: "Todo", parent_id: lists.map(&:id))
                        .joins("INNER JOIN todos ON todos.id = recordings.recordable_id").where(todos: { completed: false })
                        .group(:parent_id).count
    lists.map { |l| [ l, open[l.id] || 0 ] }
  end

  def self.promotion_targets(user, hub)
    promotion_groups(user, hub).flat_map do |project, lists|
      lists.map { |l| [ "#{project.name} · #{l.title}", l.id ] }
    end
  end

  # ISC-1454 — les projets où une LISTE NEUVE peut naître depuis la modale :
  # ceux où ce promoteur peut ÉCRIRE (`Project.accessible_to` EST la frontière
  # d'écriture, cf. `Project#writable_by?`) ET qui ont l'outil To-dos installé
  # avec son todoset — sans lui, il n'y a rien où poser une liste. Un projet qui
  # n'a pas encore une seule liste y figure : c'est précisément pour lui que le
  # geste existe.
  def self.promotion_projects(user, hub)
    Project.accessible_to(user, hub).active.where(is_template: false)
           .where(id: Tool.where(kind: "todoset").where.not(root_recording_id: nil).select(:project_id))
           .sort_by { |p| p.name.to_s.downcase }
  end

  # ── ISC-1454 (CA du 2026-09-21) — CRÉER LA LISTE, PUIS Y RANGER ────────────
  # Michael : « on devrait aussi pouvoir créer une liste dans un projet depuis
  # cette modale ». Le geste est UN : la liste naît et la tâche y part dans la
  # même transaction — une liste vide orpheline d'un rangement refusé n'existe
  # jamais. La liste naît par le chemin de la spine (`Recording.compose!`, le
  # même que `TodolistsController#create` et que la liste de réunion), puis le
  # rangement passe par `reparent_todo!` — ou par `promote!` quand la tâche
  # n'est pas née (projet de réunion sans To-dos) — donc par `admissible_target`,
  # la seule définition de « ce projet t'est-il ouvert ? ».
  #
  # La garde vient AVANT la composition, au modèle : un projet où l'on ne peut
  # pas écrire est refusé `ProjectOffLimits`, un projet sans outil To-dos
  # `NoTodolist` — même si l'écran n'a jamais proposé ce projet (ISC-1455).
  def promote_into_new_list!(by:, project_id:, name:, assignee_id: nil, due_on: nil)
    title = name.to_s.squish
    raise ArgumentError, "une liste neuve porte un nom" if title.blank?

    project = projects_open_to(by).find_by(id: project_id)
    raise ProjectOffLimits if project.nil?
    todoset = project.tools.find_by(kind: "todoset")&.root_recording
    raise NoTodolist if todoset.nil?

    self.class.transaction do
      list = Recording.compose!(
        bucket: project, creator: by, parent: todoset, recordable: Todolist.new, title: title,
        position: (todoset.children.where(recordable_type: "Todolist").maximum(:position) || -1) + 1
      )
      if promoted?
        reparent_todo!(by: by, todolist_recording_id: list.id)
      else
        promote!(by: by, todolist_recording_id: list.id, assignee_id: assignee_id, due_on: due_on)
      end
    end
  end

  # Rejoue la liste du panneau chez tous les abonnés de la page — flux
  # [entry, :actions], cible unique quelle que soit la colonne qui l'affiche.
  def self.broadcast(schedule_entry)
    Turbo::StreamsChannel.broadcast_update_to(
      [ schedule_entry, :actions ],
      target: ActionView::RecordIdentifier.dom_id(schedule_entry, :meeting_actions_stream),
      partial: "schedule_entries/meeting_actions/stream",
      locals: { entry: schedule_entry }
    )
    # T10 (ISC-830) — le mur montre les actions posées : il suit le relevé.
    schedule_entry.broadcast_projection!
    # v2 — la section Tâches de la page React se relit chez tout le monde.
    schedule_entry.broadcast_meeting_live!
  end

  private

  # ISC-1055 — LA CIBLE RECEVABLE, partagée par `promote!` et `reparent_todo!`.
  # Extraite pour qu'il n'y ait qu'UNE définition de « ce projet t'est-il
  # ouvert ? » : deux copies auraient divergé le jour où l'une des deux bouge.
  def admissible_target(by, project_id, todolist_recording_id)
    resolve_list(projects_open_to(by), project_id, todolist_recording_id, by)
  end

  # Les projets où CE déplaceur peut ranger — la borne d'accès, écrite une
  # fois pour `admissible_target` et `promote_into_new_list!`. Sans hub (réunion
  # hors projet) ou sans acteur, rien n'est ouvert.
  def projects_open_to(by)
    hub = schedule_entry.recording&.bucket&.hub
    raise ProjectOffLimits if hub.nil? || by.nil?

    Project.accessible_to(by, hub).active.where(is_template: false)
  end

  # Le projet choisi au formulaire, relu dans l'offre de l'AUTEUR : un id forgé
  # vers un projet fermé ne correspond à rien (la garde, pas l'écran, borne).
  def target_project
    return nil if target_project_id.blank?

    hub = schedule_entry&.recording&.bucket&.hub
    return nil if hub.nil? || created_by.nil?

    @target_project ||= self.class.target_projects(created_by, hub).find_by(id: target_project_id)
  end

  def admissible_target_project
    errors.add(:base, I18n.t("meeting_actions.projet_refuse")) if target_project.nil?
  end

  # La liste choisie : une liste de « Tâches », relue dans l'offre de l'AUTEUR.
  def target_list
    return nil if target_list_id.blank?

    hub = schedule_entry&.recording&.bucket&.hub
    return nil if hub.nil? || created_by.nil?

    @target_list ||= self.class.hub_task_lists(created_by, hub).map(&:first).find { |l| l.id == target_list_id }
  end

  def admissible_target_list
    errors.add(:base, I18n.t("meeting_actions.liste_refusee")) if target_list.nil?
  end

  # Sans liste : les « Tâches libres » du projet (`loose_todolist!`, ISC-598),
  # là où « Mes tâches » pose aussi les siennes.
  def target_project_loose_list
    target_project.tools.enabled.find_by(kind: "todoset").root_recording.loose_todolist!(creator: created_by)
  end

  # LA composition du to-do — un seul endroit pour la naissance (ISC-1053) et
  # pour le rattrapage (`promote!`), sans quoi les deux chemins produiraient
  # deux tâches subtilement différentes.
  def compose_todo!(list, by:, assignee_id: nil, due_on: nil)
    recording = Recording.compose!(
      bucket: list.bucket, creator: by, parent: list,
      position: (list.children.where(recordable_type: "Todo").maximum(:position) || -1) + 1,
      recordable: Todo.new(due_on: due_on.presence),
      title: body.squish
    )
    todo = recording.recordable
    # L'assigné par défaut est le porteur pressenti — l'écran le pré-remplit,
    # le modèle re-filtre : humain du hub de l'événement, sinon rien (#876).
    assigned = schedule_entry.designatable_ids([ assignee_id ]).first if assignee_id.present?
    todo.assignee_ids = [ assigned ] if assigned
    # Le lien RETOUR : le to-do raconte d'où il vient, dans ses notes — le
    # champ que la fiche tâche affiche déjà, aucun sous-système nouveau.
    todo.update!(notes: origin_note)
    recording.record_event!(actor: by, action: "created")
    update!(todo_recording: recording)
    recording
  end

  # ISC-1057 — la tâche suit sa ligne à la corbeille. `trash!` et pas
  # `destroy` : elle se restaure depuis la corbeille du projet, comme tout.
  #
  # Une tâche reprise est portée par les lignes de plusieurs réunions : retirer
  # l'une d'elles ne jette pas la tâche que les autres suivent encore.
  def move_todo_to_trash
    return if todo_recording.nil? || MeetingAction.where(todo_recording_id: todo_recording_id).where.not(id: id).exists?

    todo_recording.trash!
  end

  def leave_dated_list!(following, by)
    list = todo_recording&.parent&.recordable
    return unless list.is_a?(Todolist) && list.schedule_entry_id.present?

    todo_recording.move_to_list!(following.default_task_list!(creator: by), actor: by, clamp_assignees: false)
  rescue NoTodolist
    nil # Nulle part où la mettre : elle reste où elle est.
  end

  # La liste d'arrivée. Deux chemins :
  #   • une liste EXPLICITE (le select de la modale) — recevable si elle vit
  #     dans un projet accessible, et si le project_id joint (API) est cohérent ;
  #   • un PROJET seul (API) — sa première liste, sinon la liste système du
  #     todoset (composée au premier jet), sinon refus `NoTodolist`.
  def resolve_list(accessible, project_id, todolist_recording_id, by)
    if todolist_recording_id.present?
      list = Recording.active.where(recordable_type: "Todolist", bucket_type: "Project", bucket_id: accessible.select(:id))
                      .find_by(id: todolist_recording_id)
      if list.nil? && project_id.blank?
        hub = schedule_entry.recording&.bucket&.hub
        list = self.class.hub_task_lists(by, hub).map(&:first).find { |l| l.id == todolist_recording_id.to_i }
      end
      raise ProjectOffLimits if list.nil?
      raise ProjectOffLimits if project_id.present? && list.bucket_id != project_id.to_i
      list
    else
      project = accessible.find_by(id: project_id)
      raise ProjectOffLimits if project.nil?
      # Une activité Academy n'a qu'une liste : la tâche n'est pas glissée dans un de ses groupes.
      (first_list_of(project) unless project.academy?) || loose_list_of(project, by)
    end
  end

  def first_list_of(project)
    todoset = project.tools.find_by(kind: "todoset")&.root_recording
    todoset&.children&.active&.where(recordable_type: "Todolist")
           &.without_loose_todolist&.order(:position, :id)&.first
  end

  def loose_list_of(project, by)
    todoset = project.tools.find_by(kind: "todoset")&.root_recording
    raise NoTodolist if todoset.nil?
    todoset.loose_todolist!(creator: by)
  end

  # La trace d'origine dans les notes du to-do : un lien vers la page de la
  # réunion, titre et date — de quoi retrouver le contexte trois mois plus tard.
  def origin_note
    recording = schedule_entry.recording
    path = Rails.application.routes.url_helpers.schedule_entry_path(recording)
    label = [ recording.title, schedule_entry.starts_at && I18n.l(schedule_entry.starts_at.to_date, format: :long) ]
              .compact.join(" · ")
    link = ActionController::Base.helpers.link_to(label, path)
    "<p>#{I18n.t('meeting_actions.todo_origin', link: link)}</p>"
  end

  # Retire le paragraphe d'origine s'il ouvre le fragment — sinon rend le
  # fragment tel quel. Nokogiri et pas une expression régulière : un `<p>` qui
  # contient un lien se découpe mal à la main.
  def without_origin(html)
    fragment = html.to_s.strip
    return "" if fragment.blank?

    frag = Nokogiri::HTML::DocumentFragment.parse(fragment)
    first = frag.children.find(&:element?)
    first.remove if first&.name == "p" && first.text.strip.start_with?(origin_marker)
    frag.to_html.strip
  end

  # Le début invariant de « Relevée en réunion : … » — la partie de la phrase
  # qui précède le lien, donc ce qui ne change pas d'une réunion à l'autre.
  def origin_marker
    I18n.t("meeting_actions.todo_origin", link: "\u0000").split("\u0000").first.to_s.strip
  end

  # #876, même porte que l'ODJ : le porteur pressenti est un HUMAIN DU HUB de
  # l'événement — un id forgé d'un autre hub, ou Nova, est refusé au modèle.
  def admissible_holder
    return if owner_id.blank?
    errors.add(:owner, :invalid) unless schedule_entry&.designatable_ids([ owner_id ])&.include?(owner_id)
  end

  def broadcast_actions
    self.class.broadcast(schedule_entry)
  end

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  def project_write_guard = schedule_entry&.bucket
end
