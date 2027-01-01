class Recording < ApplicationRecord
  include AccentInsensitive
  # ISC-1072 (#1170) — la spine refuse toute écriture sur un projet qu'on ne fait
  # que lire. Ici plutôt que dans quinze contrôleurs : c'est le point que
  # TOUTE création, édition, mise à la corbeille ou restauration traverse.
  include ProjectWriteGuarded
  # Registry of delegated content types — grows as tools are added.
  # The private API and CI completeness gate iterate over this list.
  RECORDABLE_TYPES = %w[
    MessageBoard Message Comment
    Todoset Todolist TodoGroup Todo
    CardTable CardColumn Card
    Vault Document Upload CloudLink
    Schedule ScheduleEntry SessionFeedback
    Questionnaire Question Answer
    RetrospectiveBoard Retrospective RetroNote
    Campfire
    Inbox InboxForward
    ParticipantList ParticipantCategory TrainingPack Participant
    TrainingDocument
    Palette PaletteItem
    Concept Patch PatchItem CanvasFeature PlantMarker PhaseTransition Annotation DesignVersion SketchLayer
    PlanPublication
    WorksitePhotoLink
    SiteAnalysis MethodologyItem Interview ObservationNote SoilSample
    Quote QuoteLine
    PlantRecord Intervention FollowUpVisit
    Timesheet
    Contact
    HillChartSnapshot
    PlaybookChapter PlaybookPage
  ].freeze

  STATUSES = %w[active archived trashed].freeze

  # #1062 (ISC-960) — au-delà de dix, un raccourci n'est plus un raccourci. Même
  # plafond que l'épingle des messages (`Message::PIN_CAP`), et pour la même
  # raison ; les deux gestes restent distincts (l'épingle range un message en
  # tête de SON tableau, la mise en avant hisse N'IMPORTE QUEL élément sur la
  # page du PROJET).
  SPOTLIGHT_CAP = 10

  # 7b.4-V1.x T1 — recordables dont il n'existe qu'un exemplaire ACTIF par projet.
  SINGLETON_PER_PROJECT = %w[SiteAnalysis Interview].freeze

  # Invariants de spine dont l'API expose le code TEL QUEL (au lieu du `invalid`
  # générique) : le client doit pouvoir distinguer « déjà inscrit » d'une saisie
  # invalide sans lire un message français. Registre explicite — ajouter un type
  # d'erreur ici est le geste qui le rend public.
  ERROR_CODES = %i[participant_already_registered card_column_system_kind_taken].freeze

  # Seau : Project (outil d'un projet) OU Library (Bibliothèque du collectif).
  # Un document de la Bibliothèque n'appartient à aucun projet.
  belongs_to :bucket, polymorphic: true

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  # Sur un DÉPLACEMENT, les deux côtés comptent : sortir un élément d'un projet
  # qu'on ne fait que lire est une écriture sur CE projet, même si la cible nous
  # est ouverte. On rend donc le côté le plus fermé des deux.
  def project_write_guard
    # Library buckets use the same write guard via Library#writable_by?.
    return bucket unless persisted? && bucket_id_changed? && bucket_id_was

    former =
      if bucket_type_was == "Library"
        Library.find_by(id: bucket_id_was)
      else
        Project.find_by(id: bucket_id_was)
      end
    actor = Current.user
    return former if former && actor && !ProjectWriteGuarded.writable?(former, actor)

    bucket
  end
  scope_regime :hub, via: :bucket # ISC-204 — hub résolu via bucket.hub (racine de spine)
  belongs_to :creator, class_name: "User"
  # #1062 (ISC-960) — qui a hissé cet élément sur la page du projet. Le geste est
  # COLLECTIF : la colonne ne dit pas « à qui c'est utile » (ça, c'est le
  # marque-page), elle dit qui l'a décidé pour tout le monde.
  belongs_to :spotlighted_by, class_name: "User", optional: true
  belongs_to :parent, class_name: "Recording", optional: true
  has_many :children, class_name: "Recording", foreign_key: :parent_id, dependent: :destroy

  delegated_type :recordable, types: RECORDABLE_TYPES, dependent: :destroy

  # Pourquoi la purge de la corbeille ne prendra PAS cet élément, en clair, ou nil
  # s'il partira. Une seule règle pour `TrashPurgeJob` et les écrans de corbeille.
  # Une liste d'inscriptions ou un calendrier jeté emporterait ses enfants par
  # cascade : il est donc gardé dès que l'un d'eux l'est.
  def purge_kept_reason
    case recordable
    when nil then nil
    when Contact
      I18n.t("ui.hub_trash_contact_kept", count: recordable.participants.count) unless recordable.purgeable?
    when Participant then I18n.t("ui.trash_registration_kept") unless recordable.purgeable?
    when ScheduleEntry then I18n.t("ui.trash_session_kept") unless recordable.purgeable?
    when ParticipantList then I18n.t("ui.trash_registration_list_kept") if child_with_history?(Participant)
    when Schedule then I18n.t("ui.trash_calendar_kept") if child_with_history?(ScheduleEntry)
    else I18n.t("ui.trash_kept") if recordable.respond_to?(:purgeable?) && !recordable.purgeable?
    end
  end

  def child_with_history?(type)
    children.where(recordable_type: type.name, recordable_id: type.with_history.select(:id)).exists?
  end
  private :child_with_history?

  has_many :boosts, as: :boostable, dependent: :destroy
  has_many :subscriptions, as: :subscribable, dependent: :destroy
  has_many :mentions, as: :mentionable, dependent: :destroy
  has_many :events, as: :target, dependent: :destroy
  has_many :bookmarks, as: :bookmarkable, dependent: :destroy
  # « Up Next » : la liste d'une personne ne doit pas garder un enregistrement supprimé.
  has_many :up_next_items, dependent: :destroy
  # Purge 30 j (TrashPurgeJob) — ces deux FK n'étaient couvertes par AUCUN
  # dependent : rien ne détruisait un Recording avant la purge (l'API destroy
  # fait trash!). Sans elles, le premier recording notifié crashe la purge.
  has_many :notifications, dependent: :destroy
  has_many :folder_expansions, dependent: :destroy # #569 — dossiers ouverts (par lecteur)
  has_many :reads, dependent: :destroy
  has_many :column_collapses, dependent: :destroy
  # #1004 — les six FK vers `recordings` qui ne déclaraient RIEN. Même famille de
  # défaut que `notifications` juste au-dessus, et même raison de
  # l'avoir manqué : le geste courant est `trash!`, pas `destroy`. La FK ne mord
  # donc qu'aux chemins rares — purge de corbeille, suppression d'un hub, purge
  # d'objets de test, droit à l'effacement. `test/models/recording_dependencies_test.rb`
  # énumère désormais TOUTES les FK vers `recordings` : ajouter une table qui
  # pointe la spine sans politique de suppression fait rougir la suite.
  #
  # `delete_all` et non `destroy` pour les quatre annexes ci-dessous : aucune n'a
  # de callback, d'`has_many`, ni de FK entrante (vérifié table par table) — les
  # instancier une à une pour n'exécuter aucun callback coûterait N SELECT + N
  # DELETE là où un seul DELETE suffit. Une visite de lecture, un opt-out, une
  # sélection d'interrogés et un Message-ID de fil n'ont aucune vie propre.
  has_many :recording_visits, dependent: :delete_all # #822 — trace « j'ai ouvert ça » (⌘J)
  has_many :checkin_optouts, foreign_key: :question_recording_id,
           inverse_of: :question_recording, dependent: :delete_all
  has_many :question_participants, foreign_key: :question_recording_id,
           inverse_of: :question_recording, dependent: :delete_all
  has_many :forward_message_ids, dependent: :delete_all # #818 — Message-ID du fil
  # Restriction de dossier Bibliothèque : annexe sans vie propre, part avec le dossier.
  has_many :vault_group_grants, dependent: :delete_all
  # Les brouillons, eux, sont `nullify` et NON `delete_all` : un brouillon porte
  # du texte écrit par quelqu'un (corps ActionText + pièces jointes), et détruire
  # un tableau de messages ne doit pas emporter ce que les gens y écrivaient.
  # L'état « sans destination » est déjà un état de première classe du modèle
  # (`Draft#homeless?`), et `ScheduledDraftPublishJob` désarme proprement une
  # programmation devenue orpheline au lieu de planter.
  has_many :message_board_drafts, class_name: "Draft", foreign_key: :message_board_recording_id,
           inverse_of: :message_board_recording, dependent: :nullify
  has_many :vault_drafts, class_name: "Draft", foreign_key: :vault_recording_id,
           inverse_of: :vault_recording, dependent: :nullify
  # ISC-931 (#1051) — les rattachements de photo dont CE recording est le SUJET.
  # `destroy` et non `delete_all` : un rattachement est lui-même un recordable de
  # la spine, il a donc son propre `Recording` à emporter (et ses commentaires
  # avec). La sonde de `recording_dependencies_test` exige qu'une FK vers
  # `recordings` déclare sa politique — celle-ci la déclare ici.
  has_many :inbound_photo_links, class_name: "WorksitePhotoLink",
           foreign_key: :subject_recording_id, inverse_of: :subject_recording, dependent: :destroy
  has_many :outgoing_references, class_name: "RecordingReference", foreign_key: :source_recording_id, dependent: :destroy
  has_many :incoming_references, class_name: "RecordingReference", foreign_key: :target_recording_id, dependent: :destroy
  has_many :referencing_recordings, through: :incoming_references, source: :source_recording
  # ISC-16/156 — shareable read-only public link (Basecamp art. 1098). At most one per recording.
  has_one :public_link, dependent: :destroy
  # #825 — l'INSTANCE d'outil dont ce recording est la racine. C'est elle qui
  # porte les réglages par instance (`Tool#settings`) : un écran d'outil a
  # besoin de les lire, et il n'avait aucun chemin pour remonter jusqu'à son
  # `Tool`. Pas de `dependent:` — le cycle de vie d'un outil ne change pas ici.
  has_one :tool_instance, class_name: "Tool", foreign_key: :root_recording_id, inverse_of: :root_recording

  validates :status, inclusion: { in: STATUSES }

  # #1177 — UN RECORDING NE DEVIENT JAMAIS SON PROPRE DESCENDANT.
  #
  # Ranger un dossier dans un de ses propres sous-dossiers détache la branche de
  # l'arbre : plus aucune racine n'y mène, donc plus aucun écran ne la montre, et
  # la corbeille elle-même ne la retrouve pas. `bulk_move` ne refusait que le cas
  # dégénéré `recording == target` ; « ranger A dans A/B » passait.
  #
  # La garde vit ICI et non dans l'écran qui n'offre pas la cible : masquer une
  # destination n'est pas une frontière — une requête forgée passe à côté d'un
  # écran, jamais d'une validation. Elle vaut donc pour TOUS les chemins
  # d'écriture (web, API, lot, glisser), écrite une fois.
  #
  # Le coût : on remonte la chaîne des parents depuis la destination, donc autant
  # de requêtes minuscules que l'arbre a d'étages (3 à 5 ici), et seulement quand
  # le parent CHANGE. La remontée est bornée par les nœuds déjà vus, pour qu'un
  # cycle hérité en base ne fasse pas tourner la boucle indéfiniment.
  validate :parent_is_not_self_or_descendant, if: -> { parent_id.present? && parent_id_changed? }

  # Card-column restriction matrix enforced at the model layer (Basecamp art. 1063).
  # The web controller returns 403 first, but the polymorphic API write path shares this
  # spine — so the matrix must reject here too (Reference/Basecamp §3.8: "the model must reject them too").
  validate :card_column_matrix_locks
  # 1100 §4.7 — un commentaire-RÉPONSE (kind "reply") n'existe que sous un
  # forward qui connaît son expéditeur : c'est lui le destinataire, toujours
  # dérivé du parent, jamais du client. Posé sur la SPINE (pas au contrôleur) :
  # l'API polymorphe partage ce chemin d'écriture.
  validate :reply_comment_under_forward, on: :create, if: -> { recordable_type == "Comment" && recordable&.kind == "reply" }
  # #818 — un commentaire ENTRANT n'existe que sous un e-mail transféré : c'est
  # la réponse d'un correspondant à ce fil-là. Même raison qu'au-dessus de poser
  # la garde ici et non au contrôleur — l'API polymorphe partage ce chemin
  # d'écriture, et l'entrant n'a de sens nulle part ailleurs.
  validate :inbound_comment_under_forward, on: :create, if: -> { recordable_type == "Comment" && recordable&.kind == "inbound" }
  # ISC-26 — un marqueur de plan ne pointe qu'un item de la palette de SON
  # projet : l'id vient du client (web ET API), la spine le borne.
  validate :marker_item_in_project, on: :create, if: -> { recordable_type == "PlantMarker" && recordable&.palette_item_id }
  # 7b.4-V1 — une ligne de composition ne pointe qu'un item de la palette de SON
  # projet, et un item n'apparaît qu'une fois par patch. Sur la SPINE : l'API
  # polymorphe compose par le même chemin que le canvas.
  validate :patch_item_in_project, on: :create, if: -> { recordable_type == "PatchItem" && recordable&.palette_item_id }
  validate :patch_item_unique_in_patch, on: :create, if: -> { recordable_type == "PatchItem" && recordable&.palette_item_id }
  # #704 — une personne ne s'inscrit qu'UNE fois à une liste de participants.
  # Sur la SPINE, parce que `participants` ne porte AUCUNE référence à la liste :
  # le lien participant → liste passe par `parent_id`, connu ici et nulle part
  # ailleurs. Un index unique en base n'est donc pas applicable tel quel, et une
  # garde posée sur le seul formulaire public serait contournée par l'API et par
  # l'encodage manuel — les trois chemins composent par ici.
  validate :participant_unique_in_list, on: :create, if: -> { recordable_type == "Participant" && recordable&.contact_id }
  # 7b.4-V1.x T1 — l'amont : « une par projet » pour l'analyse de site et
  # l'entrevue, « une par nœud » pour la méthodologie. Sur la SPINE parce que le
  # lien à son projet EST le `bucket_id` du Recording : aucun index unique en
  # base n'est applicable, et l'API polymorphe compose par le même chemin.
  validate :singleton_in_project, on: :create, if: -> { SINGLETON_PER_PROJECT.include?(recordable_type) }
  validate :methodology_item_unique_node, on: :create, if: -> { recordable_type == "MethodologyItem" }
  # 7b.4-V1 T7c (D9) — une version fige UNE scène : elle n'existe que sous son
  # `Concept`. La timeline de l'éditeur les lit par le parent ; composée sans
  # parent (ce que l'API polymorphe permet), une version EXISTE — elle occupe la
  # corbeille, la recherche et l'activité — mais aucun écran ne la montre et on
  # ne peut plus la restaurer. Sur la spine, parce que le lien version → scène
  # EST le `parent_id`, connu ici et nulle part ailleurs.
  validate :version_under_concept, on: :create, if: -> { recordable_type == "DesignVersion" }
  # ISC-1385 (#1326) — la carte publique d'un plan vit sous la MÊME scène, et
  # pour la même raison : c'est le `parent_id` qui la rattache au plan qu'elle
  # publie, et rien d'autre. Composée sans parent par l'API polymorphe, elle
  # servirait une URL publique que l'éditeur ne saurait ni montrer ni retirer.
  validate :publication_under_concept, on: :create, if: -> { recordable_type == "PlanPublication" }
  # ISC-931 (#1051) — LES TROIS RÈGLES DU RATTACHEMENT D'UNE PHOTO, SUR LA SPINE.
  #
  # Ici et pas au contrôleur, pour la raison habituelle du projet : ce geste a
  # deux portes (le `POST` de la visionneuse et `POST /api/v1/recordings`), et
  # une garde écrite à l'écran est une garde que l'API contourne. Les trois
  # ensemble disent ce qu'EST un rattachement valide — une photo, un sujet
  # rattachable, et le même projet des deux côtés.
  validate :photo_link_subject_is_attachable, on: :create, if: -> { recordable_type == "WorksitePhotoLink" }
  validate :photo_link_subject_in_project, on: :create, if: -> { recordable_type == "WorksitePhotoLink" }
  validate :photo_link_unique_on_subject, on: :create, if: -> { recordable_type == "WorksitePhotoLink" }

  # ── #1062 (ISC-960) — MIS EN AVANT : les quatre règles, sur la SPINE ────────
  #
  # Elles vivent ICI et non au contrôleur parce que ce geste a DEUX portes — le
  # ··· de l'écran et `POST /api/v1/recordings/:id/spotlight` — plus un `PATCH`
  # forgé. Une garde écrite dans la vue est une garde que l'API contourne : ce
  # projet l'a déjà payé deux fois (#731, #771), et le relevé du pin de message
  # (« cap au modèle, l'UI peut mentir, pas la validation ») dit la même chose.
  validate :spotlight_cap_per_project, if: :spotlight_being_raised?
  validate :spotlight_target_is_deep_linked, if: :spotlight_being_raised?
  validate :spotlight_actor_is_project_member, if: :spotlight_being_raised?
  validate :spotlight_target_is_active, if: :spotlight_being_raised?
  # Archiver ou jeter RETIRE la mise en avant. Posé sur `before_save` et non dans
  # `archive!` / `trash!` : les enfants emportés en bloc (`archive_with_children!`,
  # `trash_with_children!`) passent par un `update!` direct, la purge et l'API
  # aussi. Un seul point de passage — le changement de statut — les couvre tous.
  before_save :drop_spotlight_unless_active

  # 7b.4-V1 T5 (D2) — la phase COURANTE d'un design suit sa dernière transition
  # PAR CONSTRUCTION : web, API polymorphe et import composent par ici, la
  # dénormalisation ne peut pas diverger de l'historique.
  after_create :sync_design_phase, if: -> { recordable_type == "PhaseTransition" }

  scope :active, -> { where(status: "active") }
  # Hub via Project OU Library — pas de joins(:bucket) (seau polymorphe).
  scope :in_hub, ->(hub) {
    where(bucket_type: "Project", bucket_id: Project.where(hub_id: hub).select(:id))
      .or(where(bucket_type: "Library", bucket_id: Library.where(hub_id: hub).select(:id)))
  }
  scope :in_projects, -> { where(bucket_type: "Project") }
  scope :in_libraries, -> { where(bucket_type: "Library") }
  # #893 — tout ce qui n'est pas posé dans un projet de démonstration. Les
  # agrégats métier bâtis sur la spine (heures pointées, présences) passent par
  # ici ; les écrans de consultation, non. Les lignes de Bibliothèque passent.
  scope :outside_demo, -> {
    where(bucket_type: "Library")
      .or(where(bucket_type: "Project").where.not(bucket_id: Project.demos.select(:id)))
  }
  # #995 — le point de passage UNIQUE des listes de séances : tout ce qui n'est
  # pas posé dans une activité Academy annulée. Une séance annulée ne se voit
  # plus (widget, Planning, calendrier du hub, iCal, « Mes événements ») et ne
  # déclenche plus d'envoi (rappels de séance, d'organisation, cycle de vie).
  # La seule surface qui les garde est la fiche de l'activité elle-même : on
  # doit pouvoir consulter ce qui a été annulé. Filtrer, jamais supprimer —
  # repasser l'activité en `confirmed` fait tout réapparaître.
  scope :not_in_cancelled_activity, -> {
    where(bucket_type: "Library")
      .or(where(bucket_type: "Project").where.not(bucket_id: Project.academy_cancelled.select(:id)))
  }

  # ISC-1038 (#1161) — le point de passage UNIQUE du SILENCE d'un événement
  # annulé. Même mécanique que `not_in_cancelled_activity` (une définition SQL,
  # un seul point de passage, jamais un `where` recopié) mais une règle
  # INVERSE côté écran : un événement annulé ne disparaît de rien — il reste
  # visible, barré, et ce sont les ENVOIS qui se taisent (rappels de séance,
  # rappels d'organisation, appel à sujets, e-mails de cycle de vie Academy).
  #
  # Le filtre ne mord que sur les `ScheduleEntry` : les autres recordables
  # traversent intacts, ce qui rend le scope composable partout, y compris sur
  # une relation qui mêle les types.
  scope :without_cancelled_events, lambda {
    where("recordings.recordable_type <> ? OR recordings.recordable_id NOT IN " \
          "(SELECT id FROM schedule_entries WHERE cancelled_at IS NOT NULL)", "ScheduleEntry")
  }

  # 2026-11-02 (Michael) — le point de passage UNIQUE de « une série récurrente
  # se lit par ses OCCURRENCES ». La règle (🔄, `recurrence_role = 'series'`)
  # porte la même date que sa première occurrence (🗓️) : toute liste datée qui
  # la laisse passer montre ce premier jour en double (« Les midis Terranova »
  # deux fois le lundi 2 novembre, dans le panneau « Mes événements » de la My
  # Bar et derrière le bouton « Rejoindre », qui menait à la règle).
  #
  # Même mécanique que `without_cancelled_events` : ne mord que sur les
  # `ScheduleEntry`, les autres recordables traversent intacts. Seul le flux
  # iCal veut la règle (avec sa RRULE) au lieu des occurrences.
  scope :without_series_rules, lambda {
    where("recordings.recordable_type <> ? OR recordings.recordable_id NOT IN " \
          "(SELECT id FROM schedule_entries WHERE recurrence_role = 'series')", "ScheduleEntry")
  }

  # ── Everything (ISC-46, Basecamp art. 1162) ────────────────────────────
  # Reverse-chronological feed over the spine. Newest first, so the aggregated
  # cross-project "Everything" view reads top-down like an activity stream.
  scope :reverse_chronological, -> { order(created_at: :desc, id: :desc) }

  # Restrict to one tool (a single recordable type, or a list of them). A facet
  # over the one spine index, never a per-tool table.
  scope :of_tool, ->(types) { where(recordable_type: Array(types)) }

  # ── Déplacement entre projets (ISC-160/172, Basecamp art. 1133) ────────
  #
  # La racine d'un recording est l'OUTIL qui l'héberge : un message vit sous un
  # message board, un document sous un coffre, un événement sous un calendrier.
  # Cette table dit quel `Tool#kind` correspond à chaque racine — c'est elle qui
  # permet de déplacer « au même endroit » dans le projet cible.
  #
  # Sans elle, `RecordingsController#move` rangeait TOUT sous le message board du
  # projet cible : un document déplacé disparaissait de Docs & Fichiers. Le geste
  # n'étant offert que sur les messages, le défaut dormait — il se serait réveillé
  # au premier écran qui l'aurait proposé.
  TOOL_KIND_BY_ROOT = {
    "MessageBoard" => "message_board", "Todoset" => "todoset", "Vault" => "vault",
    "CardTable" => "card_table", "Campfire" => "campfire", "Questionnaire" => "questionnaire",
    "Schedule" => "schedule", "Inbox" => "inbox", "ParticipantList" => "participant_list",
    "Palette" => "palette", "Concept" => "plan", # D15 — la racine de l'outil `plan` est une scène Concept
    "RetrospectiveBoard" => "retrospective"
  }.freeze

  # ── Les GROUPES de tâches (#649) ───────────────────────────────────────
  #
  # Un groupe s'intercale entre la LISTE et ses TÂCHES : Todoset > Todolist >
  # TodoGroup? > Todo. Deux questions cessent alors d'avoir une réponse évidente,
  # et les deux se posaient partout en dur :
  #
  #   1. « les tâches de cette liste » — `list.children.where(type: "Todo")` ne
  #      voyait plus que les non groupées ;
  #   2. « le todoset au-dessus de cette tâche » — `parent.parent` désignait la
  #      LISTE dès qu'un groupe s'intercalait, d'où des `todoset_path(liste)`.
  #
  # Les deux vivent ici, une fois, plutôt qu'en quinze copies qui divergeraient.

  # Les parents possibles d'une tâche DE CETTE LISTE : elle-même, et ses groupes
  # (archivés compris — une tâche active sous un groupe archivé reste sa fille,
  # et le filtrage par statut se fait sur la tâche).
  def todo_parent_ids = [ id, *children.where(recordable_type: "TodoGroup").pluck(:id) ]

  # Toutes les tâches de cette liste, groupées ou non. Non ordonné : l'ordre est
  # PAR conteneur (les positions se comptent dans le groupe), et chaque écran le
  # compose lui-même.
  def list_todos = Recording.where(recordable_type: "Todo", parent_id: todo_parent_ids)

  # Ce qui peut CONTENIR une tâche. T-g/T-h ne connaissaient que la liste ;
  # depuis #649, un groupe en est un aussi — sinon « Déplacer » n'offrirait
  # jamais les groupes, et une tâche déjà écrite ne pourrait pas y entrer.
  TODO_CONTAINER_TYPES = %w[Todolist TodoGroup].freeze

  # #790 — s'abonner à un conteneur PRÉVIENT de ses nouveaux enfants (« Me
  # prévenir quand une tâche est ajoutée à cette liste »). On POUVAIT s'abonner
  # à une liste, mais rien n'en sortait jamais : `TodosController#create` ne
  # notifiait pas.
  #
  # La règle vit sur la spine et non dans un contrôleur, pour la raison que les
  # cartes illustrent en creux : `CardsController#create` porte la sienne, donc
  # la même carte créée par l'API `/api/v1/recordings` ne prévient personne. Ici,
  # toute porte est couverte par construction.
  CONTAINER_NOTIFICATIONS = { "Todo" => "todo_added" }.freeze
  after_create_commit :notify_container_subscribers

  # Les groupes de cette liste, dans leur ordre. Même règle de tri que les
  # tâches (T-f) : `position, created_at`, NULLS LAST natif Postgres.
  def todo_groups = children.where(recordable_type: "TodoGroup").active.order(:position, :created_at)

  # Les tâches posées DIRECTEMENT sur ce conteneur (liste ou groupe) — celles
  # qui se rendent avant les groupes, comme leurs `todos` hors `todolist__groups`.
  def direct_todos = children.where(recordable_type: "Todo").active.order(:position, :created_at)

  # ── Les tâches LIBRES (ISC-598, parité basecamp.com/5) ─────────────────
  #
  # Chez eux, on jette une tâche SANS choisir de liste, et ces tâches vivent
  # au-dessus des listes. La matière est une todolist SYSTÈME par todoset
  # (`todolists.loose`), cachée en tant que liste : le parent d'une tâche reste
  # un conteneur, et tout hérite (gestes de ligne, commentaires, corbeille,
  # recherche, API) — aucune architecture parallèle.

  # Écarte la liste système partout où « les listes » s'énumèrent (écran
  # To-dos, pickers de destination, tuile projet, Nova). Le NOT porte sur le
  # couple (type, id) : appliqué à une relation mixte, il ne toucherait pas un
  # autre recordable portant le même id.
  scope :without_loose_todolist, -> {
    where.not(recordable_type: "Todolist", recordable_id: Todolist.where(loose: true).select(:id))
  }

  # La liste système de CE todoset — nil tant que personne n'a rien jeté.
  def loose_todolist
    children.where(recordable_type: "Todolist")
            .where(recordable_id: Todolist.where(loose: true).select(:id)).active.first
  end

  # Composée au PREMIER jet, côté POST — jamais pendant un GET : un écran qui
  # écrirait en lisant sèmerait des listes fantômes à chaque visite. Pas de
  # `record_event!` : une liste système qui s'annonce au journal serait du bruit.
  def loose_todolist!(creator:)
    loose_todolist || Recording.compose!(bucket: bucket, creator: creator, parent: self,
                                         recordable: Todolist.new(loose: true),
                                         title: I18n.t("ui.taches_libres"))
  end

  # Le todoset au-dessus, quel que soit le nombre de crans. Remplace les
  # `parent.parent` : ils tenaient tant que la liste était le seul intermédiaire.
  def ancestor_todoset
    node = parent
    node = node.parent while node && node.recordable_type != "Todoset"
    node
  end

  # La LISTE au-dessus d'une tâche — elle-même si l'on est déjà dessus. Une
  # tâche groupée a son groupe pour parent ; sa liste est un cran plus haut.
  def ancestor_todolist
    node = self
    node = node.parent while node && node.recordable_type != "Todolist"
    node
  end

  # La racine de la chaîne de parents — l'outil.
  def root_recording
    node = self
    node = node.parent while node.parent
    node
  end

  def tool_kind = TOOL_KIND_BY_ROOT[root_recording.recordable_type]

  # Déplaçable seulement si son parent EST la racine de l'outil : ce qui vit plus
  # profond (une carte dans sa colonne, un commentaire dans son fil) a besoin d'une
  # destination plus précise qu'un projet, et « déplacer vers un projet » mentirait.
  # #686 (décision Michael 2026-08-18, option A) — la CARTE aussi : elle vit
  # plus profond (dans sa colonne), mais sa destination est prévisible sans
  # question : le Triage du tableau cible, comme chez Basecamp où tout entre
  # par le Triage.
  def movable? = tool_kind.present? && ((parent.present? && parent == root_recording) || card_in_column?)

  def card_in_column? = recordable_type == "Card" && parent&.recordable_type == "CardColumn"

  # ── Search (ISC-173..182) ──────────────────────────────────────────────
  # The single index over the spine: full-text search lives on Recording, so
  # every recordable (messages, to-dos, files, …) is searchable uniformly
  # (ISC-182, "All tools" = a facet over one index, not a per-tool search).
  # Bodies live in ActionText (action_text_rich_texts), so we match the
  # recording title AND any rich-text body joined back to the recordable.

  # Recordable types treated as "Chats & Pings" by the "Hide Chats & Pings"
  # facet (ISC-178). Campfire = chat; pings are a separate conversation system
  # (not recordings), so only Campfire applies on the spine.
  CHAT_RECORDABLE_TYPES = %w[Campfire].freeze

  # Recordings the given user is allowed to see, scoped to one hub. SQL-level
  # isolation guard (ISC-179/180): a recording is visible iff its bucket is in
  # the hub AND (the project is all_access, OR the user is a project member, OR
  # the user is a hub admin). Enforced entirely in SQL — never by post-filtering
  # Ruby — so no other-hub row can ever leak (ISC-4/40/180).
  # `user` nul (visiteur non connecté, jeton sans porteur) n'ouvre rien.
  scope :visible_to, ->(user, hub) {
    in_projects = where(bucket_type: "Project", bucket_id: Project.accessible_to(user, hub).select(:id))
    # Bibliothèque : seaux du hub pour un membre actif, en SOUS-REQUÊTE (pas de
    # EXISTS Ruby — ISC-884 compte les allers-retours du résumé de pointage).
    # Les dossiers restreints se filtrent ensuite (`Bibliotheque.can_see?`).
    in_library = LibraryAccess.without_closed(where(bucket_type: "Library", bucket_id: LibraryAccess.visible_libraries(user, hub).select(:id)), user)
    in_projects.or(in_library)
  }

  # #1059 (ISC-948/949) — LA LECTURE DES ÉCRANS DU DESIGN.
  #
  # `visible_to` NE CHANGE PAS DE SENS : ce scope est à côté, et seuls les écrans
  # de Design Labs et de l'outil « Conception » le consomment. Il existe parce
  # qu'une liste élargie sans lui afficherait trente lignes à zéro — espèces,
  # part catalogue, plants prévus, heures, dernier devis passent tous par la
  # spine, et la spine reste bornée à l'appartenance. Trente chantiers à zéro,
  # ça ne se lit pas comme « je ne suis pas membre » : ça se lit comme « chantier
  # vide », ce qui est pire que l'absence de ligne.
  #
  # L'isolation est garantie par le scope de PROJETS lui-même (hub ∩ design ∩
  # actif) — jamais par un post-filtrage Ruby.
  scope :readable_with_design_coordination, ->(user, hub) {
    where(bucket_type: "Project",
          bucket_id: Project.readable_with_design_coordination(user, hub).select(:id))
  }

  # #1170 (ISC-1071) — CE QU'ON A LE DROIT D'OUVRIR, depuis le 2026-09-09.
  #
  # `visible_to` NE CHANGE PAS DE SENS : ce scope-ci est À CÔTÉ, et il ne sert
  # qu'à RÉSOUDRE UN ÉLÉMENT par son identifiant (`visible_recording!`), jamais à
  # peupler une liste. C'est toute la différence entre « je clique sur un
  # événement et j'atterris dans un projet dont je ne suis pas membre » (ouvert)
  # et « ce projet remonte dans ma recherche ou sur mon accueil » (fermé,
  # demande explicite de Michael — ISC-1073/1074).
  #
  # L'écriture, elle, ne passe pas par ici : elle bute sur `ProjectWriteGuarded`.
  scope :openable_by, ->(user, hub) {
    in_projects = where(bucket_type: "Project", bucket_id: Project.openable_by(user, hub).select(:id))
    in_library = LibraryAccess.without_closed(where(bucket_type: "Library", bucket_id: LibraryAccess.visible_libraries(user, hub).select(:id)), user)
    in_projects.or(in_library)
  }

  # Le CALENDRIER GLOBAL lit ce qu'on peut ouvrir, PLUS la vitrine Academy
  # (décision du 2026-10-05) : les séances des sessions qu'on ne peut pas ouvrir
  # passent quand même dans la grille. La fiche, elle, reste derrière
  # `openable_by` : le lien vers la séance rend 404 à un non-membre.
  scope :on_hub_calendar_for, ->(user, hub) {
    openable_by(user, hub)
      .or(where(bucket_type: "Project", bucket_id: Project.academy_showcase_in_hub(hub).select(:id)))
  }

  # Free-text match on title or ActionText body. Insensible à la casse ET aux
  # accents (personne ne tape « Grèce » dans un champ de recherche), pas
  # d'opérateurs booléens ni de jokers (ISC-181). LEFT JOIN on ActionText so
  # title-only matches still hit.
  scope :search, ->(query) {
    q = query.to_s.strip
    next none if q.blank?
    joins(
      "LEFT JOIN action_text_rich_texts ON action_text_rich_texts.record_type = recordings.recordable_type " \
      "AND action_text_rich_texts.record_id = recordings.recordable_id"
    ).where(*ilike_unaccent([ "recordings.title", "action_text_rich_texts.body" ], q)).distinct
  }

  scope :without_chats, -> { where.not(recordable_type: CHAT_RECORDABLE_TYPES) }

  # L'ordre des résultats de recherche, partagé par l'écran v1 et la recherche
  # v2 (`PersonalSearch`). « Plus récents » : la fraîcheur. « Pertinence »
  # (ISC-177) : le titre qui contient le terme avant le seul corps, puis la
  # fraîcheur. Appliqué AVANT la limite, sinon un vieux titre exact se perd
  # derrière cent corps récents. `match_rank` est lisible sur chaque ligne.
  scope :search_order, ->(query, sort) {
    next order(updated_at: :desc) if sort == "most_recent"

    like = connection.quote("%#{sanitize_sql_like(query.to_s.strip)}%")
    # DISTINCT + ORDER BY : l'expression de tri doit figurer dans le SELECT.
    select("recordings.*, (CASE WHEN recordings.title ILIKE #{like} THEN 0 ELSE 1 END) AS match_rank")
      .order(Arel.sql("match_rank ASC, recordings.updated_at DESC"))
  }

  # #1062 (ISC-961) — les mis en avant, DANS L'ORDRE D'ANCIENNETÉ : le plus
  # anciennement hissé en tête, même convention que les messages épinglés. `id`
  # en second critère pour que deux mises en avant du même instant (un import,
  # une fixture) gardent un ordre stable.
  scope :spotlighted, -> { where.not(spotlighted_at: nil).order(:spotlighted_at, :id) }

  # LES PASTILLES D'UNE LIGNE DE TÂCHE — commentaires et sous-tâches, comptés en
  # requêtes GROUPÉES, jamais une par ligne.
  #
  # Elles vivaient recopiées dans `todosets#show` et `todolists#show`, si bien
  # que le troisième lecteur — le CADRE d'une ligne rejouée après un clic
  # (`todos#update`) — n'en avait aucune : cocher une tâche faisait disparaître
  # ses pastilles jusqu'au rechargement suivant. Une seule écriture, trois
  # lecteurs, plus de ligne muette.
  #
  # `ids` accepte aussi bien un tableau qu'une sous-requête (`scope.select(:id)`).
  def self.comment_counts_for(ids)
    active.where(recordable_type: "Comment", parent_id: ids).group(:parent_id).count
  end

  def self.subtask_counts_for(ids)
    children = active.where(recordable_type: "Todo", parent_id: ids)
    totals = children.group(:parent_id).count
    done = children.joins("INNER JOIN todos ON todos.id = recordings.recordable_id")
                   .where(todos: { completed: true }).group(:parent_id).count
    totals.to_h { |id, total| [ id, { total: total, done: done.fetch(id, 0) } ] }
  end

  # Create a recording wrapping a freshly-built recordable.
  #
  # `validate!` d'abord : un recordable invalide échouait en autosave silencieux
  # de `belongs_to`, et l'INSERT mourait en NotNullViolation (recordable_id nil)
  # — un 500 au lieu du RecordInvalid que web et API savent traduire. Trouvé par
  # le premier recordable à validations riches (Patch, 7b.4-V1 T2).
  #
  # #704 — le recordable est sauvé AVANT son recording (autosave) : sa `has_one
  # :recording` se charge à ce moment-là et se met en cache à **nil**. Hors
  # transaction, le commit purge ce cache et personne ne s'en aperçoit ; DANS une
  # transaction il survit, et tout ce qui lit `recordable.recording` — donc
  # `bucket`, `parent`, `title`, et les validations qui s'en servent — voit nil.
  # On recolle l'association en mémoire plutôt que de laisser le piège armé pour
  # le prochain appelant qui composera dans une transaction.
  #
  # Durcissement Academy : un recordable qui valide contre SA session avant
  # d'avoir son recording (le tarif d'une inscription) reçoit ici le bucket
  # visé. Tous les chemins de création (API spine, inscription par l'API,
  # formulaire public, ajout manuel) composent par ici : la règle tient pour
  # tous, sans que chaque appelant ait à y penser.
  def self.compose!(bucket:, creator:, recordable:, parent: nil, title: nil, position: nil)
    recordable.activity_for_validation = bucket&.id if recordable.respond_to?(:activity_for_validation=) && recordable.new_record?
    recordable.validate! if recordable&.new_record?
    create!(bucket:, creator:, parent:, recordable:, title:, position:).tap do |recording|
      recording.recordable&.association(:recording)&.target = recording
    end
  end

  # Defense-in-depth for the CardColumn matrix — fires on web AND API saves.
  # Les abonnés du conteneur, prévenus de sa nouvelle tâche. `Current.user`
  # comme garde : une reprise de masse (import legacy, job, seed) ne doit jamais
  # arroser quarante boîtes — même règle que le scan de @mentions.
  #
  # Une tâche posée dans un GROUPE prévient aussi les abonnés de la liste qui le
  # contient : elle a bien été ajoutée à cette liste, et n'avoir la nouvelle que
  # si l'on suit le sous-groupe serait une chausse-trappe.
  def notify_container_subscribers
    kind = CONTAINER_NOTIFICATIONS[recordable_type]
    return unless kind && parent && Current.user

    containers = [ parent ]
    containers << parent.parent if parent.recordable_type == "TodoGroup" && parent.parent
    # ISC-890 — et les abonnés de L'OUTIL. « Me notifier quand des tâches sont
    # ajoutées », au ••• de la page To-dos, est le MÊME mécanisme d'abonnement
    # que la cloche d'une liste — une `Subscription` posée un cran plus haut, sur
    # le todoset. Rien de neuf à écrire : il suffisait que la remontée aille
    # jusqu'à la racine de l'outil.
    #
    # Bornée aux tâches de CONTENEUR : une SOUS-tâche prévient les abonnés de sa
    # tâche porteuse (c'est le sens de la ligne ci-dessus), mais elle n'est pas
    # « une tâche ajoutée à l'outil » — sinon suivre l'outil ferait sonner chaque
    # case cochée d'une check-list.
    containers << ancestor_todoset if TODO_CONTAINER_TYPES.include?(parent.recordable_type)

    recipients = containers.compact.flat_map { |c| c.subscriptions.includes(:user).map(&:user) }
                              .compact.uniq.reject(&:ai?) - [ creator ]
    # Qui suit toute la section n'apprend rien d'une liste qui lui est fermée.
    recipients &= mentionable_users.to_a if recipients.any? && bucket.is_a?(Library) && LibraryAccess.restricted_carrier(self)
    return if recipients.empty?

    parent.notify!(kind: kind, actor: creator, recipients: recipients)
  end

  # ── #1062 (ISC-960) — les gardes de la mise en avant ────────────────────────
  # « On est en train de HISSER » — et non « la valeur a bougé » : retirer
  # (`spotlighted_at → nil`) ne doit buter sur aucune de ces règles, sans quoi
  # un élément devenu non conforme (le plafond baissé, la personne sortie du
  # projet) resterait hissé pour toujours, faute de pouvoir le redescendre.
  def spotlight_being_raised? = spotlighted_at_changed? && spotlighted_at?

  def spotlight_cap_per_project
    already = Recording.where(bucket_id: bucket_id).where.not(id: id)
                    .where.not(spotlighted_at: nil).where(status: "active").count
    return if already < SPOTLIGHT_CAP

    errors.add(:spotlighted_at, I18n.t("errors.spotlight.cap", cap: SPOTLIGHT_CAP))
  end

  def spotlight_target_is_deep_linked
    errors.add(:spotlighted_at, I18n.t("errors.spotlight.not_deep_linked")) unless spotlightable?
  end

  def spotlight_target_is_active
    errors.add(:spotlighted_at, I18n.t("errors.spotlight.not_active")) unless status == "active"
  end

  def spotlight_actor_is_project_member
    return errors.add(:spotlighted_by, I18n.t("errors.spotlight.actor_required")) if spotlighted_by.blank?
    return if spotlight_manageable_by?(spotlighted_by)

    errors.add(:spotlighted_by, I18n.t("errors.spotlight.members_only"))
  end

  def drop_spotlight_unless_active
    return if status == "active" || spotlighted_at.nil?

    self.spotlighted_at = nil
    self.spotlighted_by_id = nil
  end

  def card_column_matrix_locks
    return unless recordable_type == "CardColumn" && recordable
    if title_changed? && title_was.present? && !recordable.renamable?
      errors.add(:base, I18n.t("errors.card_column.rename_locked"))
    end
    if status_changed? && %w[archived trashed].include?(status) && !recordable.removable?
      errors.add(:base, I18n.t("errors.card_column.remove_locked"))
    end
    card_column_system_kind_is_unique
  end

  # ISC-121 — une colonne SYSTÈME (Triage, Pas maintenant, Terminé) est UNIQUE
  # dans son tableau. L'écran le tenait par construction — `card_columns#create`
  # code `kind: "normal"` en dur — mais l'API polymorphe lisait le genre dans les
  # paramètres de l'appelant (`BUILDERS["CardColumn"]`), si bien qu'un jeton
  # pouvait poser un second « Terminé ».
  #
  # Ce n'était pas cosmétique. La matrice de restrictions elle-même rendait la
  # colonne ainsi posée INDESTRUCTIBLE — ni renommable, ni archivable, ni
  # supprimable, ni repliable (`removable?` n'est vrai que pour `normal`) : rien
  # à l'écran ne permettait de la retirer. Et la complétion d'une carte EST son
  # appartenance à la colonne « Terminé » (ISC-122) ; deux colonnes « Terminé »
  # rendent donc « terminé » ambigu, et cassent le placement de `#create`, qui
  # cherche LA colonne Terminé pour garder les nouvelles colonnes devant elle.
  #
  # La garde vit sur la spine plutôt que sur `CardColumn` parce que le rattachement
  # au tableau est une donnée du Recording : `Recording.compose!` valide le
  # recordable NEUF, avant qu'il ne connaisse son parent. Écrite ici, elle vaut
  # pour l'écran, l'API, la console et tout import à venir — une seule règle.
  #
  # Bornée à la CRÉATION et au CHANGEMENT DE PARENT : un tableau déjà pollué
  # (donnée écrite avant ce correctif) doit rester modifiable — renommer une
  # colonne ou y déplacer une carte ne peut pas se mettre à échouer sur une
  # faute qu'on ne demandait pas de réparer.
  def card_column_system_kind_is_unique
    return unless new_record? || parent_id_changed?
    return unless recordable.system? && parent_id.present?

    twin = self.class.where(parent_id: parent_id, recordable_type: "CardColumn")
                  .where.not(id: id).active
                  .includes(:recordable).detect { |c| c.recordable&.kind == recordable.kind }
    return unless twin

    # Code nommé (#704) plutôt que le fourre-tout `invalid` : un client d'API qui
    # reçoit `card_column_system_kind_taken` sait quoi proposer — réutiliser la
    # colonne existante — là où « invalid » ne lui laisse qu'un message à afficher.
    errors.add(:base, :card_column_system_kind_taken,
               message: I18n.t("errors.card_column.system_kind_taken",
                               kind: I18n.t("card_columns.kinds.#{recordable.kind}")))
  end

  # #782 — `.active` n'est PAS un détail : sans lui, un commentaire mis à la
  # corbeille continuait d'être rendu dans le fil de son porteur, et le geste
  # semblait ne rien faire alors qu'il écrivait bien en base. Le trou se
  # propageait à tout ce qui en dérive — les deux fils partagés (douze écrans),
  # `#thread`, les ballons de comptage, la copie d'un recording, et jusqu'à
  # `PublicLink#visible_comments`, où un commentaire jeté restait lisible d'un
  # lien PUBLIC. Le scope se pose donc ICI, une fois, au lieu d'être répété par
  # chaque appelant (ce que seul `Conception::AnnotationsController` faisait).
  def comments
    children.active.where(recordable_type: "Comment").order(:created_at)
  end

  # ISC-148/365 — qui a été prévenu de ce recording (« No one was notified » de
  # ISC-134.1 — fil daté d'un recording : ses commentaires ET ses événements
  # mêlés dans l'ordre chronologique. Écrit UNE FOIS sur la spine, donc hérité
  # par tout recordable — aucune table de fil, aucun fil propre à un outil.
  # Rend des paires [:comment | :event, objet], du plus ancien au plus récent.
  # L'Event « commented » est écarté : le commentaire figure déjà dans le fil avec
  # son corps, une ligne « a commenté » à côté ferait doublon.
  def thread
    entries = comments.includes(:creator, :recordable).map { |c| [ c.created_at, :comment, c ] }
    entries += events.where.not(action: "commented").includes(:actor).map { |e| [ e.created_at, :event, e ] }
    entries.sort_by(&:first).map { |(_, kind, object)| [ kind, object ] }
  end

  # ISC-134.1 — qui a été prévenu de ce recording (« No one was notified » de
  # Basecamp). Lit les `Notification` déjà produites par `notify!` — rien de neuf.
  def notified_users
    Notification.where(recording: self).includes(:recipient).order(:created_at).map(&:recipient).uniq
  end

  # Comment on this recording. Subscribes the author and any @mentioned users
  # to THIS recording, records a mention per mentioned user, logs an activity event.
  # `kind:` — "internal" (défaut) ou "reply" (1100 §4.4 : la réponse sortante
  # d'un forward ; la validation spine borne où un reply peut naître).
  #
  # ISC-1172 (#1185) — `summon:` ferme la porte de Nova pour les commentaires
  # ÉCRITS PAR LE SYSTÈME au nom d'une personne : la note qui accompagne un
  # changement de statut, le renvoi posé par une fusion. Ce ne sont pas des
  # messages adressés à quelqu'un, et chacun d'eux la réveillait pour rien. Le défaut reste `true` : un
  # commentaire est un message, et un message peut l'appeler.
  def comment!(creator:, body:, mentioned: [], kind: "internal", summon: true)
    comment = Recording.compose!(bucket: bucket, creator: creator, parent: self, recordable: Comment.new(kind: kind))
    comment.recordable.update!(body: body)
    comment.sync_references!
    subscribe!(creator)
    mentioned_users = Array(mentioned)
    mentioned_users.each do |user|
      Mention.create!(mentionable: comment, mentioned_user: user, mentioner: creator)
      subscribe!(user)
    end
    record_event!(actor: creator, action: "commented", details: { comment_id: comment.id })

    # Calm notification fan-out: subscribers get a "comment", mentionees a "mention" (no double).
    # Meetings also always include participants and organizers (`comment_audience`).
    notify!(kind: "comment", actor: creator, recipients: comment_audience - [ creator ] - mentioned_users)
    notify!(kind: "mention", actor: creator, recipients: mentioned_users - [ creator ])
    summon_nova(comment, body: body, mentioned: mentioned_users) if summon
    # ISC-1179 (#1186) — LE SEUL CROCHET DE LA SPINE VERS UN RECORDABLE. Un
    # recordable qui a quelque chose à faire d'un commentaire le dit ici. Écrit en
    # `respond_to?` plutôt qu'en `if recordable_type == …` : la spine n'a pas à
    # connaître la liste de ses recordables, et le prochain qui en aura besoin
    # n'aura pas à modifier ce fichier.
    recordable.after_comment(comment) if recordable.respond_to?(:after_comment)
    comment
  end

  # #739 — CORRIGER un commentaire. Le corps est la source de vérité : les
  # mentions se RECALCULENT à chaque édition (le précédent de
  # `MentionScan#sync_mentions`), donc une correction peut RETIRER une citation
  # aussi bien qu'en ajouter une — un `@Marie` effacé cesse d'être une mention.
  #
  # Les nouveaux cités sont abonnés au porteur du fil et prévenus, exactement
  # comme à la naissance du commentaire. Ceux qu'on retire ne reçoivent rien :
  # on ne notifie pas un retrait, et leur notification d'origine reste — elle
  # dit ce qui était vrai quand elle est partie.
  def edit_comment!(body:, actor:, mentioned: [])
    raise ArgumentError, "ce recording n'est pas un commentaire" unless recordable_type == "Comment"

    wanted = Array(mentioned).uniq - [ actor ]
    new = []
    transaction do
      recordable.update!(body: body)
      sync_references!
      current = mentions.pluck(:mentioned_user_id)
      mentions.where(mentioned_user_id: current - wanted.map(&:id)).destroy_all
      new = wanted.reject { |u| current.include?(u.id) }
      new.each do |user|
        Mention.create!(mentionable: self, mentioned_user: user, mentioner: actor)
        parent&.subscribe!(user)
      end
    end
    parent&.notify!(kind: "mention", actor: actor, recipients: new) if new.any?
    self
  end

  # #739 — QUI ce commentaire a prévenu, pour la ligne d'information du menu ···
  # (leur « No one was notified »).
  #
  # Une précision sur la source, parce qu'elle n'est pas celle qu'on croit : les
  # `Notification` d'un commentaire portent le PORTEUR du fil comme `recording`,
  # pas le commentaire (c'est ce qui fait qu'un clic dans la barre de
  # notifications ouvre la page de la tâche et non un commentaire orphelin).
  # `notified_users` ne dit donc rien d'utile ici. On lit l'état STOCKÉ des deux
  # canaux que `comment!` emprunte : les `Mention` du commentaire lui-même, et
  # l'audience du porteur (abonnés ∪ cercle forcé d'une réunion). L'auteur ne
  # se prévient jamais lui-même.
  #
  # Écart assumé : les abonnements se lisent MAINTENANT, pas au moment de
  # l'envoi. Quelqu'un abonné après coup apparaît donc dans la liste. Le
  # rattraper exactement demanderait de stocker l'audience par commentaire —
  # une colonne pour une ligne d'information.
  def comment_notified_users
    return [] unless recordable_type == "Comment"

    cites = mentions.includes(:mentioned_user).map(&:mentioned_user)
    audience = parent ? parent.comment_audience : []
    (cites + audience).uniq - [ creator ]
  end

  # Who a comment on THIS recording notifies: voluntary subscribers, plus any
  # recordable-forced circle (meeting participants and organizers).
  def comment_audience
    subscribers = subscriptions.includes(:user).map(&:user)
    (subscribers | always_comment_recipients).compact.uniq
  end

  def always_comment_recipients
    return [] unless recordable.respond_to?(:always_comment_recipients)

    recordable.always_comment_recipients
  end

  def always_notified?(user)
    return false unless user
    return recordable.always_notified?(user) if recordable.respond_to?(:always_notified?)

    always_comment_recipients.any? { |u| u.id == user.id }
  end

  # ISC-615 — citer Nova dans un commentaire la convoque, comme au Chat : même
  # vocabulaire (`@nova`), même job en différé, réponse en commentaire sur CE
  # recording. Au MODÈLE et pas aux contrôleurs : l'UI, l'API et les mailboxes
  # passent tous par `comment!`. Une IA ne se convoque jamais elle-même — c'est
  # LA garde anti-boucle (sa réponse est un commentaire, qui repasse ici).
  private def summon_nova(comment, body:, mentioned:)
    creator = comment.creator
    return if creator.nil? || creator.ai?

    # L'ACTIVATION : une mention explicite, chip résolu ou `@nova` en texte brut.
    # Elle ne change pas — c'est le geste par lequel on fait entrer Nova dans un
    # fil, et il reste délibéré.
    interpellee = Array(mentioned).any?(&:ai?) || body.to_s.match?(/@nova\b/i)

    # #753 — LE SUIVI. Une fois entrée, Nova suit le fil sans qu'on la re-tagge :
    # les gens oublient systématiquement, et une conversation engagée avec elle
    # s'arrêtait net au deuxième message (observé en prod sur /todos/8075).
    #
    # « Activée sur ce fil » = une IA est ABONNÉE au recording. Aucun nouvel état
    # à tenir : `comment!` abonne les mentionnés, et abonne aussi l'auteur — donc
    # sa propre réponse l'abonne. L'abonnement est déjà exactement le registre
    # de « qui suit cette conversation ».
    #
    # Cas limite assumé : le chemin regex (`@nova` sans chip) ne l'abonne PAS au
    # moment de la mention ; elle ne le devient qu'en répondant. L'activation
    # vaut donc « elle a réagi une première fois » — la sémantique voulue.
    followed = !interpellee &&
            subscriptions.joins(:user).exists?(users: { kind: "ai" })
    return unless interpellee || followed

    # Le flag dit au job que ce commentaire ne lui est pas forcément adressé : sur
    # un follow-up, Nova doit pouvoir SE TAIRE. Sans lui, elle s'incrusterait dans
    # chaque échange entre humains d'un fil qu'elle suit.
    NovaCommentReplyJob.perform_later(comment.id, follow_up: followed)
  end

  # Calm fan-out (ISC-44). Skips recipients who muted the actor ("Shhh"). When a
  # coalesce window is given, at most one unread notification of that kind per
  # recipient+recording is created within the window (boost batché 3 h / chat
  # coalescé 6 h) instead of one per event.
  #
  # `replace: true` (Michael, 2026-11-16) : UNE notification par (destinataire,
  # recording, kind) : la nouvelle REMPLACE les précédentes au lieu de
  # s'empiler. Les rappels d'un événement (J-5, la veille, 1 h avant, 15 min
  # avant) disaient quatre fois la même chose ; il n'en reste qu'une, la plus
  # récente, remontée en tête et de nouveau non lue.
  #
  # `push:` (2026-12-16) : le corps et la destination du push quand la phrase
  # par défaut (acteur · titre, vers /notifications) ne dit pas assez, ex. une
  # nouvelle inscription Academy (`Academio::NewRegistrationAlert`).
  def notify!(kind:, actor:, recipients:, coalesce: nil, replace: false, push: nil)
    recipients.uniq.each do |user|
      # #794 — le MUTE reste une suppression, et c'est délibéré. « Je ne veux plus
      # rien entendre de cette personne » n'est pas « pas maintenant » : différer
      # un mute reviendrait à livrer plus tard exactement ce qu'on a demandé à ne
      # jamais recevoir. Shhh dit « pas maintenant », le mute dit « pas du tout ».
      next if user.mutes?(actor)
      next unless user.allows_kind_in_scope?(kind) # #132 portée restreinte (pings/@mentions/assignations seulement)
      next unless user.notifies_kind?(kind) # #108 "Quoi" — this kind turned off
      if coalesce && notifications_recently?(user, kind, coalesce)
        next
      end
      # #794 — « Chut… » DIFFÈRE, il ne détruit pas. Le silence sautait cette
      # boucle AVANT la création : une après-midi de Shhh effaçait pour toujours
      # les commentaires, assignations et citations reçus entre-temps, et rien à
      # l'écran ne disait qu'il avait manqué quelque chose. La notification naît
      # donc toujours ; ce qui se tait, c'est l'ALERTE.
      silent = user.notifications_silenced? # "Shhh…" (ISC-197)
      Notification.where(recipient: user, recording: self, kind: kind).delete_all if replace
      Notification.create!(recipient: user, actor: actor, recording: self, kind: kind)
      # #108 "Comment"/"Quand" — the in-app notification is always created; the
      # browser push is suspended when the user disabled it or is in quiet hours.
      # #794 — et pendant « Chut… », pour la même raison qu'aux heures calmes :
      # c'est le canal qui interrompt, et lui seul, qu'on coupe.
      if user.web_push_enabled? && !user.in_quiet_hours? && !silent
        # #1112 — le corps du push se COMPOSE de ce qui existe. Certaines
        # notifications n'ont aucun acteur : quand le serveur a fini de
        # transcrire, personne n'a agi (`Notification#actor` est `optional:`
        # depuis toujours, et `hub_export_ready` le disait déjà en français).
        # L'interpolation nue levait un `NoMethodError` sur `nil` — la
        # notification en base était bien créée, puis le push la faisait
        # exploser, et l'appelant recevait une panne pour un canal secondaire.
        body = push&.dig(:body) || [ actor&.display_name, title ].compact_blank.join(" · ")
        WebPushService.deliver(user: user, title: I18n.t("app.name"), body: body, path: push&.dig(:path) || "/notifications")
      end
    end
  end

  def boost!(booster:, content:)
    boost = boosts.create!(booster: booster, content: content)
    # ISC-189 — boost notifications are opt-in: only subscribers who turned on
    # "Notify me about new boosts every 3 hours" hear about it. ISC-44 — those
    # who did are still coalesced to at most one per 3h window (not real-time).
    recipients = (subscriptions.map(&:user) - [ booster ]).select(&:boost_notifications?)
    notify!(kind: "boost", actor: booster, recipients: recipients, coalesce: 3.hours)
    boost
  end

  # ISC-186 — remove a boost. The controller enforces ownership ("Remove" your
  # OWN boost only); the model just destroys the annexe.
  def remove_boost!(boost)
    boosts.find(boost.id).destroy!
  end

  private

  # #1177 — la remontée de la chaîne des parents depuis la DESTINATION. Si l'on
  # se croise soi-même en chemin, la destination est soi ou l'un de ses
  # descendants, et le déplacement détacherait la branche.
  def parent_is_not_self_or_descendant
    return if id.blank? # un nouveau recording n'a pas encore de descendance

    seen = Set.new
    node = parent_id
    while node && seen.add?(node)
      return errors.add(:parent, :invalid) if node == id

      node = Recording.where(id: node).pick(:parent_id)
    end
  end

  def reply_comment_under_forward
    unless parent&.recordable_type == "InboxForward" && parent.recordable&.from_email.present?
      errors.add(:base, "une réponse n'existe que sous un e-mail transféré dont l'expéditeur est connu")
    end
  end

  def inbound_comment_under_forward
    unless parent&.recordable_type == "InboxForward"
      errors.add(:base, "un message entrant n'existe que sous un e-mail transféré")
    end
  end

  def marker_item_in_project
    item_bucket = recordable.palette_item&.recording&.bucket_id
    errors.add(:base, "l'item de palette doit appartenir au même projet que le plan") unless item_bucket == bucket_id
  end

  def sync_design_phase
    bucket.update!(design_phase: recordable.to_phase) if bucket&.design?
  end

  def patch_item_in_project
    item_bucket = recordable.palette_item&.recording&.bucket_id
    errors.add(:base, "l'item de palette doit appartenir au même projet que le patch") unless item_bucket == bucket_id
  end

  # Le prototype refuse les doublons au drop ; la règle vaut pour tous les
  # chemins d'écriture, donc elle vit ici. Portée : les lignes ACTIVES du même
  # patch (corbeille = liberté de re-composer).
  def patch_item_unique_in_patch
    return unless parent_id
    dup = Recording.active.where(parent_id: parent_id, recordable_type: "PatchItem")
                   .where(recordable_id: PatchItem.where(palette_item_id: recordable.palette_item_id).select(:id))
                   .exists?
    errors.add(:base, "cet item de palette est déjà dans la composition du patch") if dup
  end

  # #704 — deux bornes, et seulement deux : le recording doit être ACTIF (une
  # inscription en corbeille ne réserve plus rien) et le participant ne doit pas
  # être `cancelled` (une inscription annulée peut être refaite). Un·e
  # accompagnant·e sans e-mail reçoit un contact neuf à chaque fois — rien à
  # dédoublonner de ce côté, et c'est voulu : on ne peut pas identifier
  # quelqu'un qu'on ne sait pas nommer.
  def participant_unique_in_list
    return unless parent_id
    dup = Recording.active.where(parent_id: parent_id, recordable_type: "Participant")
                   .where(recordable_id: Participant.where(contact_id: recordable.contact_id)
                                                    .where.not(status: "cancelled").select(:id))
                   .exists?
    return unless dup
    errors.add(:base, :participant_already_registered,
      message: I18n.t("errors.participant.already_registered"))
  end

  # ── ISC-931 (#1051) — les trois règles du rattachement de photo ─────────────

  # UNE PHOTO NE MONTRE PAS N'IMPORTE QUOI. Sans cette règle, l'API polymorphe
  # rattacherait une photo de chantier à une to-do, à un devis ou à un message :
  # le lien existerait, aucun écran ne le rendrait, et il occuperait la
  # recherche et la corbeille sans que personne puisse l'atteindre.
  def photo_link_subject_is_attachable
    type = recordable.subject_recording&.recordable_type
    return if WorksitePhotoLink::SUBJECT_TYPES.include?(type)

    errors.add(:base, I18n.t("errors.worksite_photo_link.subject_not_attachable"))
  end

  # LES DEUX BORDS DANS LE MÊME PROJET. Les projets sont la colonne vertébrale :
  # une photo du chantier d'Yvoir ne se rattache pas au pommier du chantier de
  # Namur, même pour quelqu'un qui a les deux sous les yeux. Le `bucket_id` du
  # sujet EST la question — un contrôleur qui ne lirait que l'identifiant passé
  # par le client ne la poserait jamais.
  def photo_link_subject_in_project
    return if recordable.subject_recording&.bucket_id == bucket_id

    errors.add(:base, I18n.t("errors.worksite_photo_link.subject_other_project"))
  end

  # DEUX FOIS LA MÊME PHOTO SUR LE MÊME PLANT N'APPREND RIEN. Portée aux liens
  # ACTIFS : retirer un rattachement (corbeille) rouvre le droit de le reposer,
  # même liberté que la composition d'un patch ou l'inscription d'un participant.
  def photo_link_unique_on_subject
    dup = Recording.active.where(bucket_id: bucket_id, recordable_type: "WorksitePhotoLink")
                   .where(recordable_id: WorksitePhotoLink
                     .where(subject_recording_id: recordable.subject_recording_id,
                            asset_id: recordable.asset_id).select(:id))
                   .exists?
    return unless dup

    errors.add(:base, I18n.t("errors.worksite_photo_link.already_linked"))
  end

  # Un projet n'a qu'UNE analyse de site et qu'UNE entrevue actives. La corbeille
  # rouvre le droit d'en refaire une (même liberté que la composition).
  def singleton_in_project
    dup = Recording.active.where(bucket_id: bucket_id, recordable_type: recordable_type).exists?
    errors.add(:base, "ce projet a déjà un enregistrement de ce type") if dup
  end

  def version_under_concept
    return if parent&.recordable_type == "Concept" && parent.bucket_id == bucket_id
    errors.add(:base, "une version du plan n'existe que sous la scène de son projet")
  end

  def publication_under_concept
    unless parent&.recordable_type == "Concept" && parent.bucket_id == bucket_id
      return errors.add(:base, "la carte publique d'un plan n'existe que sous la scène de son projet")
    end

    # ET la version publiée vit dans CE projet. Sans cette ligne, un appelant de
    # l'API qui compose dans SON projet en pointant la version d'un AUTRE hub
    # publierait le plan d'autrui sous un slug qu'il choisit — la version n'est
    # pas autorisée par la porte, le projet l'est. C'est ici que les deux se
    # rejoignent, donc pour les deux portes à la fois.
    version_bucket = Recording.where(recordable_type: "DesignVersion",
                                     recordable_id: recordable&.design_version_id).pick(:bucket_id)
    return if version_bucket.nil? || version_bucket == bucket_id

    errors.add(:base, "une carte publique ne publie que les versions du plan de son propre projet")
  end

  # Un nœud de la trame méthodologique n'a qu'un état par projet.
  def methodology_item_unique_node
    key = recordable&.node_key
    return if key.blank?
    dup = Recording.active.where(bucket_id: bucket_id, recordable_type: "MethodologyItem")
                   .where(recordable_id: MethodologyItem.where(node_key: key).select(:id))
                   .exists?
    errors.add(:base, "ce nœud de méthodologie est déjà suivi dans ce projet") if dup
  end

  def notifications_recently?(user, kind, window)
    Notification.where(recipient: user, recording: self, kind: kind)
                .where("created_at > ?", window.ago).exists?
  end

  public

  # Ce dont la copie a un sens évident : un titre et un corps riche. Pour un
  # téléversement, une carte ou un événement daté, « copier » demanderait des
  # décisions qu'on ne peut pas prendre à la place de l'auteur — on refuse
  # franchement plutôt que de produire un objet du mauvais type.
  COPYABLE_TYPES = %w[Message Document Card].freeze

  def duplicable? = COPYABLE_TYPES.include?(recordable_type)
  # Le ••• copie vers un AUTRE projet : il exige en plus que la chose soit
  # déplaçable. La copie en masse reste dans le coffre, où `movable?` est faux dès
  # qu'on est dans un sous-dossier — d'où deux prédicats plutôt qu'un.
  def copyable? = movable? && duplicable?

  # ISC-154 — dupliquer ce recording sous `parent`. Vit sur le modèle parce que
  # DEUX appelants en ont besoin : le « Copier vers… » unitaire du ••• et la copie
  # en masse du coffre. Écrite deux fois, elle aurait divergé — et la seconde
  # version aurait été la moins relue.
  def duplicate_into!(parent:, creator:)
    raise ArgumentError, "#{recordable_type} n'est pas copiable" unless duplicable?

    source = recordable
    duplicate = source.class.new
    duplicate.category = source.category if duplicate.respond_to?(:category=)

    copy = Recording.compose!(bucket: parent.bucket, creator: creator, parent: parent,
                              recordable: duplicate, title: title)
    copy.recordable.update!(body: source.body.to_s)
    copy.subscribe!(creator)
    copy.record_event!(actor: creator, action: "created")
    copy
  end

  # Qui l'on peut citer, abonner ou prévenir sur CE recording : les personnes de
  # son seau, bornées à l'audience d'un message ou d'une liste du collectif
  # restreints à des groupes (et de tout ce qui vit dessous). Ailleurs, le seau
  # décide seul.
  def mentionable_users = within_audience(bucket.mentionable_users)

  # À qui l'on peut confier une tâche ICI : la même borne. Une liste réservée au
  # CA n'offre, et n'accepte, que les personnes qui la voient.
  def assignable_users = within_audience(bucket.assignable_users)

  private def within_audience(people)
    bearer = bucket.is_a?(Library) ? LibraryAccess.restricted_carrier(self) : nil
    bearer ? people.where(id: LibraryAccess.carrier_audience(bearer).select(:id)) : people
  end

  def subscribe!(user)
    subscriptions.find_or_create_by!(user: user)
  end

  def subscribed?(user)
    subscriptions.exists?(user: user)
  end

  def toggle_subscription!(user)
    sub = subscriptions.find_by(user: user)
    if sub
      return if always_notified?(user)

      sub.destroy
    else
      subscribe!(user)
    end
  end

  def read_by?(user) = reads.exists?(user: user)
  def mark_read!(user)
    reads.find_or_initialize_by(user: user).update!(read_at: Time.current)
  end

  def bookmarked?(user) = bookmarks.exists?(user: user)
  def toggle_bookmark!(user)
    existing = bookmarks.find_by(user: user)
    existing ? existing.destroy : bookmarks.create!(user: user)
  end

  # Per-user column collapse state (ISC-131.4) — private to each user; mirrors bookmark/read joins.
  # #569 — état d'ouverture d'un dossier du coffre, privé à chaque lecteur.
  # Symétrique de `collapsed_by?` avec le défaut inverse : une colonne est
  # ouverte sauf mention, un dossier est fermé sauf mention.
  def expanded_by?(user) = folder_expansions.exists?(user: user)
  def expand!(user)   = folder_expansions.find_or_create_by!(user: user)
  def collapse!(user) = folder_expansions.where(user: user).destroy_all

  def collapsed_by?(user) = column_collapses.exists?(user: user)
  def toggle_collapse!(user)
    existing = column_collapses.find_by(user: user)
    existing ? existing.destroy : column_collapses.create!(user: user)
  end

  def record_event!(actor:, action:, details: {})
    # Event.bucket is still project-only; library activity carries the library id in details.
    attrs = { target: self, actor: actor, action: action, details: details }
    if bucket.is_a?(Project)
      attrs[:bucket] = bucket
    elsif bucket.is_a?(Library)
      attrs[:details] = details.merge("library_id" => bucket.id)
    end
    Event.create!(attrs)
  end

  # ISC-46 — scan this recording's body for links to other recordings (same hub)
  # and record them as references (idempotent). Safe to call after a body change.
  # #651 — les chemins qui DÉSIGNENT un recording, DÉRIVÉS de la table de
  # deep-link plutôt que réécrits à la main. La liste en dur (`messages`,
  # `documents`, `recordings`) ne voyait ni `/todos/12` ni `/cards/34` : un lien
  # vers une TÂCHE — le cas même que décrit leur `thread--backlinks` — ne créait
  # aucune référence. Dérivée, elle suit : un type qui gagne une page gagne ses
  # backlinks le même jour, sans qu'on y repense.
  REFERENCE_SEGMENTS = EverythingHelper::DEEP_LINKED_TYPES.values
    .map { |helper| helper.to_s.delete_suffix("_path").pluralize }
    .push("recordings").uniq.freeze
  REFERENCE_PATH = %r{/(?:#{REFERENCE_SEGMENTS.join('|')})/(\d+)}

  # #651 — RÉCONCILIE, là où l'ancienne version ne faisait qu'ajouter : retirer
  # un lien d'un corps laissait la référence en place, et la page de la cible
  # continuait d'annoncer une mention qui n'existait plus. Une référence est un
  # FAIT sur l'état actuel du corps, pas une trace de son histoire.
  #
  # Tous les corps riches du recordable sont lus, pas seulement `body` : une
  # tâche porte ses `notes`, une liste sa `description`. `ActionText::RichText`
  # les rend tous d'une requête, quel que soit leur nom — donc un futur champ
  # riche est couvert sans ligne de plus.
  def sync_references!
    text = ActionText::RichText.where(record: recordable).pluck(:body).join(" ")
    ids = text.scan(REFERENCE_PATH).flatten.map(&:to_i).uniq - [ id ]
    # Jamais hors du hub : une référence est une lecture, et l'isolation vaut
    # aussi pour ce qu'on RACONTE d'un recording (ISC-4/40/180).
    targets = ids.any? ? Recording.in_hub(bucket.hub).where(id: ids).pluck(:id) : []

    outgoing_references.where.not(target_recording_id: targets).delete_all
    (targets - outgoing_references.pluck(:target_recording_id)).each do |target|
      RecordingReference.find_or_create_by!(source_recording_id: id, target_recording_id: target)
    end
  end

  # #651 — les références ENTRANTES qu'un lecteur donné a le droit de voir.
  # Leur libellé le dit en toutes lettres : « You only see references from
  # projects and chats you have access to ». Le filtrage se fait en SQL par
  # `visible_to` — jamais par post-filtrage Ruby, qui laisserait passer une
  # fuite au premier oubli de `.select`.
  def visible_references_for(user, hub)
    Recording.visible_to(user, hub).active
             .where(id: incoming_references.select(:source_recording_id))
             # `preload` et non `includes` : `visible_to` JOINT déjà `buckets`,
             # et un `includes` s'y transforme en eager_load — impossible sur
             # une association polymorphe comme `recordable`.
             .preload(:bucket, :recordable, :parent)
             .order(created_at: :desc)
  end

  # ── Déplacer / copier vers un autre projet (ISC-172, généralisé ISC-440) ───
  #
  # Deux règles vivaient dans le contrôleur web, et l'API les aurait perdues :
  #   1. on atterrit dans le MÊME OUTIL du projet cible — un document au coffre,
  #      un événement au calendrier — et l'outil s'installe s'il manque. Sans ça,
  #      `move` rangeait tout sous le message board du projet d'arrivée ;
  #   2. le bucket suit sur TOUTE la descendance : un message qui déménage sans
  #      ses commentaires laisse des enfants dans l'ancien projet, donc visibles
  #      par ses membres.
  #
  # Écrit ici pour que le web et l'API déménagent exactement pareil.
  def move_to_project!(target, actor:)
    raise ArgumentError, "recording not movable" unless movable?

    transaction do
      # Une OCCURRENCE qui part seule quitte sa série : restée attachée, elle
      # serait jetée puis recréée dans l'ancien projet au prochain
      # `requeue_instances` de la règle.
      recordable.detach_from_series! if recordable_type == "ScheduleEntry" && recordable.instance?
      landing = landing_parent_in(target, actor: actor)
      departure = bucket_id
      reassign_bucket_to!(target)
      # Une LISTE qui change de projet perd, comme une tâche seule, les assignés que le projet d'arrivée
      # ne voit pas (sous-tâches comprises, sans notification). Le déplacement de l'outil To-dos passe par ici.
      remove_assignees_outside_project!(target) if recordable_type == "Todolist" && departure != target.id
      if recordable_type == "ScheduleEntry" && recordable.series?
        # Une SÉRIE part avec toutes ses occurrences — ce sont des recordings
        # FRÈRES de la règle (même calendrier), pas ses enfants : sans ce pas,
        # elles restaient dans l'ancien projet, pointant une règle partie.
        recordable.series_instances.includes(:recording).filter_map(&:recording).each do |occurrence|
          occurrence.reassign_bucket_to!(target)
          occurrence.update!(parent: landing)
        end
      end
      if recordable_type == "Card"
        # #686 — le geste passe par Card#move_to!, qui porte les règles (sortir
        # de « Terminé » efface la complétion, l'arrivée se date au fil) — les
        # réécrire ici les perdrait. Une carte qui arrive est une carte à trier :
        # la mise en attente ne la suit pas.
        recordable.move_to!(landing, actor: actor, on_hold: false)
      else
        # #647 — une LISTE atterrit au PIED des listes du todoset cible : sa date
        # de création, elle, la rangerait au milieu d'un ordre qui n'est pas le
        # sien. Pour un type non ordonné (message, document, colonne) la position
        # n'est pas TOUCHÉE — l'écraser à `nil` détruirait celle d'une colonne,
        # qui la lit vraiment.
        position = landing.landing_position_for(recordable_type)
        update!({ parent: landing }.merge(position ? { position: position } : {}))
      end
    end
    self
  end

  # ── ISC-889 — DÉPLACER L'OUTIL To-dos vers un autre projet ──────────────────
  #
  # Ce que le geste déplace, dit sans détour : **tout ce que l'outil tient** —
  # ses listes avec leurs tâches, leurs groupes, leurs commentaires — et les
  # tâches libres, qui atterrissent dans les tâches libres du projet d'arrivée.
  #
  # Ce qu'il ne déplace PAS, et pourquoi : la RACINE de l'outil. Dans cette
  # spine, `movable?` exige `parent == root_recording` ; une racine d'outil n'a
  # pas de parent, elle est l'ancre de son projet, et un projet n'a qu'un
  # To-dos. Faire voyager la racine elle-même demanderait d'en fusionner deux à
  # l'arrivée — une décision que personne n'a prise. Le contenu voyage, l'ancre
  # reste, et chaque liste emprunte le déplacement de liste DÉJÀ éprouvé
  # (`move_to_project!`, #647) : aucune sémantique neuve, aucune architecture
  # parallèle. L'outil d'arrivée s'installe s'il manque, comme pour une liste.
  def move_tool_contents_to!(target, actor:)
    raise ArgumentError, "seul un outil To-dos se déplace ainsi" unless recordable_type == "Todoset"

    lists = children.where(recordable_type: "Todolist").active.without_loose_todolist
                     .order(:position, :created_at).to_a
    free = loose_todolist&.direct_todos&.to_a || []

    transaction do
      lists.each { |list| list.move_to_project!(target, actor: actor) }
      if free.any?
        arrival = target.tools.find_by(kind: "todoset")&.root_recording ||
                  target.install_tool!(kind: "todoset", creator: actor).root_recording
        home = arrival.loose_todolist!(creator: actor)
        free.each { |task| task.move_to_list!(home, actor: actor) }
      end
    end
    self
  end

  # Types that can leave a project vault for the hub Library (no project link left).
  LIBRARY_MIGRATABLE_TYPES = %w[Vault Document Upload CloudLink].freeze

  def movable_to_library?
    bucket.is_a?(Project) &&
      parent.present? && # never the vault tool root itself
      LIBRARY_MIGRATABLE_TYPES.include?(recordable_type) &&
      status != "trashed" &&
      tool_kind == "vault"
  end

  # Detach this vault item (and its whole subtree) from the project and place it
  # under a Library folder. After this, bucket_type is Library for every descendant
  # — nothing remains tied to the project.
  def move_to_library!(destination, actor:)
    raise ArgumentError, "recording not movable to library" unless movable_to_library?
    raise ArgumentError, "destination must be a Library folder" unless
      destination.is_a?(Recording) && destination.bucket.is_a?(Library) && destination.recordable_type == "Vault"
    raise ArgumentError, "destination hub mismatch" unless destination.bucket.hub_id == bucket.hub_id
    raise ArgumentError, "cannot move a folder into itself" if destination.id == id || under_self?(destination)
    raise LibraryAccess::AccessDenied, destination.bucket unless LibraryAccess.can_write?(actor, destination)
    raise Project::ReadOnlyAccess, bucket unless bucket.writable_by?(actor)

    library = destination.bucket
    transaction do
      reassign_bucket_to!(library)
      update!(parent: destination)
      record_event!(actor: actor, action: "moved", details: { "to" => "library", "library_id" => library.id })
    end
    self
  end

  # Types a project can hand over to the hub's « Tâches » section (no project link left).
  HUB_TASKS_MIGRATABLE_TYPES = %w[Todolist Todo].freeze

  # Detach a to-do list (with its groups, to-dos, subtasks and comments) or a
  # single to-do from its project and place it in the hub's « Tâches » section
  # (the Library's todoset). A list lands at the foot of the lists; a to-do lands
  # in `destination` (a list or group of the section), or with the loose to-dos.
  # Assignees the section cannot see (people who are no longer active members)
  # are dropped silently, like any move between projects.
  def move_to_hub_tasks!(library, actor:, destination: nil)
    raise ArgumentError, "only a to-do list or a to-do moves to the hub tasks" unless HUB_TASKS_MIGRATABLE_TYPES.include?(recordable_type)
    raise ArgumentError, "already outside any project" unless bucket.is_a?(Project)
    raise ArgumentError, "trashed" if status == "trashed"
    raise ArgumentError, "hub mismatch" unless library.is_a?(Library) && library.hub_id == bucket.hub_id
    raise ArgumentError, "not in the project's to-dos" if ancestor_todoset.nil?
    raise LibraryAccess::AccessDenied, library unless library.writable_by?(actor)
    raise Project::ReadOnlyAccess, bucket unless bucket.writable_by?(actor)

    todoset = library.ensure_todoset!(actor)
    departure = bucket
    transaction do
      if recordable_type == "Todolist"
        raise ArgumentError, "the loose to-dos list moves to-do by to-do" if recordable.loose

        reassign_bucket_to!(library)
        remove_assignees_outside_project!(library)
        update!(parent: todoset, position: todoset.landing_position_for("Todolist"))
      else
        target = destination || todoset.loose_todolist!(creator: actor)
        raise ArgumentError, "destination must be a list or group of the hub tasks" unless
          target.bucket == library && TODO_CONTAINER_TYPES.include?(target.recordable_type) && target.ancestor_todoset&.id == todoset.id

        move_to_list!(target, actor: actor)
      end
      record_event!(actor: actor, action: "moved",
                    details: { "to" => "hub_tasks", "library_id" => library.id, "from_project_id" => departure.id })
    end
    self
  end

  # Sortir un message (avec ses commentaires, ses lecteurs, ses abonnés et son
  # épingle) d'un projet et le ranger dans la section « Discussions » du collectif.
  # Plus rien ne le relie au projet ; sa catégorie suit, par son nom (créée dans
  # la section si elle n'y est pas). Il atterrit visible par tous les membres
  # actifs : on restreint ensuite, si on le veut.
  def move_to_hub_messages!(library, actor:)
    raise ArgumentError, "only a message moves to the hub messages" unless recordable_type == "Message"
    raise ArgumentError, "already outside any project" unless bucket.is_a?(Project)
    raise ArgumentError, "trashed" if status == "trashed"
    raise ArgumentError, "hub mismatch" unless library.is_a?(Library) && library.hub_id == bucket.hub_id
    raise LibraryAccess::AccessDenied, library unless library.writable_by?(actor)
    raise Project::ReadOnlyAccess, bucket unless bucket.writable_by?(actor)

    board = library.ensure_message_board!(actor)
    departure = bucket
    transaction do
      message = recordable
      former = message.message_category
      reassign_bucket_to!(library)
      update!(parent: board)
      if former
        MessageCategory.seed_defaults!(library)
        target = MessageCategory.where(bucket: library).find_by("LOWER(name) = LOWER(?)", former.name) ||
                MessageCategory.append(library, { name: former.name, emoji: former.emoji }, by: MessageCategory::SYSTEME)
        message.categorize!(target.persisted? ? target : nil)
      end
      # Le plafond de dix épinglés vaut aussi pour le tableau d'arrivée.
      if message.pinned? && Message.joins(:recording).where(recordings: { parent_id: board.id }).where.not(id: message.id).where.not(pinned_at: nil).count >= Message::PIN_CAP
        message.update_columns(pinned_at: nil)
      end
      record_event!(actor: actor, action: "moved",
                    details: { "to" => "hub_messages", "library_id" => library.id, "from_project_id" => departure.id })
    end
    self
  end

  # Is `other` somewhere under this recording (for cycle checks on folder moves)?
  def under_self?(other)
    current = other.parent
    while current
      return true if current.id == id
      current = current.parent
    end
    false
  end

  # Copier vers un autre projet = dupliquer sous l'outil d'atterrissage. Le corps
  # unique de duplication vit dans `duplicate_into!` (ISC-154) : au rebase du
  # 2026-08-04, main (ISC-440) et la branche avaient chacun écrit le leur — deux
  # corps identiques qui n'attendaient que de diverger.
  def copy_to_project!(target, actor:)
    raise ArgumentError, "recording not copyable" unless copyable?

    landing = landing_parent_in(target, actor: actor)
    return copy_card_into!(landing, actor: actor) if recordable_type == "Card"

    duplicate_into!(parent: landing, creator: actor)
  end

  # #686 — la copie d'une CARTE : titre, corps, échéance et sous-tâches actives
  # (des Todo enfants, recopiés nus — pas leurs assignés ni leur achèvement :
  # une copie est du travail neuf, précédent T-h). `duplicate_into!` ne sait
  # dupliquer qu'un titre et un corps — une carte est plus que ça.
  def copy_card_into!(column, actor:)
    transaction do
      copy = Recording.compose!(bucket: column.bucket, creator: actor, parent: column,
                                 recordable: Card.new(due_on: recordable.due_on), title: title)
      copy.recordable.update!(content: recordable.content.body) if recordable.content.present?
      children.where(recordable_type: "Todo").active.order(:position, :created_at).each do |sub|
        Recording.compose!(bucket: column.bucket, creator: actor, parent: copy,
                           recordable: Todo.new(due_on: sub.recordable.due_on), title: sub.title)
      end
      copy.subscribe!(actor)
      copy.record_event!(actor: actor, action: "created")
      copy
    end
  end

  # L'outil d'accueil dans le projet cible : le même que celui d'où l'on part,
  # installé s'il manque.
  def landing_parent_in(target, actor:)
    tool = target.tools.find_by(kind: tool_kind)
    root = tool&.root_recording || target.install_tool!(kind: tool_kind, creator: actor).root_recording
    return root unless recordable_type == "Card"

    # #686 (décision A) — tout entre par le Triage. Un tableau qui n'en aurait
    # pas (donnée legacy) le reçoit, à la place qu'il a à l'installation.
    root.children.where(recordable_type: "CardColumn").detect { |c| c.recordable.triage? } ||
      Recording.compose!(bucket: root.bucket, creator: actor, parent: root,
                         recordable: CardColumn.new(kind: "triage"),
                         title: I18n.t("card_columns.kinds.triage"), position: 0)
  end

  # Le bucket suit sur toute la descendance : sinon les enfants restent visibles
  # aux membres de l'ancien projet.
  def reassign_bucket_to!(target)
    update_columns(bucket_id: target.id, bucket_type: target.class.name)
    children.each { |child| child.reassign_bucket_to!(target) }
  end

  # T-g — déplacer une TÂCHE vers une autre liste (VISUAL-SPEC §17, « Move this
  # to-do »). Distinct de `move_to_project!` : une tâche n'est pas un enfant de
  # racine d'outil (`movable?` est faux pour elle, à raison) — sa destination
  # est une LISTE, du même projet ou d'un autre. Inter-projet, le bucket suit
  # toute la descendance (sous-tâches, commentaires) comme pour un message.
  # Elle atterrit au PIED de la destination, à la règle d'append de T-f : une
  # position seulement si la liste cible est déjà numérotée.
  # `clamp_assignees: false` : réservé aux actions de réunion (ISC-1058), où « l'avertissement d'accès est
  # un signal, pas une garde » : on assigne à quiconque du hub, on le dit, et la tâche rangée dans un projet
  # fermé garde son porteur. Tout autre déménagement entre projets (une tâche, une sous-tâche, une liste ou
  # l'outil To-dos entier, via `move_to_project!`) retire les assignés que le projet d'arrivée ne voit pas.
  def move_to_list!(list, actor:, clamp_assignees: true)
    raise ArgumentError, "seule une tâche de liste se déplace ainsi" unless
      recordable_type == "Todo" && TODO_CONTAINER_TYPES.include?(parent&.recordable_type)
    raise ArgumentError, "la destination doit être une liste ou un groupe" unless
      TODO_CONTAINER_TYPES.include?(list.recordable_type)

    transaction do
      # Le seau est polymorphe (Project ou Library) : un id seul ne dit pas qu'on reste chez soi.
      if [ list.bucket_type, list.bucket_id ] != [ bucket_type, bucket_id ]
        reassign_bucket_to!(list.bucket)
        remove_assignees_outside_project!(list) if clamp_assignees
      else
        remove_assignees_outside_restricted!(list)
      end
      # Le pied N'EST le pied que si la destination est numérotée — règle
      # commune aux deux déménagements, tenue par `landing_position_for`.
      update!(parent: list, position: list.landing_position_for("Todo"))
    end
    self
  end

  # Une tâche qui change de projet ne garde que les assignés que le projet d'arrivée
  # voit (`assignable_users`, la borne de #292) : sinon un projet sur invitation
  # prévient, ou garde assignée, une personne qui n'en est pas membre. Elle la perd
  # en silence (aucune notification : un retrait n'en envoie pas), elle et ses
  # sous-tâches. Les membres restent assignés.
  def remove_assignees_outside_project!(project, allowed: project.assignable_users.ids)
    if recordable_type == "Todo"
      intruder = recordable.assignee_ids - allowed
      recordable.todo_assignments.where(user_id: intruder).destroy_all if intruder.any?
    end
    children.each { |child| child.remove_assignees_outside_project!(project, allowed: allowed) }
  end

  # Entrer dans une liste du collectif réservée à des groupes, sans changer de
  # seau : qui ne la voit pas ne garde pas la tâche.
  def remove_assignees_outside_restricted!(destination)
    return unless destination.bucket.is_a?(Library) && LibraryAccess.restricted_carrier(destination)

    remove_assignees_outside_project!(destination)
  end

  # 2026-08-28 — IMBRIQUER une tâche SOUS une autre : elle en devient une
  # sous-tâche. C'est le pendant serveur du glisser-pour-imbriquer, et c'est
  # `move_to_list!` avec une autre destination — sauf que la destination n'est
  # pas un conteneur, c'est une TÂCHE.
  #
  # Les gardes vivent ICI et pas dans le contrôleur. La leçon a déjà été payée
  # trois fois sur ce projet (#731, #771, #782) : une règle posée dans la vue ou
  # le contrôleur est une règle que l'API polymorphe et un POST forgé
  # contournent. L'écran propose, le modèle décide.
  #
  # Cinq refus, chacun pour une raison qu'on peut dire à voix haute :
  #
  #   · une tâche ne s'imbrique pas dans ELLE-MÊME ;
  #   · la profondeur est bornée à UN cran (parité Basecamp) — l'accueil doit
  #     donc être une tâche de LISTE, jamais une sous-tâche : sinon on fabrique
  #     un arbre que ni la ligne, ni le tiroir, ni l'API ne savent rendre ;
  #   · une tâche QUI PORTE des sous-tâches ne s'imbrique pas — ses enfants
  #     tomberaient au deuxième cran par la bande ;
  #   · une SÉRIE ne s'imbrique pas : c'est un planning, pas du travail (#601) ;
  #     une OCCURRENCE non plus — elle appartient à sa série, et la ranger
  #     ailleurs casserait le planning sans le dire ;
  #   · seule une tâche DE LISTE s'imbrique (son parent est un conteneur) — une
  #     sous-tâche qui change de parent, c'est `nest_under_todo!` depuis son
  #     propre porteur, pas depuis une liste.
  #
  # Inter-projet, le bucket suit toute la descendance, comme `move_to_list!`.
  def nest_under_todo!(host, actor:)
    raise ArgumentError, "seule une tâche s'imbrique" unless recordable_type == "Todo"
    raise ArgumentError, "l'accueil doit être une tâche" unless host&.recordable_type == "Todo"
    raise ArgumentError, "une tâche ne s'imbrique pas dans elle-même" if host.id == id
    raise ArgumentError, "la tâche d'accueil doit être une tâche de liste" unless
      TODO_CONTAINER_TYPES.include?(host.parent&.recordable_type)
    raise ArgumentError, "seule une tâche de liste s'imbrique" unless
      TODO_CONTAINER_TYPES.include?(parent&.recordable_type)
    raise ArgumentError, "une tâche qui porte des sous-tâches ne s'imbrique pas" if
      children.where(recordable_type: "Todo").active.exists?
    raise ArgumentError, "une série ou une occurrence ne s'imbrique pas" if
      recordable.series? || recordable.instance?

    transaction do
      if host.bucket_id != bucket_id
        reassign_bucket_to!(host.bucket)
        remove_assignees_outside_project!(host)
      else
        remove_assignees_outside_restricted!(host)
      end
      update!(parent: host, position: host.landing_position_for("Todo"))
    end
    self
  end

  # Le geste INVERSE — une sous-tâche ressort au rang de tâche, dans une liste.
  # Un geste qui ne se défait pas par son symétrique n'est pas fini : sans lui,
  # imbriquer serait une porte à sens unique, et personne n'ose une porte à sens
  # unique. La destination par défaut est la liste où vit le porteur.
  def unnest_to_list!(list, actor:)
    raise ArgumentError, "seule une sous-tâche se promeut" unless
      recordable_type == "Todo" && parent&.recordable_type == "Todo"
    raise ArgumentError, "la destination doit être une liste ou un groupe" unless
      TODO_CONTAINER_TYPES.include?(list.recordable_type)

    # On n'appelle PAS `move_to_list!` : sa première garde exige que le parent
    # de départ soit déjà un conteneur, ce qu'une sous-tâche n'est jamais. Le
    # corps est le même — c'est la garde d'entrée qui diffère.
    transaction do
      # Le seau est polymorphe (Project ou Library) : un id seul ne dit pas qu'on reste chez soi.
      if [ list.bucket_type, list.bucket_id ] != [ bucket_type, bucket_id ]
        reassign_bucket_to!(list.bucket)
        remove_assignees_outside_project!(list)
      else
        remove_assignees_outside_restricted!(list)
      end
      update!(parent: list, position: list.landing_position_for("Todo"))
    end
    self
  end

  # T-f/T-g — l'ordre implicite (created_at) devient explicite : chaque tâche
  # active de la liste reçoit sa position. Appelé à la PREMIÈRE insertion et à
  # l'arrivée d'un déplacement — jamais sur une liste qu'aucun geste n'a triée.
  def number_todo_children! = number_children!("Todo")

  def number_children!(type)
    children.where(recordable_type: type).active.order(:created_at)
            .each_with_index { |r, i| r.update_column(:position, i) }
  end

  # #647 — les types dont l'ordre d'affichage est EXPLICITE (`position,
  # created_at`, NULLS LAST). Ailleurs — un message, un document — l'ordre est
  # celui du temps ou du nom : leur poser une position ne dirait rien, et
  # renuméroter leur fratrie à chaque déménagement serait un effet de bord.
  # #738 — le GROUPE rejoint la table : ses en-têtes se réordonnent au glisser
  # dans leur liste, donc sa position est lue pour de bon (`Recording#todo_groups`
  # trie déjà `position, created_at`). Ce qui vivait en double dans
  # `TodoGroupsController#landing_position` revient ici, à sa place.
  ORDERED_CHILD_TYPES = %w[Todo Todolist TodoGroup].freeze

  # La position d'ATTERRISSAGE sous ce parent : le pied de la fratrie de ce type.
  # Une position posée parmi des NULL trierait l'arrivante en TÊTE (NULLS LAST) —
  # c'est le rouge qu'a révélé T-g. La fratrie se numérote donc d'abord, et
  # seulement si elle ne l'est pas déjà. `nil` pour un type non ordonné : la
  # colonne reste vide plutôt que de mentir sur un ordre que personne ne lit.
  def landing_position_for(type)
    return nil unless ORDERED_CHILD_TYPES.include?(type)
    number_children!(type) if children.where(recordable_type: type).active.where(position: nil).exists?
    (children.where(recordable_type: type).maximum(:position) || -1) + 1
  end

  # #648 — vers QUOI se copie chaque chose. Une tâche se copie dans une liste
  # (T-h), une liste dans un todoset. La table est ici — donc web et API la
  # lisent pareil, et un contrôleur ne devine jamais le type d'une destination
  # à partir d'un id fourni par le client.
  COPY_DESTINATION_TYPE = { "Todo" => "Todolist", "Todolist" => "Todoset" }.freeze

  # La porte unique du « copier vers… » : la destination a déjà été résolue dans
  # les recordings VISIBLES par l'appelant, on ne fait qu'aiguiller.
  def copy_into!(destination, actor:, include_comments: false)
    case recordable_type
    when "Todo"     then copy_to_list!(destination, actor: actor, include_comments: include_comments)
    when "Todolist" then copy_to_todoset!(destination, actor: actor, include_comments: include_comments)
    else raise ArgumentError, "#{recordable_type} ne se copie pas vers un parent"
    end
  end

  # #648 — copier une LISTE ENTIÈRE (VISUAL-SPEC §20, leur « Copy » de menu de
  # liste). `copy_to_project!` ne convient pas : `duplicate_into!` ne sait
  # dupliquer qu'un titre et un corps riche, quand une liste EST son contenu.
  #
  # Chaque tâche est copiée par `copy_to_list!` — la brique de T-h, pas une
  # seconde version d'elle : c'est elle qui porte échéance, groupe, notes,
  # assignés, sous-tâches et l'option commentaires, et c'est elle qui pose
  # l'ordre (chaque copie atterrit au pied de la copie de liste, donc dans
  # l'ordre de lecture de la source).
  #
  # Ce qui NE suit PAS, et pourquoi : l'ACHÈVEMENT (une copie est du travail
  # neuf — précédent T-h) et le SUIVI HILL CHART (position et couleur disent où
  # en est CE projet-ci ; les recopier ferait démarrer une liste neuve à
  # mi-colline). Rien à voir avec la template-isation (`TodolistTemplate`) : on
  # copie une liste vivante vers un todoset, pas un gabarit réutilisable.
  def copy_to_todoset!(set, actor:, include_comments: false)
    raise ArgumentError, "seule une liste se copie ainsi" unless recordable_type == "Todolist"
    raise ArgumentError, "la destination doit être un todoset" unless set.recordable_type == "Todoset"

    transaction do
      copy = Recording.compose!(bucket: set.bucket, creator: actor, parent: set,
                                 recordable: Todolist.new(**recordable.slice(:mini_project, :objective).symbolize_keys), title: title)
      TodolistAudience.copy!(self, copy)
      copy.recordable.update!(description: recordable.description.body) if recordable.description.present?
      # Fusion #648×#649 (revue de pile) — la copie TRAVERSE les groupes : les
      # tâches libres d'abord, puis chaque GROUPE (l'entité, copiée avec son
      # titre) et ses tâches. Sans ça, une liste groupée se copiait sans ses
      # tâches groupées — qui ne sont plus des enfants directs depuis l'entité.
      children.where(recordable_type: "Todo").active.order(:position, :created_at).each do |todo|
        todo.copy_to_list!(copy, actor: actor, include_comments: include_comments)
      end
      todo_groups.each do |group|
        copy_group = Recording.compose!(bucket: set.bucket, creator: actor, parent: copy,
                                          recordable: TodoGroup.new, title: group.title)
        group.children.where(recordable_type: "Todo").active.order(:position, :created_at).each do |todo|
          todo.copy_to_list!(copy_group, actor: actor, include_comments: include_comments)
        end
      end
      copy.copy_comments_from!(self, bucket: set.bucket) if include_comments
      copy.subscribe!(actor)
      copy.record_event!(actor: actor, action: "created")
      copy
    end
  end

  # Les commentaires d'une chose, recopiés sur une autre AVEC leurs auteurs
  # d'origine : c'est une copie de la discussion, pas une réécriture. Extrait de
  # `copy_to_list!`, qui faisait déjà exactement ça pour une tâche.
  def copy_comments_from!(source, bucket:)
    source.comments.each do |c|
      Recording.compose!(bucket: bucket, creator: c.creator, parent: self,
                         recordable: Comment.new(body: c.recordable.body.body))
    end
  end

  # T-h — copier une TÂCHE vers une liste (VISUAL-SPEC §17, « Copy this
  # to-do »). La copie emporte titre, échéance, groupe, assignés, notes et
  # sous-tâches actives ; les commentaires seulement si demandé — avec leurs
  # AUTEURS d'origine : c'est une copie de la discussion, pas une réécriture.
  # Une copie est une tâche NEUVE : l'achèvement ne suit pas. Même règle
  # d'atterrissage que le déplacement (pied, destination renumérotée si besoin).
  def copy_to_list!(list, actor:, include_comments: false)
    raise ArgumentError, "seule une tâche de liste se copie ainsi" unless
      recordable_type == "Todo" && TODO_CONTAINER_TYPES.include?(parent&.recordable_type)
    raise ArgumentError, "la destination doit être une liste ou un groupe" unless
      TODO_CONTAINER_TYPES.include?(list.recordable_type)

    transaction do
      list.number_todo_children! if list.children.where(recordable_type: "Todo").active.where(position: nil).exists?
      src = recordable
      copy = compose_copy(list, actor, src)
      copy.recordable.update!(notes: src.notes.body) if src.notes.present?
      # La copie ne garde que les assignés que le projet d'arrivée voit : vers un projet sur
      # invitation, un non-membre ne serait ni assigné ni prévenu (`Assigning#notify_assignee`).
      assigned = src.assignee_ids & list.assignable_users.ids
      copy.recordable.assignee_ids = assigned if assigned.any?
      children.where(recordable_type: "Todo").active.order(:position, :created_at).each_with_index do |st, i|
        Recording.compose!(bucket: list.bucket, creator: actor, parent: copy,
                           recordable: Todo.new, title: st.title, position: i)
      end
      copy.copy_comments_from!(self, bucket: list.bucket) if include_comments
      copy.subscribe!(actor)
      copy.record_event!(actor: actor, action: "created")
      copy
    end
  end

  private def compose_copy(list, actor, src)
    Recording.compose!(
      bucket: list.bucket, creator: actor, parent: list,
      recordable: Todo.new(due_on: src.due_on), title: title,
      position: (list.children.where(recordable_type: "Todo").maximum(:position) || -1) + 1
    )
  end

  # ── #1062 (ISC-960/961) — MIS EN AVANT ──────────────────────────────────────
  def spotlighted? = spotlighted_at.present?

  # Un type SANS page à lui ne peut pas être mis en avant : proposer un raccourci
  # qui ramènerait sur la page du projet — l'endroit d'où l'on vient de cliquer —
  # est pire que ne pas le proposer. La table de destination est celle qui sert
  # déjà l'activité, Everything et Hey! ; jamais une troisième résolution maison.
  def spotlightable? = EverythingHelper::DEEP_LINKED_TYPES.key?(recordable_type)

  # QUI a le droit de hisser ou de retirer. Une écriture dans le projet, au même
  # titre qu'épingler un message : membre du projet, ou admin du hub (qui
  # administre, il ne « consulte » pas). Conséquence assumée et cohérente avec
  # #1059 : un coordinateur non-membre, qui voit le projet en lecture par son
  # grant, ne met pas en avant.
  def spotlight_manageable_by?(user)
    return false if user.blank? || bucket.nil?
    # Hors projet (la bibliothèque, les tâches du collectif) : pas de page de projet où mettre en avant.
    return false unless bucket.is_a?(Project)
    bucket.member_ids.include?(user.id) ||
      Membership.exists?(user_id: user.id, hub_id: bucket.hub_id, role: "admin")
  end

  # Le geste est-il OFFERT sur cet élément, à cette personne ? C'est ce prédicat
  # que lisent l'écran (le ···), le contrôleur web et l'API — un seul droit,
  # trois lecteurs.
  def spotlightable_by?(user)
    spotlightable? && status == "active" && spotlight_manageable_by?(user)
  end

  def spotlight!(by:)
    update!(spotlighted_at: Time.current, spotlighted_by: by)
    # Trace au journal du projet, et RIEN d'autre : mettre en avant n'est pas une
    # interpellation, donc aucune notification, aucun email (ISC-964).
    record_event!(actor: by, action: "spotlighted")
    self
  end

  def unspotlight!(by:)
    return self unless spotlighted?
    update!(spotlighted_at: nil, spotlighted_by: nil)
    record_event!(actor: by, action: "unspotlighted")
    self
  end

  # ── G1 Phase 14 (ISC-1084, #1172) — CE QUE LA SPINE DOIT AU MIROIR GOOGLE ────
  #
  # Deux choses d'un événement ne vivent pas sur `ScheduleEntry` mais ICI : son
  # TITRE (`summary` côté Google) et son STATUT de cycle de vie (corbeille,
  # archive, restauration). Le déclencheur est donc posé sur `Recording`, pas
  # recopié dans les contrôleurs qui renomment ou jettent — l'écran, l'API et la
  # console passent tous par `update!`.
  # La CRÉATION passe par ici, et pas par le `after_save_commit` de l'entrée : à
  # ce moment-là l'entrée est écrite mais son recording ne l'est pas encore,
  # donc elle ne sait ni dans quel hub elle vit ni si la bascule y est allumée.
  # Ici, tout est en place.
  after_create_commit :push_new_schedule_entry_to_google
  after_update_commit :mirror_schedule_entry_to_google

  private def push_new_schedule_entry_to_google
    return unless recordable_type == "ScheduleEntry"

    entry = recordable
    return if entry.nil?

    # On POSE le lien retour avant d'appeler : l'entrée a été validée puis
    # écrite AVANT ce recording, si bien que son association `recording` a pu
    # être mise en cache à `nil` en chemin. Sans cette ligne, l'entrée ne sait
    # pas dans quel hub elle vit — donc ne consulte pas la bascule, donc ne
    # pousse jamais à la création. Même geste que `Recording.compose!`.
    entry.association(:recording).target = self
    entry.enqueue_google_calendar_sync
  end

  # ATTENTION au filtre : `has_one :recording, touch: true` fait que TOUTE
  # écriture sur l'entrée touche ce recording, donc déclenche ce crochet. Sans
  # le filtre sur les colonnes, démarrer une réunion enfilerait deux poussées
  # (celle de l'entrée, et celle de sa touche) au lieu d'une. Et surtout : pas
  # de `previously_new_record?` ici — il reste vrai sur l'objet en mémoire après
  # sa création, si bien que la première touche rejouerait la création.
  private def mirror_schedule_entry_to_google
    return unless recordable_type == "ScheduleEntry"
    return unless saved_change_to_title? || saved_change_to_status?

    entry = recordable
    return if entry.nil?

    # À la corbeille ou aux archives, l'événement quitte l'agenda des invités :
    # le garder là-bas ferait venir des gens à une réunion qui n'existe plus.
    # Restauré, il y revient — la poussée le recrée, `google_event_id` ayant été
    # oublié à la suppression.
    if saved_change_to_status? && status != "active"
      entry.enqueue_google_calendar_sync(action: "delete")
    else
      entry.enqueue_google_calendar_sync
    end
  end

  def archive! = update!(status: "archived", archived_at: Time.current)
  # #601 — jeter une SÉRIE de to-dos emmène ses occurrences futures non
  # accomplies : elles n'étaient qu'une projection du planning qu'on vient de
  # jeter. Les occurrences passées et les accomplies restent — c'est du travail
  # réel, pas une projection. Posé ici et non au contrôleur : la corbeille se
  # prend par la liste, par la fiche, par la spine et par la recherche.
  def trash!
    return trash_with_children! if recordable.class.try(:trashes_children?)
    update!(status: "trashed", trashed_at: Time.current)
    TodoSeries.new(recordable).trash_future_instances! if recordable.is_a?(Todo) && recordable.series?
    self
  end

  def restore! = update!(status: "active", archived_at: nil, trashed_at: nil)

  # MISE À LA CORBEILLE EN BLOC — pour les recordables dont les enfants n'ont
  # pas de vie propre (`trashes_children?`), une zone de plantation en tête.
  #
  # MESURÉ, et pas supposé : `trash!` seul laisse les enfants ACTIFS sous un
  # parent en corbeille. Les additions du projet, elles, retombent bien à zéro —
  # elles partent des patches actifs. Ce qui reste faux, c'est la spine : une
  # ligne de composition et trois marqueurs restaient `active`, donc présents à
  # la recherche, à l'activité et au listing de l'API, **et absents de la
  # corbeille** — invisibles à qui voudrait les restaurer ou les purger.
  #
  # Même idiome que `archive_with_children!` : le `trashed_at` commun est ce qui
  # rend la restauration exacte plus tard, sans table de suivi.
  def trash_with_children!(at: Time.current)
    transaction do
      children.active.each { |child| child.update!(status: "trashed", trashed_at: at) }
      update!(status: "trashed", trashed_at: at)
    end
    self
  end

  # Symétrique : ne reviennent que les enfants partis AU MÊME instant.
  def restore_with_trashed_children!
    stamp = trashed_at
    transaction do
      children.where(status: "trashed", trashed_at: stamp).each(&:restore!) if stamp
      restore!
    end
  end

  # ISC-363 — archivage EN BLOC (une colonne emmène ses cartes, un dossier ses
  # documents…). Le parent et les enfants qui partent avec lui portent le MÊME
  # `archived_at` : c'est ce qui rend la restauration exacte plus tard, sans
  # table de suivi ni colonne supplémentaire.
  def archive_with_children!(at: Time.current)
    transaction do
      children.active.each { |child| child.update!(status: "archived", archived_at: at) }
      update!(status: "archived", archived_at: at)
    end
  end

  # Restauration symétrique : ne reviennent que les enfants archivés AU MÊME
  # instant que le parent. Un enfant archivé séparément, avant, garde son propre
  # sort — le restaurer serait une décision qu'on n'a pas prise pour lui.
  def restore_with_children!
    stamp = archived_at
    transaction do
      children.where(status: "archived", archived_at: stamp).each(&:restore!) if stamp
      restore!
    end
  end
end
