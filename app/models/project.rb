class Project < ApplicationRecord
  has_rich_text :description
  KINDS = %w[design academy circle hq builder].freeze
  # #731 — `hq` ne se choisit pas : le QG naît de `Hub#ensure_hq!`, unique par hub.
  # C'est en l'exposant au formulaire que six « QG » sont nés dans le hub 1.
  # ISC-1131 — `builder` non plus : le projet du Terranova Builder est un
  # singleton GLOBAL, composé par `Project.builder` dans le hub produit. Ni
  # l'écran ni l'API n'en fabriquent un second (`POST /api/v1/projects` avec
  # `kind: builder` → 422).
  CREATABLE_KINDS = (KINDS - %w[hq builder]).freeze
  # Michael, 2026-10-28 — le formulaire « Nouveau projet » de Projecto ne propose
  # plus « Formation » : une session naît depuis Academy (`return_to=academio`),
  # qui fige le type. L'API garde CREATABLE_KINDS.
  FORM_KINDS = (CREATABLE_KINDS - %w[academy]).freeze
  ACCESSES = %w[invite_only all_access].freeze

  # ISC-1072 (#1170) — le refus d'écriture sur un projet qu'on ne fait que LIRE.
  # Levée par `ProjectWriteGuarded`, traduite en 403 `read_only_project` par
  # l'API et en `head :forbidden` par l'écran. Nommée plutôt que générique : un
  # client qui la reçoit sait que le projet existe, qu'il a le droit de le lire,
  # et qu'il lui manque l'appartenance — pas qu'il s'est trompé d'identifiant.
  class ReadOnlyAccess < StandardError
    attr_reader :project

    def initialize(project = nil)
      @project = project
      super(project ? "projet en lecture seule : #{project.name}" : "projet en lecture seule")
    end
  end
  STATUSES = %w[active archived trashed].freeze

  # 1176 — outils proposés au picker de création (parité Basecamp). Le formulaire les
  # coche TOUS par défaut : un projet créé sans toucher au picker les reçoit tous.
  # C'est donc aussi l'outillage par défaut de la création par l'API (#344) — la liste
  # vit ici pour que le web et l'API ne puissent pas diverger. Les libellés affichés
  # viennent de `ui.tool_*` ; ces valeurs ne servent qu'à ordonner la liste.
  # Le catalogue complet des outils qu'un projet peut recevoir à sa création.
  CATALOGUE_TOOLS = {
    "message_board" => "Tableau de messages", "todoset" => "Tâches", "card_table" => "Tableau de cartes",
    "vault" => "Docs et fichiers", "schedule" => "Calendrier", "campfire" => "Chat",
    "questionnaire" => "Check-ins"
  }.freeze
  # Ce qu'on propose VRAIMENT, dérivé du masquage (`Tool::UNINSTALLABLE_KINDS`)
  # plutôt que recopié. Une seconde liste écrite à la main dériverait de la
  # première au premier changement, et l'API réinstallerait tranquillement ce
  # que l'écran vient de masquer.
  # Le Chat n'y est plus (`Tool::OFF_DOCK_KINDS`, Michael 2026-10-05) : un projet
  # neuf naît SANS chat, et on l'active depuis le bouton « Chat » du projet.
  PICKABLE_TOOLS = CATALOGUE_TOOLS.except(*Tool::UNINSTALLABLE_KINDS, *Tool::OFF_DOCK_KINDS).freeze
  DEFAULT_TOOLS = PICKABLE_TOOLS.keys.freeze

  # #1025 — la même liste, moins ce que CE hub a désactivé. Le picker de création
  # (web et API) passe par ici : sans ça, un projet neuf naîtrait équipé d'un
  # outil que le hub vient d'éteindre, invisible dès sa première seconde.
  def self.pickable_tools(hub = Current.hub) = PICKABLE_TOOLS.except(*Tool.disabled_kinds_for(hub))
  def self.default_tools(hub = Current.hub) = pickable_tools(hub).keys

  # ISC-596 — parité « Project icons, avatars, and logos » : un projet PEUT porter
  # une image (icône/logo), affichée partout où le projet apparaît (carte, en-tête,
  # menu de saut). Sans image, la pastille d'initiale colorée par pôle RESTE le
  # défaut — l'image est un choix par projet, jamais une obligation. Mêmes gardes
  # que l'avatar utilisateur (#76) : formats d'image connus, 5 Mo max.
  has_one_attached :icon
  ICON_CONTENT_TYPES = %w[image/png image/jpeg image/webp image/gif].freeze
  ICON_MAX_BYTES = 5.megabytes
  validate :icon_must_be_a_reasonable_image

  # Variante carrée servie par shared/_project_icon (construite PARESSEUSEMENT au
  # rendu, comme User#avatar_variant). 128 px pour des postes d'affichage ~64 px
  # et moins : le double sert les écrans denses sans livrer l'original.
  def icon_variant = icon.variant(resize_to_fill: [ 128, 128 ])

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :creator, class_name: "User"
  belongs_to :folder, optional: true
  has_many :subsidies, dependent: :nullify # priorité 6 — le subside qui finance le projet
  belongs_to :pole, optional: true

  # Phase 6b.2 — référentiels Academy hub-scopés, calqués sur le legacy : FK NULLABLE
  # (n'ont de sens que pour kind: academy, mais rien n'est imposé aux autres kinds).
  # Défaut de conception ASSUMÉ et réversible. Isolation hub garantie plus bas
  # (validation `training_refs_in_same_hub`) : un projet ne peut pointer un
  # référentiel d'un autre hub, même via l'API (enforcement au niveau modèle).
  belongs_to :training_type, optional: true
  belongs_to :training_location, optional: true

  has_many :project_memberships, dependent: :destroy
  # #1021 (ISC-860) — les groupes du hub LIÉS à ce projet. Ils ne remplacent pas
  # les appartenances : ils les produisent et les retirent (voir ProjectGroup).
  has_many :project_groups, dependent: :destroy
  has_many :linked_groups, through: :project_groups, source: :group
  # V1.x T4 (D8) — les porteurs d'un projet design (Contacts du CRM).
  has_many :project_holders, dependent: :destroy
  has_many :holder_contacts, through: :project_holders, source: :contact
  has_many :members, through: :project_memberships, source: :user

  # ── #876 — QUI PEUT-ON DÉSIGNER dans ce projet ? ─────────────────────────────
  #
  # Michael, 2026-08-24 : sur un événement du « Calendrier Semisto », le seul
  # organisateur proposé était NOVA. Ce n'était pas un défaut du composant : les
  # candidats étaient `bucket.members`, et ce projet-là n'a aucun membre humain —
  # Nova, elle, est membre de TOUS les projets. Le symptôme était la conséquence
  # exacte de l'état des données.
  #
  # Deux règles, et chacune répare un cul-de-sac distinct :
  #
  #   • **jamais Nova.** Un organisateur reçoit un rappel J-5 et s'engage ; une
  #     IA ne fait ni l'un ni l'autre. Le dépôt sait déjà écarter les comptes non
  #     humains (`select(&:human?)`, écran des projets du hub) — la règle
  #     manquait ici. Elle vaut aussi pour les PARTICIPANTS : un participant est
  #     quelqu'un qu'on prévient et qu'on compte, et Nova n'est ni prévenue ni
  #     comptée. Son appartenance aux projets n'est pas remise en cause pour
  #     autant : on change ce qu'on PROPOSE, pas qui est membre.
  #
  #   • **jamais vide.** Un projet `all_access` est visible de tout le hub :
  #     borner ses candidats à une liste d'adhésions qui n'accorde rien serait
  #     arbitraire. Et un projet sans aucun membre humain rendrait l'écran
  #     inutilisable — on retombe alors sur les humains du hub, plutôt que de
  #     laisser un menu vide. La liste n'est jamais vide pour qui peut éditer.
  def people_candidates
    humains = members.select(&:human?)
    return humains.sort_by(&:display_name) if humains.any? && access != "all_access"

    hub.users.where(kind: "human").par_nom.to_a
  end
  has_many :project_visits, dependent: :delete_all

  # ISC-148 — « les personnes qui ont demandé à être prévenues de ce projet ».
  # Ce choix vit déjà dans `project_memberships.notify`, réglable par chacun
  # depuis l'écran Personnes ; il n'existait simplement aucune façon de le lire.
  # Ce n'est ni « tous les membres » — Nova est membre de CHAQUE projet, et
  # annoncer trois abonnés à deux humains ferait mentir le bloc — ni les abonnés
  # du recording, qui sur un document qu'on est en train d'écrire se réduisent à
  # son auteur, donc à personne une fois l'auteur retiré.
  has_many :notified_project_memberships, -> { where(notify: true) },
           class_name: "ProjectMembership", inverse_of: :project, dependent: nil
  has_many :notified_members, -> { where(kind: "human").order(:id) },
           through: :notified_project_memberships, source: :user
  has_many :recordings, foreign_key: :bucket_id, dependent: :destroy
  has_many :tools, dependent: :destroy
  # #807 — déclarées pour que la PURGE puisse aboutir. Aucun chemin ne détruisait
  # un projet jusqu'ici, si bien que ces trois clés étrangères n'étaient couvertes
  # par aucun `dependent` : le premier `destroy` aurait levé une violation de FK.
  # Le journal d'activité et les catégories de messages appartiennent au projet et
  # partent avec lui ; la compta, elle, ne part JAMAIS — c'est `purgeable?` qui la
  # protège, en refusant la purge plutôt qu'en la déliant.
  has_many :events, foreign_key: :bucket_id, dependent: :delete_all, inverse_of: :bucket
  has_many :message_categories, foreign_key: :bucket_id, dependent: :delete_all, inverse_of: :bucket
  has_many :expenses, dependent: :restrict_with_error
  # Academy — les codes promo activés pour cette activité (le code, lui, est au hub).
  has_many :promo_code_activities, dependent: :delete_all
  # Semisto Experience — la date et la proposition dont cette session est née.
  has_one :experience_slot, dependent: :nullify
  has_many :experience_broadcasts, dependent: :destroy
  has_many :training_messages, dependent: :destroy # 2026-10-24 — emails aux participant·es
  has_many :workflow_runs, dependent: :delete_all # 2026-10-28 — échéances du workflow de la session
  has_many :experience_relays, dependent: :destroy
  # Le pot de CE projet (Semisto Experience, étape 7) : les clôtures qui lui
  # versent une part, et les répartitions qui le désignent.
  has_many :pot_closings, class_name: "ContributionClosing", foreign_key: :pot_project_id, dependent: :nullify, inverse_of: :pot_project
  has_many :pot_share_rules, class_name: "ExperienceShareRule", foreign_key: :pot_project_id, dependent: :nullify, inverse_of: :pot_project
  has_many :experience_proposals, dependent: :nullify
  has_many :expense_allocations, dependent: :restrict_with_error
  has_many :revenues, dependent: :restrict_with_error
  has_many :revenue_allocations, dependent: :restrict_with_error
  # La clôture du bilan et son partage entre les pots (2026-10-07).
  has_one :contribution_closing, dependent: :destroy
  has_many :needle_updates, dependent: :destroy
  has_one :nova_sharing_rule, dependent: :destroy
  has_many :nova_usage_events, dependent: :nullify # ISC-105 (keep cost record if project deleted)

  # Projects opted in to the cross-hub Nova network (ISC-33).
  scope :network_shared, -> { joins(:nova_sharing_rule) }

  def shared_to_nova_network? = nova_sharing_rule.present?

  def current_needle = needle_updates.order(:created_at).last

  # Persists the (column, position) layout of the project's tools after a
  # drag-and-drop on the project home. Each entry is { id:, column:, position: }.
  # Only THIS project's tools are touched (scoped lookup), so a forged id
  # pointing at another project's tool is silently ignored. Au modèle depuis la
  # parité interface ↔ API : l'écran et `PATCH /api/v1/projects/{id}/tools/reorder`
  # posent la même disposition par la même porte.
  def apply_tools_layout!(entries)
    entries = Array(entries).map { |e| e.respond_to?(:to_unsafe_h) ? e.to_unsafe_h : e.to_h }
                            .map(&:with_indifferent_access)
    by_id = tools.where(id: entries.map { |e| e[:id] }).index_by(&:id)

    Tool.transaction do
      entries.each do |entry|
        tool = by_id[entry[:id].to_i]
        next unless tool

        tool.update!(column: entry[:column].to_i, position: entry[:position].to_i)
      end
    end
  end

  # ── LES ONGLETS DU PROJET (Michael, 2026-10-28) ─────────────────────────────
  #
  # La page du projet ne pose plus une grille de cartes d'outils : on navigue
  # par onglets (Calendrier, To-dos, Tableau de messages, Docs…). L'ordre,
  # l'affichage et le nom de chaque onglet se règlent dans « Réglages du
  # projet ». Un onglet EST un outil installé : `position` porte l'ordre,
  # `enabled` l'affichage, `name` le renommage — aucune colonne de plus.
  #
  # Les outils qui ne se règlent pas ici sont ceux qui n'avaient déjà pas de
  # tuile : masqués par le produit ou le hub, le Chat (son bouton de barre),
  # le Calendrier (le calendrier du hub, `Tool::OFF_TAB_KINDS`),
  # et dans un projet design la Palette, la Conception et ce qui a rejoint le
  # Designer.
  def settings_tools(hub = self.hub)
    masques = Tool.hidden_kinds_for(hub) + Tool::OFF_DOCK_KINDS + Tool::OFF_TAB_KINDS
    masques += DESIGN_HIDDEN_DOCK_TOOLS if design?
    tools.tab_ordered.where.not(kind: masques)
  end

  def tab_tools(hub = self.hub) = settings_tools(hub).where(enabled: true)

  # Pose, d'un seul geste, l'ordre, l'affichage et le nom des onglets. Chaque
  # entrée vaut `{ id:, name:, enabled: }`, DANS L'ORDRE VOULU. Un id qui n'est
  # pas un onglet de ce projet est ignoré (même garde que `apply_tools_layout!`).
  # Le nom vidé retombe sur le défaut du hub (`Tool#update_instance`).
  def apply_tabs!(entries)
    entries = Array(entries).map { |e| e.respond_to?(:to_unsafe_h) ? e.to_unsafe_h : e.to_h }
                            .map(&:with_indifferent_access)
    by_id = settings_tools.index_by(&:id)

    Tool.transaction do
      entries.each_with_index do |entry, index|
        tool = by_id[entry[:id].to_i]
        next unless tool

        attrs = { "enabled" => ActiveModel::Type::Boolean.new.cast(entry[:enabled]) || false }
        attrs["name"] = entry[:name] if entry.key?(:name)
        tool.assign_attributes(column: 0, position: index)
        tool.update_instance(attrs) || raise(ActiveRecord::RecordInvalid, tool)
      end
    end
  end

  # Install a tool on the project (creating its root recording where relevant).
  # Le nom par défaut vient du HUB (« Rename project tools ») et non plus d'une
  # clé i18n figée : c'est ainsi qu'un hub qui préfère « Annonces » à « Tableau
  # de messages » l'obtient sur ses prochains projets.
  def install_tool!(kind:, creator:, name: nil, url: nil)
    root =
      case kind
      when "message_board"
        Recording.compose!(bucket: self, creator: creator, recordable: MessageBoard.new, title: name.presence || hub.tool_name_for("message_board"))
      when "todoset"
        Recording.compose!(bucket: self, creator: creator, recordable: Todoset.new, title: name.presence || hub.tool_name_for("todoset"))
      when "card_table"
        table = Recording.compose!(bucket: self, creator: creator, recordable: CardTable.new, title: name.presence || hub.tool_name_for("card_table"))
        %w[triage normal not_now done].each_with_index do |kind, i|
          Recording.compose!(bucket: self, creator: creator, parent: table,
            recordable: CardColumn.new(kind: kind), title: I18n.t("card_columns.kinds.#{kind}"), position: i)
        end
        table
      when "vault"
        Recording.compose!(bucket: self, creator: creator, recordable: Vault.new, title: name.presence || hub.tool_name_for("vault"))
      when "schedule"
        Recording.compose!(bucket: self, creator: creator, recordable: Schedule.new, title: name.presence || hub.tool_name_for("schedule"))
      when "questionnaire"
        Recording.compose!(bucket: self, creator: creator, recordable: Questionnaire.new, title: name.presence || hub.tool_name_for("questionnaire"))
      when "campfire"
        Recording.compose!(bucket: self, creator: creator, recordable: Campfire.new, title: name.presence || hub.tool_name_for("campfire"))
      when "inbox"
        Recording.compose!(bucket: self, creator: creator, recordable: Inbox.new, title: name.presence || hub.tool_name_for("inbox"))
      when "participant_list"
        Recording.compose!(bucket: self, creator: creator, recordable: ParticipantList.new, title: name.presence || hub.tool_name_for("participant_list"))
      when "palette"
        Recording.compose!(bucket: self, creator: creator, recordable: Palette.new, title: name.presence || hub.tool_name_for("palette"))
      when "plan"
        # D15 — l'outil s'appelle toujours « plan », son recordable est la scène Concept.
        Recording.compose!(bucket: self, creator: creator, recordable: Concept.new, title: name.presence || hub.tool_name_for("plan"))
      when "retrospective"
        Recording.compose!(bucket: self, creator: creator, recordable: RetrospectiveBoard.new, title: name.presence || hub.tool_name_for("retrospective"))
      when "reporting"
        nil # reporting is an aggregate view, no root recording
      end
    # #825 — les réglages de l'instance sont décidés AVANT sa création, parce que
    # l'un d'eux (l'abonnement d'office au Chat) décide de ce qui se passe à
    # l'installation. Voir `default_tool_settings`.
    settings = default_tool_settings(kind)

    # #795 — un Chat installé abonne les membres du projet. Chez Basecamp,
    # l'appartenance au salon SUIT l'appartenance au projet ; chez nous un salon
    # dont personne n'avait cliqué la cloche restait muet pour toujours. La
    # cloche garde son rôle : c'est l'opt-out individuel, pas l'inscription.
    # Nova exclue : elle est membre de tout projet (`ensure_nova_membership`) et
    # n'a pas de barre de notifications à lire — elle répond quand on la cite.
    #
    # #825 — sauf pour un SECOND salon : chez Basecamp, un Chat au-delà du
    # premier n'inclut pas tout le monde d'office. On ne saute donc l'abonnement
    # que si le réglage de CETTE instance le dit.
    if kind == "campfire" && root && settings["auto_subscribe"] != false
      root.bucket.members.reject(&:ai?).each { |membre| root.subscribe!(membre) }
    end

    tools.create!(kind: kind, name: name, position: (tools.maximum(:position) || -1) + 1, root_recording: root,
                  url: url, settings: settings)
  end

  # ── LE CHAT DU PROJET (Michael, 2026-10-05) ──────────────────────────────────
  #
  # Le Chat n'est plus une tuile du dock : c'est un réglage du projet, « activé »
  # ou « désactivé », et une liste de salons qui s'ouvrent dans la Messagerie.
  # Pas de colonne nouvelle : l'état se LIT sur les outils Chat eux-mêmes, parce
  # que `tools.enabled` est déjà ce que la Messagerie consulte pour savoir quels
  # salons comptent (`Campfire.ids_for_member`). Une seconde source de vérité
  # aurait pu dire « activé » ici et « absent » là-bas.

  # Les salons du projet, dans l'ordre du dock, racine vivante seulement : un
  # salon à la corbeille n'a pas de page où mener.
  def salons
    tools.where(kind: "campfire").ordered.includes(:root_recording)
         .select { |t| t.root_recording&.recordable_type == "Campfire" && t.root_recording.status == "active" }
  end

  # « Le chat est activé » = au moins un salon allumé.
  def chat_enabled? = salons.any?(&:enabled)

  # Activer rallume tous les salons du projet. Un projet qui n'en a jamais eu
  # reçoit le sien, « Général » — Michael : « Oui » à la création automatique.
  # Le nom n'est pas celui du projet : la Messagerie accole déjà le titre du
  # salon au nom du projet quand il y en a plusieurs (« QG · Général »).
  def enable_chat!(creator:)
    existants = salons
    if existants.any?
      existants.each { |t| t.update!(enabled: true) unless t.enabled }
    else
      install_tool!(kind: "campfire", name: I18n.t("ui.chat_salon_general"), creator: creator)
    end
  end

  # Désactiver éteint tous les salons — rien n'est détruit, les lignes restent,
  # et les rallumer rend le chat tel qu'il était.
  def disable_chat!
    tools.where(kind: "campfire", enabled: true).find_each { |t| t.update!(enabled: false) }
  end

  # #825 — le défaut d'une instance NEUVE, quand il dépend de ce qui est déjà
  # installé. Le seul cas aujourd'hui : le second Chat d'un projet n'abonne
  # personne d'office (parité Basecamp). Écrit EXPLICITEMENT dans `settings`
  # plutôt que déduit à la lecture — sinon retirer le premier salon changerait
  # rétroactivement le comportement du second, sans que personne n'ait rien
  # demandé. Le réglage reste modifiable depuis l'écran de l'outil.
  def default_tool_settings(kind)
    return { "auto_subscribe" => false } if kind == "campfire" && tools.exists?(kind: "campfire")

    {}
  end

  validates :name, presence: true
  validates :kind, inclusion: { in: KINDS }
  validates :access, inclusion: { in: ACCESSES }
  validates :status, inclusion: { in: STATUSES }
  # #731 — au plus UN QG par hub (ISC-38), au niveau modèle : les gardes
  # contrôleur seules sont contournables par l'API polymorphe (leçon spine).
  # L'index unique partiel `index_projects_single_hq_per_hub` double la garde en DB.
  validate :single_hq_per_hub, if: :hq?
  # ISC-1131 — et au plus UN projet builder, tous hubs confondus. L'index partiel
  # unique `index_projects_single_builder` double la garde en DB.
  validate :single_builder, if: :builder?
  # Même raison que le QG : le projet builder ne s'archive ni ne se jette. Il
  # porte TOUTES les demandes du réseau, et l'index unique interdit d'en faire
  # naître un second — un builder corbeillé serait un Builder amputé sans sortie.
  validate :builder_reste_actif, if: :builder?

  # #904 — et il reste ACTIF. `projects#update` accepte `status` (le menu ••• y
  # poste « Archiver ») et écrit par `update`, pas par `archive!` : une garde
  # posée sur la seule méthode aurait laissé le PATCH passer. La validation,
  # elle, couvre toutes les portes — web, API, console, import.
  validate :hq_reste_actif, if: :hq?

  # Un pôle vient du MÊME hub que le projet — isolation stricte. Ni l'écran
  # (`projects#update` permet `pole_id` brut) ni l'API ne le vérifiaient. Posé
  # seulement quand le pôle CHANGE : un projet déjà mal rattaché reste
  # modifiable pour tout le reste.
  validate :pole_du_meme_hub, if: -> { pole_id.present? && will_save_change_to_pole_id? }

  def pole_du_meme_hub
    errors.add(:pole_id, :invalid) unless Pole.where(id: pole_id, hub_id: hub_id).exists?
  end

  # #744 — le QG est TOUJOURS accessible à tout le hub. C'est ce qui le définit :
  # l'Agenda et le fil du hub y vivent, un QG « sur invitation » n'aurait pas de
  # sens et ferait disparaître le calendrier du hub pour tout le monde sauf ses
  # « membres ».
  #
  # L'invariant est posé AU MODÈLE, pas au contrôleur : `projects#update` permet
  # `:access` (le formulaire d'édition le propose), et l'issue supposait le PATCH
  # déjà gardé — il ne l'était pas. Un `PATCH /projects/<qg>` avec
  # `project[access]=invite_only` passait. Ici, toute porte est couverte : web,
  # API, console, import.
  # ISC-1131 — le projet builder suit la MÊME règle : « sur invitation » n'aurait
  # aucun sens pour un projet dont personne n'est membre et que tout le réseau
  # lit. Une seule déclaration pour les deux : `set_callback` déduplique par
  # filtre, et deux `before_validation :force_hq_all_access` de suite ne laissent
  # vivre que la CONDITION du second — le QG y avait perdu sa garde.
  before_validation :force_hq_all_access, if: -> { hq? || builder? }

  def force_hq_all_access
    self.access = "all_access"
  end

  def single_hq_per_hub
    return unless hub && Project.where(hub_id: hub_id, kind: "hq").where.not(id: id).exists?
    errors.add(:kind, "hq est déjà pris : un seul QG par hub")
  end

  # ISC-1131 — pas de scope par hub ici, et c'est le point : le produit est
  # unique, donc son projet l'est aussi, dans tout le réseau.
  def single_builder
    return unless Project.where(kind: "builder").where.not(id: id).exists?
    errors.add(:kind, I18n.t("errors.project.builder_unique"))
  end

  def builder_reste_actif
    return if status == "active"

    errors.add(:status, I18n.t("errors.project.builder_protected"))
  end

  def hq_reste_actif
    return if status == "active"

    errors.add(:status, I18n.t("errors.project.hq_protected"))
  end

  # Isolation stricte inter-hubs (ISC-204) : le type d'activité et le lieu choisis
  # doivent appartenir au MÊME hub que le projet. Enforcement au niveau modèle (pas
  # seulement dans le select de l'UI) — l'API polymorphe et l'import passent aussi
  # par là. Nil est valide (FK optionnelle).
  validate :training_refs_in_same_hub
  # Durcissement : l'album photos d'une activité est une adresse http(s) (le
  # portail en fait un lien), comme celui d'une séance (ScheduleEntry).
  include UrlWeb
  url_web :photo_album_url

  # ISC-83 — Nova (the AI teammate) is auto-added to every project at creation, so she
  # is pingable by any member and can read the project's Docs & Files (ISC-95/96/102).
  # An admin can remove her afterwards; the callback only runs on create, so a removal
  # sticks. Idempotent (find_or_create_by) — explicit Nova-adds elsewhere stay safe.
  after_create :ensure_nova_membership

  scope :active, -> { where(status: "active") }
  scope :trashed, -> { where(status: "trashed") } # #807

  # La liste des projets de la RECHERCHE (écran v1 `SearchController`, section « Projets »,
  # puces et saut) : actifs, jamais un gabarit, et seulement ceux que `user` peut lire dans
  # `hub` (admin du hub : tous ; sinon ouverts à tous, ou dont il est membre). Une seule
  # règle, partagée par la v1 et l'écran React.
  scope :consultables_en_recherche, ->(user, hub) {
    base = in_hub(hub).active.where(is_template: false).order(:name)
    next base if user && Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")

    base.where("projects.access = 'all_access' OR projects.id IN (?)",
               ProjectMembership.where(user_id: user&.id).select(:project_id))
  }
  scope :in_hub, ->(hub) { where(hub: hub) }

  # ── #893 — les projets de DÉMONSTRATION ─────────────────────────────────────
  #
  # Ils vivent dans le hub réel, se voient sur les écrans réels, et c'est le but :
  # une démo se joue sur l'application, pas sur une maquette. Ce qu'ils ne doivent
  # PAS faire, c'est entrer dans un agrégat métier — un projet de formation fictif
  # qui gonfle le CA de Semisto serait pire qu'une démo ratée.
  #
  # D'où deux scopes et pas un : `demos` sert au retrait (« qu'est-ce que je
  # démonte ? »), `hors_demo` sert aux agrégats (« qu'est-ce que je compte ? »).
  # Les écrans de CONSULTATION, eux, n'en appellent aucun : la démo doit s'y voir.
  scope :demos, -> { where(demo: true) }
  scope :hors_demo, -> { where(demo: false) }

  # ── #995 — « activité annulée », UNE définition ─────────────────────────────
  #
  # Le statut vivait en Ruby, recopié dans trois fichiers, et en SQL nulle part :
  # aucune des huit requêtes qui listent des séances ne le regardait. Un cursus
  # annulé continuait donc de peupler le widget « Prochaines sessions », le
  # Planning, le calendrier du hub, son flux iCal — et, plus cher que tout, les
  # rappels partaient quand même aux participants et aux animateurs.
  #
  # La définition est ICI, une fois, en SQL. `Recording.not_in_cancelled_activity`
  # s'y adosse et devient le point de passage de TOUTES les listes de séances :
  # la prochaine surface qui listera des séances s'y branche, elle ne recopie pas
  # un `where`. Le prédicat `academy_cancelled?` est la même règle côté Ruby.
  #
  # Borné à `kind: academy` : un projet ordinaire porte un `academy_status` par
  # défaut de colonne, il n'est jamais « annulé » au sens Academy.
  scope :academy_cancelled, -> { where(kind: "academy", academy_status: "cancelled") }
  scope :not_academy_cancelled, -> { where.not(id: academy_cancelled.select(:id)) }
  # Les projets qui PARLENT calendrier : outil schedule installé et allumé
  # (bascule #616). Le calendrier global ne liste qu'eux — éteindre le
  # calendrier d'un projet le retire aussi de l'écran cross-projet.
  scope :with_calendar, -> { joins(:tools).merge(Tool.visible.where(kind: "schedule")).distinct }

  # ISC-1340 (#1273) — OÙ L'ON PEUT CRÉER UN ÉVÉNEMENT depuis le calendrier
  # général : appartenance (`accessible_to`), ACTIF, hors gabarit, Calendrier
  # allumé. Au modèle depuis la parité interface ↔ API : le composer de l'écran
  # et `POST /api/v1/calendar/events` visent la même liste.
  def self.calendar_targets_for(user, hub) = accessible_to(user, hub).active.where(is_template: false).with_calendar

  # Où un ÉVÉNEMENT peut être déplacé (v1 `shared/_recording_management`, #731) :
  # les cibles du Calendrier hors Builder et hors projet actuel, et l'Agenda du
  # hub (le QG) EN TÊTE s'il est actif, écrit par la personne et différent du
  # projet actuel, même sans outil Calendrier (le déplacement l'installe).
  def self.event_move_targets_for(user, hub, excluding:)
    cibles = calendar_targets_for(user, hub).where.not(id: excluding).where.not(kind: "builder").order(:name).to_a
    qg = hub.hq_project
    return cibles unless qg && qg.status == "active" && qg.id != excluding && qg.writable_by?(user)

    [ qg ] + (cibles - [ qg ])
  end

  # OÙ UNE TÂCHE PEUT NAÎTRE d'un geste rapide (« Mes tâches » #1683, la tâche
  # d'une réunion 2026-11-11) : projets que je peux écrire, actifs, hors
  # gabarit, hors design (#1681), outil Tâches allumé. Les miens et ceux
  # ouverts à tout le hub : un admin, qui « accède » à tout, n'a pas à faire
  # défiler deux cents projets pour poser une ligne.
  def self.task_targets_for(user, hub)
    accessible_to(user, hub).active.where(is_template: false).where.not(kind: "design")
      .where("projects.access = 'all_access' OR projects.id IN (?)",
             ProjectMembership.where(user_id: user.id).select(:project_id))
      .where(id: Tool.enabled.where(kind: "todoset").select(:project_id))
      .includes(:pole).order(:name)
  end

  # ISC-374 — les projets du hub que cet utilisateur a le droit d'ouvrir : les
  # `all_access`, ceux dont il est membre, et TOUS s'il est admin du hub. La règle
  # vivait dupliquée — en SQL dans `Recording.visible_to`, en Ruby dans
  # `Api::V1::ProjectsController#visible?` — et l'API de la spine ne consommait ni
  # l'une ni l'autre. Elle est ici, une fois, en SQL : `Recording.visible_to` s'y
  # adosse, les contrôleurs aussi. Tolère `user` nil (jeton sans porteur résolu).
  # #807 — un projet À LA CORBEILLE n'est accessible à PERSONNE, pas même à un
  # admin du hub : il ne se retrouve que par l'Adminland, qui interroge la
  # corbeille directement. L'exclusion est posée ICI et nulle part ailleurs,
  # parce que `Recording.visible_to` s'adosse à ce scope : ses recordings
  # quittent donc la recherche, La totale, l'API et les cibles de déplacement
  # d'un seul geste — « ses recordings avec lui », sans une seconde règle à
  # tenir. (Le statut `archived`, lui, reste accessible : archiver range, ça ne
  # jette pas — chaque appelant qui veut des projets ACTIFS ajoute `.active`,
  # comme le fait déjà le sélecteur de pointage.)
  scope :accessible_to, ->(user, hub) {
    scope = in_hub(hub).where.not(status: "trashed")
    next scope if user && Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")
    scope.where("projects.access = 'all_access' OR projects.id IN (?)",
                ProjectMembership.where(user_id: user&.id).select(:project_id))
  }

  # #1059 (ISC-948/952) — LA VISIBILITÉ DE COORDINATION DU DESIGN.
  #
  # Design Labs est l'écran qu'on ouvre en réunion opérationnelle pour voir où en
  # sont les chantiers. Relevé en prod le 2026-09-02 : les 37 projets `design` du
  # hub sont TOUS `invite_only` — la réunion regardait trente-sept chantiers à
  # travers onze fenêtres différentes, et seul un admin avait la vue d'ensemble.
  #
  # Ce scope vit À CÔTÉ d'`accessible_to`, jamais dedans : `accessible_to` (et
  # donc `Recording.visible_to`, la recherche, La totale, les rapports, l'API,
  # Projecto) ne change pas de sens d'un iota. La coordination est un DROIT DE LA
  # PERSONNE, borné à la lentille et aux écrans du design, pas une propriété du
  # projet — passer les 37 chantiers en `all_access` les aurait ouverts à tout le
  # hub (administratif, academy, pépinière), ce qui n'est pas ce qu'on veut.
  #
  # Le renversement d'ISC-236, assumé : « la lentille n'est pas une porte
  # dérobée » valait tant que le grant `conceptio` servait AUSSI aux étudiants du
  # cursus. Depuis la décision du 2026-09-01 (epic #1014), un étudiant travaille
  # son exercice par l'APPARTENANCE au projet, sans aucun grant. Le grant
  # `conceptio` n'a donc plus qu'un rôle, et c'est celui-ci.
  #
  # Bornes tenues ici, et pas ailleurs : le hub courant (aucune fuite inter-hubs —
  # le grant est porté PAR hub), `kind: design` seulement, `status: active`
  # seulement (un projet à la corbeille reste invisible à tout le monde, #807),
  # et jamais un gabarit.
  #
  # #1061 (ISC-959) — LA PORTE ET LE STATUT SONT DEUX QUESTIONS. `design_porte_for`
  # répond à la première seule (« qui as-tu le droit de voir ? ») ; le statut se
  # pose ensuite. Sans cette séparation, retrouver les demandes classées sans
  # suite — archivées par construction — aurait demandé un SECOND scope de porte,
  # recopié, qui aurait vieilli à côté de celui-ci.
  #
  # ⚠️ `design_porte_for` NE SERT JAMAIS DIRECTEMENT une liste : il ne borne pas
  # le statut, donc il verrait aussi la corbeille. Passer par l'un des deux scopes
  # ci-dessous, qui la bornent chacun.
  scope :design_porte_for, ->(user, hub) {
    porte = user && hub &&
            InterfaceGrant.exists?(user_id: user.id, hub_id: hub.id, interface: "conceptio")
    base = porte ? in_hub(hub) : accessible_to(user, hub)
    base.where(kind: "design", is_template: false)
  }

  scope :design_coordination_for, ->(user, hub) { design_porte_for(user, hub).active }

  # #1061 (ISC-959) — CE QUI EST SORTI DES EN-COURS, ET QU'ON DOIT RETROUVER.
  # Une information qu'on ne retrouve pas n'est pas conservée. Les deux bornes
  # ensemble, jamais l'une sans l'autre : `archived` (donc PAS la corbeille, qui
  # reste invisible à tout le monde — #807) ET porteur d'un motif de classement
  # (un projet archivé à la main, sans motif, n'est pas « classé sans suite »).
  scope :design_dropped_for, ->(user, hub) {
    design_porte_for(user, hub).where(status: "archived").design_dropped
  }

  # #1059 (ISC-949) — CE QUI S'OUVRE EN LECTURE sur les écrans du design : la
  # spine, PLUS les chantiers coordonnés. Deux scopes réunis explicitement plutôt
  # qu'un `accessible_to` élargi — un lecteur de ce fichier doit pouvoir dire, en
  # une ligne, lequel des deux gouverne l'écran qu'il regarde. (La scène d'un
  # projet reclassé non-design continue de se lire par la spine : la coordination
  # ne borne que le design.)
  scope :readable_with_design_coordination, ->(user, hub) {
    where(id: accessible_to(user, hub).select(:id))
      .or(where(id: design_coordination_for(user, hub).select(:id)))
  }

  # ── #1170 (ISC-1070) — « IL N'Y A PAS DE PROJET SECRET DANS TERRANOVA » ──────
  #
  # Renversement ASSUMÉ et DATÉ (décision Michael du 2026-09-09, après la
  # première réunion Semisto menée de bout en bout dans Terranova) : `invite_only`
  # CESSE DE SIGNIFIER « invisible ». Ses mots : « on trouve juste qu'il soit
  # visible de tout le monde ; par mesure de transparence, on voudrait que tout le
  # collectif puisse voir ce qui est dans ce projet, en lecture seule […] il n'y
  # aurait pas de projet secret dans Terranova ».
  #
  # `invite_only` ne gouverne donc plus que L'ÉCRITURE ET L'APPARTENANCE ; la
  # LECTURE s'ouvre à tout membre du hub. La garde correspondante est au MODÈLE
  # (`Project#writable_by?`), pas à l'écran : masquer des boutons n'est pas une
  # frontière. ISC-236 est amendé une seconde fois, dans la forme de l'amendement
  # du 2026-09-03 : on ajoute, on n'efface pas.
  #
  # CE SCOPE VIT À CÔTÉ D'`accessible_to`, JAMAIS DEDANS — même forme que #1059
  # (ISC-949) juste au-dessus, et pour la même raison, en plus fort encore :
  # `Recording.visible_to` s'adosse à `accessible_to`, et avec lui la recherche,
  # La totale, les rapports, l'API de la spine, Projecto et les cibles de
  # déplacement. Élargir `accessible_to` les élargirait TOUS d'un coup, ce que
  # Michael refuse explicitement pour la recherche (« la recherche doit chercher
  # dans les projets dont on est membre + les projets accessibles à tout le hub »)
  # et pour la page d'accueil (« sur la homepage, l'utilisateur ne doit pas être
  # perdu avec les autres projets »).
  #
  # CE QUI RESTE FERMÉ, et qui ne s'ouvrira pas ici : la CORBEILLE (#807 — un
  # projet jeté n'est visible de personne, pas même d'un admin du hub) et les
  # GABARITS (`is_template` — ce ne sont pas des projets qu'on parcourt). Et
  # l'isolation inter-hubs reste absolue : l'ouverture est PAR HUB.
  #
  # ── EXCEPTION ACADEMY (décision Michael du 2026-10-05) ──────────────────────
  #
  # Retour terrain de la coordination Academy : une session porte les
  # inscriptions, les présences, les feedbacks et les to-dos de l'organisation.
  # Michael : « tout le hub a besoin de pouvoir voir qu'il y a une activité, mais
  # n'a pas besoin de consulter les informations de coordination ». Choix posé
  # sur la carte de décision : « Fermer Academy ». Les projets `academy` sortent
  # donc de la lecture ouverte : seuls ceux qui y ont accès (`accessible_to` :
  # membres, `all_access`, admins du hub) les ouvrent. On ajoute, on n'efface
  # pas : la règle « pas de projet secret » vaut pour tous les autres types.
  #
  # Ce que le hub garde, c'est la VITRINE : les séances restent dans le
  # calendrier global (titre, dates, lieu, lien vers la page de l'activité sur
  # le site), sans porte vers le projet. Elle passe par `academy_vitrine_in_hub`,
  # jamais par ce scope.
  #
  # ── C0 (v2 access model, decisions of 2026-11-30) ───────────────────────────
  #
  # The open reading above is now a per-hub level of the MEMBERSHIP:
  # « Tous les projets » (`projects_access: "all"`, today's behaviour and the
  # default) keeps it; « Ses projets » (`"own"`) drops it, so that person reads
  # only what `accessible_to` gives them (their projects, the all_access ones,
  # everything if hub admin). Only "own" narrows: a reader with no membership in
  # the hub keeps today's rule, so this change can take nothing from anyone who
  # was not explicitly set to « Ses projets ».
  scope :readable_in_hub, ->(user, hub) {
    next none unless hub

    vivants = in_hub(hub).where.not(status: "trashed").where(is_template: false)
    mine = vivants.where(id: accessible_to(user, hub).select(:id))
    next mine if user && Membership.exists?(user_id: user.id, hub_id: hub.id, projects_access: "own")

    vivants.where.not(kind: "academy").or(mine)
  }

  # LA VITRINE ACADEMY du calendrier global : les sessions vivantes du hub, que
  # tout membre voit PASSER dans le calendrier sans pouvoir les ouvrir. Ce scope
  # ne sert QUE le calendrier ; aucune page de projet ne s'en sert comme porte.
  scope :academy_vitrine_in_hub, ->(hub) {
    next none unless hub

    in_hub(hub).where.not(status: "trashed").where(is_template: false, kind: "academy")
  }

  # ISC-1070 — LA COMPOSITION, explicite : ce qu'on a le droit d'OUVRIR. Les deux
  # scopes réunis par un `or` sur les identifiants, sur le modèle de
  # `readable_with_design_coordination` — un lecteur de ce fichier doit pouvoir
  # dire, en une ligne, lequel des deux gouverne l'écran qu'il regarde.
  # `accessible_to` répond « qu'as-tu le droit d'y faire ? », `readable_in_hub`
  # répond « qu'as-tu le droit d'en voir ? ».
  scope :openable_by, ->(user, hub) {
    where(id: accessible_to(user, hub).select(:id))
      .or(where(id: readable_in_hub(user, hub).select(:id)))
  }

  # ISC-1072 — LA GARDE D'ÉCRITURE, AU MODÈLE. Point de passage unique : l'écran,
  # l'API, la console et les jobs y passent tous (`ProjectWriteGuarded`). Elle est
  # écrite EN TERMES D'`accessible_to` et de rien d'autre — c'est ce qui garantit
  # que l'ouverture en lecture n'a pas déplacé d'un iota la frontière d'écriture.
  def writable_by?(user)
    return false if user.nil?

    Project.accessible_to(user, hub).exists?(id: id)
  end

  # ISC-1071 — la réciproque, pour l'écran : ce projet, je ne fais que le lire.
  def read_only_for?(user) = !writable_by?(user)

  # C0 (v2 access model): WHO CHANGES THE PROJECT'S SETTINGS (name, access,
  # pole, dates, folder, archive, tools, chat, template copy). A hub admin, or
  # an « Admin du projet ». Nobody else: not a « Membre », and not a hub member
  # who writes an all_access project without belonging to it (leaving the
  # project never lifts the restriction).
  def manageable_by?(user)
    return false if user.nil?
    return true if Membership.exists?(user_id: user.id, hub_id: hub_id, role: "admin")

    project_memberships.exists?(user_id: user.id, role: "admin")
  end

  # The refusal, for the settings doors.
  def settings_restricted_for?(user) = !manageable_by?(user)

  # Last-admin guard for a REMOVAL: true when `user` is the only human
  # « Admin du projet » left. Nova does not count.
  def last_human_admin?(user)
    admins = project_memberships.where(role: "admin").joins(:user).merge(User.where.not(kind: "ai"))
    admins.exists?(user_id: user.id) && !admins.where.not(user_id: user.id).exists?
  end

  # #814 — « il reste quelqu'un d'autre ? ». La garde qui remplace « pas le
  # créateur » : ce qu'on protège n'est pas une personne en particulier, c'est le
  # fait qu'un projet ne se retrouve pas SANS PERSONNE. Un projet orphelin
  # `invite_only` n'est plus joignable que par un admin du hub, et personne ne
  # sait qu'il existe.
  #
  # Nova ne compte pas : elle est membre de CHAQUE projet (`ensure_nova_membership`)
  # et la compter ferait dire « il reste quelqu'un » d'un projet que le dernier
  # humain vient de quitter.
  def last_human_member?(user)
    members.select(&:human?).map(&:id) == [ user.id ]
  end

  # #1021 (ISC-861/862) — LES GROUPES LIÉS QUI CONTIENNENT CETTE PERSONNE.
  #
  # La seule question à poser pour savoir si un accès tient encore par un groupe :
  # « reste-t-il un groupe lié qui la porte ? ». Écrite une fois, en SQL, elle
  # sert la réconciliation (retirer une membership dérivée devenue orpheline) ET
  # l'écran (nommer les groupes qui donnent l'accès). Relit toujours la base :
  # les callbacks l'appellent après la disparition de la source.
  def groupes_porteurs(user)
    return Group.none if user.nil?

    Group.where(id: ProjectGroup.where(project_id: id).select(:group_id))
         .where(id: GroupMembership.where(user_id: user.id).select(:group_id))
         .order(:name)
  end

  def hq? = kind == "hq"

  # ── ISC-1131 (#1181) — LE PROJET SINGLETON DU TERRANOVA BUILDER ─────────────
  #
  # Une demande d'évolution est un `Recording` comme un autre ; il lui faut donc
  # un bucket. Celui-ci est unique dans tout le réseau (un produit, une feuille
  # de route) et vit dans le hub produit, dont presque personne n'est membre —
  # c'est `Recording.visible_to` qui l'ouvre à tous, au modèle, et pas
  # l'appartenance.
  #
  # `all_access` : le projet est ouvert, et aucun outil n'y est installé — son
  # contenu ne se lit pas par le dock d'un projet mais par la lentille /builder.
  BUILDER_NAME = "Terranova Builder".freeze

  def builder? = kind == "builder"

  # L'id du projet builder, ou nil s'il n'a pas encore été composé. LECTURE SEULE
  # et bon marché (l'index partiel unique répond sans toucher la table) : c'est
  # ce que `Recording.visible_to` et `Event.visible_to` appellent à chaque
  # requête, et une visibilité ne doit JAMAIS créer de données au passage.
  def self.builder_id = where(kind: "builder").pick(:id)

  # Le projet lui-même — le compose au besoin. Appelé par les seeds, la migration
  # de données et la lentille ; idempotent.
  def self.builder
    existant = find_by(kind: "builder")
    return existant if existant

    hub = Hub.product!
    hub.projects.create!(kind: "builder", name: BUILDER_NAME, access: "all_access",
                         creator: builder_creator(hub))
  rescue ActiveRecord::RecordNotUnique
    find_by!(kind: "builder")
  end

  # L'admin de provisioning du hub produit, à défaut Nova : quelqu'un a composé
  # ce projet, et la spine exige de dire qui.
  def self.builder_creator(hub)
    hub.memberships.where(role: "admin").order(:id).first&.user || User.nova
  end
  private_class_method :builder_creator
  # Epic #1014 (ISC-843/845) — dans un projet design, le dock ne masque plus que
  # la Palette végétale : elle vit DANS l'éditeur « Conception », sa tuile ferait
  # doublon. L'outil `plan`, lui, EST la tuile « Conception » — il a repris la
  # place de l'ancienne tuile-porte vers la lentille (ISC-234, remplacé).
  # Aucune migration de recordables : les routes de la palette restent en place,
  # et la page de l'outil Conception les liste.
  #
  # 2026-10-07 (Michael) — la Conception quitte à son tour le dock design : le
  # dessin se fait désormais dans le Semisto Designer (outil `designer_map`).
  # Pendant la transition, elle reste joignable depuis le ··· du projet
  # (« Conception (ancien) ») ; ses données et ses routes ne bougent pas.
  #
  # Refonte, étape 1 (Michael, 2026-10-14) — les To-dos et les Docs & Fichiers
  # quittent aussi le dock design : les tâches et les documents d'un projet de
  # design vivent dans le Semisto Designer. Masqués, pas supprimés : les outils
  # déjà installés restent joignables depuis le ··· du projet (« To-dos
  # (ancien) », « Docs & Fichiers (ancien) »), et leurs to-dos continuent de
  # remonter dans « Mes tâches ».
  #
  # 2026-10-27 (Michael) — confirmé : pas de To-dos sur un projet design. Le
  # menu « Ajouter un outil » ne les propose plus (`dock_installable_kinds`).
  DESIGN_MOVED_TO_DESIGNER_TOOLS = %w[todoset vault].freeze
  DESIGN_HIDDEN_DOCK_TOOLS = (%w[palette plan] + DESIGN_MOVED_TO_DESIGNER_TOOLS).freeze

  # Les outils d'un projet design passés au Designer et encore installés ici,
  # dans l'ordre du dock : ce que le ··· propose sous « (ancien) ».
  def design_moved_tools
    return Tool.none unless design?

    tools.ordered.where(kind: DESIGN_MOVED_TO_DESIGNER_TOOLS).where.not(root_recording_id: nil)
  end

  # Ce que le menu « Ajouter un outil » de CE projet propose. Un outil masqué du
  # dock design s'installait quand même : le clic créait une tuile invisible,
  # et rien ne se passait à l'écran (projet 13, 2026-10-27). Ce qu'on ne
  # montre pas, on ne le propose pas.
  def dock_installable_kinds(hub = self.hub)
    kinds = Tool.dock_installable_kinds_for(hub)
    design? ? kinds - DESIGN_HIDDEN_DOCK_TOOLS : kinds
  end

  def design? = kind == "design"
  def academy? = kind == "academy"
  # #995 — la même règle que le scope `academy_cancelled`, côté Ruby.
  def academy_cancelled? = academy? && academy_status == "cancelled"

  # 2026-10-28 — les dates d'une activité Academy vivent sur ses séances
  # (`ScheduleEntry` du bucket), pas sur `starts_on`/`ends_on` que le formulaire
  # de session ne remplit plus : l'accueil membre affichait « Dates non
  # définies » pour des activités bien datées. Premier et dernier jour des
  # séances actives non annulées, sinon les dates de la fiche.
  def academy_first_day = academy_session_bounds&.first || starts_on
  def academy_last_day = academy_session_bounds&.last || ends_on || starts_on

  # Public registration stays open through this day (`AcademioHelper#academio_upcoming_session?`
  # uses the same cut). The day is the end date of the latest live session, or the
  # fiche dates when there is no session. No date at all is not past: the clock
  # time on the last day does not close the form.
  def academy_sessions_past?(today: Date.current)
    last = academy_last_day
    last.present? && last < today
  end

  attr_writer :academy_session_bounds

  def academy_session_bounds
    return @academy_session_bounds if defined?(@academy_session_bounds)

    @academy_session_bounds = self.class.academy_session_bounds([ id ])[id]
  end

  # Une seule requête pour une liste d'activités (accueil, liste Academy).
  def self.preload_academy_session_bounds(projects)
    bounds = academy_session_bounds(projects.map(&:id))
    projects.each { |p| p.academy_session_bounds = bounds[p.id] }
  end

  # { project_id => [premier jour, dernier jour] } d'après les séances.
  def self.academy_session_bounds(project_ids)
    return {} if project_ids.blank?

    Recording.active
             .where(recordable_type: "ScheduleEntry", bucket_id: project_ids)
             .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
             .where("se.starts_at IS NOT NULL AND se.cancelled_at IS NULL")
             .group(:bucket_id)
             .pluck(:bucket_id, Arel.sql("MIN(se.starts_at)"), Arel.sql("MAX(COALESCE(se.ends_at, se.starts_at))"))
             .to_h { |id, first, last| [ id, [ first.in_time_zone.to_date, last.in_time_zone.to_date ] ] }
  end

  # Refonte, étape 6 (2026-10-16) — LE PARCOURS D'UNE SESSION, visible partout
  # comme l'état d'un ticket (design « Périmètre de Terranova »). Il ne s'ajoute
  # aucune colonne : il se DÉRIVE de ce qui existe — le statut, le mode
  # d'inscription, les dates et la clôture du bilan. L'étape « Idée » vit dans
  # le Carnet, pas sur un projet.
  ACADEMY_STAGES = %w[preparing open confirmed running done closed cancelled].freeze

  # `closed` : la clôture du bilan, quand l'appelant la connaît déjà.
  def academy_stage(today: Date.current, closed: nil)
    return nil unless academy?
    return "cancelled" if academy_cancelled?

    closed = ContributionClosing.exists?(project_id: id) if closed.nil?
    return "closed" if closed
    return "done" if academy_status == "done"
    return "running" if academy_first_day && academy_first_day <= today && academy_last_day >= today
    return "confirmed" if academy_status == "confirmed"

    registration_mode == "open" ? "open" : "preparing"
  end

  # 7b.4-V1 T5 (D1) — les phases du cycle de vie d'un design, dans l'ordre.
  # La phase courante est dénormalisée ici ; l'historique vit dans les
  # recordables PhaseTransition (D2). Tout design naît en Réception.
  #
  # #1061 (ISC-956) — « CO-GESTION » S'INSÈRE ENTRE LA MISE EN ŒUVRE ET LA FIN.
  # Un jardin-forêt planté n'est pas fini : on l'accompagne — suivi des saisons,
  # entretien, ajustements. La seule case après « Mise en œuvre » était
  # « Terminé », qui dit le contraire de ce que fait l'équipe.
  #
  # C'est une INSERTION, pas un remaniement : aucune phase existante n'est
  # renommée, supprimée ni déplacée, et tout ce qui lit le cycle en DÉRIVE — le
  # rail de la liste (sept segments), les chips de filtre, le badge de la fiche,
  # le menu « passer à », la validation d'inclusion de `PhaseTransition`, le
  # scope `design_in_progress` (complément des phases de demande) et l'enum
  # OpenAPI. Rien de tout cela n'a eu à être recodé, et c'est la preuve que la
  # constante est bien la source unique.
  DESIGN_PHASES = %w[reception offer pre_design detailed_design implementation co_management completed].freeze

  # Écran « Demandes » — la lentille se coupe en deux : tant qu'un design est en
  # Réception ou en Offre, c'est une DEMANDE à traiter (relancer, chiffrer,
  # décider), pas un projet à suivre. `nil`/"" comptent comme Réception : c'est
  # déjà la lecture de `design_phase_label`, et les imports legacy en portent.
  DESIGN_REQUEST_PHASES = %w[reception offer].freeze

  scope :design_requests, -> { where(design_phase: [ nil, "", *DESIGN_REQUEST_PHASES ]) }
  scope :design_in_progress, -> { where(design_phase: DESIGN_PHASES - DESIGN_REQUEST_PHASES) }

  # La date d'arrivée d'une demande : la saisie prime, `created_at` dépanne —
  # il ment pour tout design importé (il date de l'import, pas de la demande).
  def design_received_date = design_received_on || created_at.to_date

  # 2026-10-24 (Michael) — le montant du devis, saisi à la main (HT, euros à la
  # française). Vide = rien de saisi : on retombe sur l'offre acceptée du
  # Designer ou le devis My Semisto (`Financio::AcceptedBudget`).
  def design_quote_euros = design_quote_cents && design_quote_cents / 100.0

  # Lu par `MontantSaisi`, comme tout montant tapé : « Infinity », « NaN » ou
  # « 1e400 » ne se lisent pas (422), au lieu de lever une 500 au calcul.
  def design_quote_euros=(value)
    @design_quote_unreadable = false
    if value.to_s.strip.empty?
      self.design_quote_cents = nil
    elsif (cents = MontantSaisi.cents(value))
      self.design_quote_cents = cents
    else
      @design_quote_unreadable = true
    end
  end

  # La colonne est un int4 (2 147 483 647 cents) : au-delà, l'écriture lèverait
  # une 500. Vingt millions d'euros HT, c'est déjà bien plus que tout devis.
  DESIGN_QUOTE_MAX_CENTS = 2_000_000_000

  validates :design_quote_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: DESIGN_QUOTE_MAX_CENTS },
                                 allow_nil: true
  validate { errors.add(:design_quote_euros, :invalid) if @design_quote_unreadable }

  before_create -> { self.design_phase ||= "reception" }, if: :design?

  # #1284 — UN CHANTIER NAÎT POINTABLE. Eric Renaux, 2026-09-05 : « les jobs
  # n'apparaissent pas dans la liste pour les time sheets ». Mesuré en prod le
  # 2026-09-18 : des 25 chantiers actifs du hub Wallonie, 18 portaient encore le
  # défaut `false` de la colonne — dont les HUIT dont il est membre, ce qui vide
  # entièrement son sélecteur de chantiers. Les 7 pointables datent tous de
  # l'import legacy, qui pose `time_tracking_enabled: true` à la création de
  # chaque chantier (`Legacy::Conceptio::ProjectImporter#create_only_attributes`,
  # « les 711 heures legacy doivent être visibles dans le Reporting du projet »).
  # L'intention existait ; elle n'a pas survécu à la création DANS Terranova.
  #
  # C'est mot pour mot le défaut du QG (#1138, `Hub#ensure_hq!`), un cran plus
  # loin : le chantier est l'unité FACTURABLE de Semisto — un chantier sur lequel
  # on ne peut pas pointer est un chantier qu'on ne peut pas facturer. Le tiroir
  # de pointage, lui, reste borné par la règle #112 (ISC-626) : on corrige la
  # naissance, pas le sélecteur.
  #
  # Au MODÈLE et non dans un contrôleur : l'écran, l'API (#344) et la copie d'un
  # gabarit font naître un chantier par trois chemins différents, et une règle
  # posée sur l'un des trois serait fausse sur les deux autres.
  #
  # Deux bornes. Un GABARIT ne naît pas pointable — on ne pointe pas des heures
  # sur un modèle de chantier. Et un choix EXPLICITE gagne toujours : un jeton
  # admin qui crée un chantier avec `time_tracking_enabled: false` (le seul
  # chemin qui puisse le dire, `Api::V1::ProjectsController`) garde sa décision —
  # sans quoi l'API avalerait le champ en silence, ce que #1138 refuse.
  #
  # Le défaut vaut à la NAISSANCE seulement : un chantier dont un admin coupe le
  # suivi du temps ensuite n'est jamais repointé par cette règle.
  before_validation :chantier_naissant_pointable, on: :create, if: :design?

  # Le drapeau du choix explicite. Un booléen à défaut `false` ne peut pas se
  # relire par `changed?` — assigner `false` sur une colonne qui vaut déjà `false`
  # ne marque rien. C'est donc l'ÉCRITURE elle-même qu'on note.
  def time_tracking_enabled=(value)
    @time_tracking_enabled_choisi = true
    super
  end

  def chantier_naissant_pointable
    return if is_template? || @time_tracking_enabled_choisi
    self.time_tracking_enabled = true
  end

  def self.design_phase_label(phase) = I18n.t("conceptio.design_phases.#{phase}", default: phase)
  def design_phase_label = self.class.design_phase_label(design_phase.presence || "reception")

  # T9 (ISC-508, PRD D1) — axes orthogonaux du pipeline design, conservés à
  # l'import legacy : le public visé (prive/professionnel/collectif/public) et
  # la nature client/interne. Jamais requis — les designs nés dans Terranova
  # peuvent les ignorer.
  DESIGN_PROJECT_TYPES = %w[prive professionnel collectif public].freeze
  DESIGN_KINDS = %w[client interne].freeze

  validates :design_project_type, inclusion: { in: DESIGN_PROJECT_TYPES }, allow_blank: true
  validates :design_kind, inclusion: { in: DESIGN_KINDS }, allow_blank: true
  # La phase n'était bornée que par l'écran (un `<select>`) et par l'importeur, qui
  # mappent tous deux sur DESIGN_PHASES. Rien ne la bornait au modèle : la spine
  # pouvait poser n'importe quelle chaîne, et `design_phase_label` la rendait telle
  # quelle — une phase inventée s'affichait comme une vraie.
  validates :design_phase, inclusion: { in: DESIGN_PHASES }, allow_blank: true

  def design_project_type_label = design_project_type.presence && I18n.t("conceptio.project_types.#{design_project_type}", default: design_project_type)
  def design_kind_label = design_kind.presence && I18n.t("conceptio.design_kinds.#{design_kind}", default: design_kind)
  def design_internal? = design_kind == "interne"

  # ── #1061 (ISC-957) — « EN VEILLE » EST UN DRAPEAU, PAS UNE PHASE ──────────
  #
  # Un chantier s'arrête : le client se tait, un permis traîne, la saison passe.
  # Il n'est ni terminé ni en cours, et rien ne le disait — il restait dans la
  # liste comme s'il avançait, et la réunion le redécouvrait à chaque fois.
  #
  # Décision de Michael : c'est un drapeau À CÔTÉ de la phase. Le projet garde
  # l'étape où il s'est arrêté, il repart exactement de là, et le rail de phase
  # garde son sens — une septième phase « En veille » aurait effacé l'étape, et
  # la fiche aurait menti comme elle mentait déjà en ISC-556 (« en Réception »
  # écrit sous un badge « Design détaillé »).
  #
  # La règle vit au MODÈLE et pas dans un contrôleur : l'API polymorphe atteint
  # `projects` par une autre porte, et une garde d'écran s'y contourne.
  scope :design_on_hold, -> { where.not(design_on_hold_since: nil) }

  def design_on_hold? = design_on_hold_since.present?

  def put_design_on_hold!(reason: nil, since: Date.current)
    raise ArgumentError, "la veille ne concerne que les projets de conception" unless design?

    update!(design_on_hold_since: since, design_on_hold_reason: reason.presence)
  end

  # Réveiller EFFACE les deux champs : un chantier qui repart ne traîne pas la
  # raison pour laquelle il dormait — elle décrivait un arrêt qui n'existe plus.
  def wake_design!
    update!(design_on_hold_since: nil, design_on_hold_reason: nil)
  end

  # ── #1061 (ISC-958) — UNE DEMANDE QUI N'ABOUTIT PAS SE CLASSE SANS SUITE ───
  #
  # « On remet une offre à un client, puis cette offre est refusée ou laissée
  # sans réponse. Ce projet doit être archivé et sortir de notre vue d'en-cours,
  # mais on doit conserver l'info. » (Michael, 2026-09-02)
  #
  # Le geste ARCHIVE le projet, et c'est tout ce qu'il faut pour qu'il sorte des
  # deux listes en-cours : `design_coordination_for` filtre déjà `status: active`
  # — pas une ligne de plus, pas un second filtre à tenir à jour.
  #
  # CONSÉQUENCE ASSUMÉE, prouvée plutôt que découverte en prod : le portail
  # (`MySemisto::AccessibleDesigns`) ne montre que les projets `active`. Un
  # projet classé sans suite disparaît donc de « Mon jardin » pour son porteur,
  # et son lien répond 404. C'est ce que « sortir de notre vue » implique. En
  # revanche AUCUN email ne part : classer sans suite est un geste interne.
  DESIGN_OUTCOMES = %w[declined no_reply].freeze

  validates :design_outcome, inclusion: { in: DESIGN_OUTCOMES }, allow_blank: true

  scope :design_dropped, -> { where.not(design_outcome: [ nil, "" ]) }

  def design_dropped? = design_outcome.present?

  # 2026-10-24 (Michael) — la phase « Terminé » décide seule : un projet terminé
  # ne figure jamais parmi les projets en cours, quel que soit le reste de son état.
  def design_completed? = design_phase.to_s == "completed"

  def self.design_outcome_label(outcome) = I18n.t("conceptio.design_outcomes.#{outcome}", default: outcome)
  def design_outcome_label = design_outcome.presence && self.class.design_outcome_label(design_outcome)

  # Le geste n'est offert que sur les PHASES DE DEMANDE : « sans suite » qualifie
  # une offre refusée ou restée sans réponse, pas un chantier commencé. La borne
  # est ici — un PATCH forgé sur un chantier en mise en œuvre est refusé comme
  # il l'est à l'écran.
  DesignNotARequest = Class.new(StandardError)

  def drop_design!(outcome:, note: nil, on: Date.current)
    raise DesignNotARequest, I18n.t("conceptio.outcome.not_a_request") unless design?
    raise DesignNotARequest, I18n.t("conceptio.outcome.not_a_request") unless design_request_phase?

    transaction do
      update!(design_outcome: outcome, design_outcome_note: note.presence, design_closed_on: on)
      archive!
    end
  end

  # Réversible, parce qu'un client se réveille parfois six mois plus tard : le
  # projet revient EXACTEMENT dans sa phase (elle n'a jamais bougé), et l'issue
  # s'efface — elle décrivait une fin qui n'a pas eu lieu.
  def resume_design!
    transaction do
      update!(design_outcome: nil, design_outcome_note: nil, design_closed_on: nil)
      restore!
    end
  end

  def design_request_phase? = DESIGN_REQUEST_PHASES.include?(design_phase.presence || "reception")

  # D3 — le gabarit de to-dos d'une phase : la todolist du PROJET TEMPLATE
  # design du hub qui porte le nom de la phase. Copiée à l'entrée de phase,
  # idempotente et ADDITIVE (une liste du même nom déjà là = on ne touche rien)
  # — le gabarit s'édite comme n'importe quel projet template, zéro modèle neuf.
  def apply_design_phase_template!(phase, creator:)
    template = hub.projects.active.find_by(kind: "design", is_template: true)
    return false unless template
    label = self.class.design_phase_label(phase)
    source = template.recordings.active.where(recordable_type: "Todolist").find_by(title: label)
    return false unless source
    return false if recordings.active.where(recordable_type: "Todolist", title: label).exists?

    todoset = (tools.find_by(kind: "todoset") || install_tool!(kind: "todoset", creator: creator)).root_recording
    list = Recording.compose!(bucket: self, creator: creator, parent: todoset,
                              recordable: Todolist.new, title: label)
    source.children.active.where(recordable_type: "Todo").order(:position, :id).each_with_index do |todo_rec, i|
      Recording.compose!(bucket: self, creator: creator, parent: list,
                         recordable: Todo.new, title: todo_rec.title, position: i)
    end
    true
  end

  # ── Champs riches de l'activité de formation (parité legacy academy_trainings) ──
  # Ne valent que pour kind:academy ; l'activité EST le projet (invariant ISA).
  #
  # Le statut « idea » a été RETIRÉ (2026-07-14) : le mot désignait deux choses — un statut
  # d'activité ET l'onglet « Idées » (le carnet, IdeaNote, un autre modèle). On allait
  # chercher ses activités-idées dans le carnet et on y trouvait le vide. Un mot = une chose.
  # Une idée d'activité EST une idée du carnet, qu'on PROMEUT en activité (IdeaNote#promote).
  # Migration des lignes existantes : db/migrate/20260714154757_retire_academy_idea_status.rb
  # « published » (2026-11-03, Michael) : l'activité est annoncée au public (site,
  # newsletter), entre « Planifiée » et « Confirmée ». Pur statut éditorial : le
  # parcours (`academy_stage`) le traite comme « planned ».
  ACADEMY_STATUSES  = %w[planned published confirmed done cancelled].freeze
  REGISTRATION_MODES = %w[open invite closed].freeze

  # Borné aux academy — la doctrine du champ (phase 6b.2, plus haut) le disait
  # déjà : « n'ont de sens que pour kind: academy, rien n'est imposé aux autres
  # kinds ». Non borné, ce validateur a tenu 91 projets prod en otage : des
  # imports porteurs du statut retiré « idea » refusaient TOUTE modification —
  # le bug « Flaya » (2026-08-04). Guérison des données :
  # db/migrate/*_heal_retired_academy_statuses.rb.
  validates :academy_status, inclusion: { in: ACADEMY_STATUSES }, if: -> { kind == "academy" }
  validates :registration_mode, inclusion: { in: REGISTRATION_MODES }
  validates :price_cents, :deposit_cents, :max_participants,
            numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # LE PRIX D'UNE FORMATION vit sur son tarif de base (`ParticipantList#base_category`),
  # le seul que facturent l'inscription publique, le dû et les codes promo. Les
  # colonnes `price_cents`/`deposit_cents` du projet n'étaient lues par personne :
  # le formulaire des Réglages les écrivait à côté du vrai prix (2026-10-07). Elles
  # ne s'écrivent plus ; seul le taux de TVA reste au projet.
  def base_tariff = training_root&.recordable&.base_category

  # Écrit les Réglages de la formation : les champs du projet, et le prix de base
  # sur son tarif — une seule transaction, une seule porte pour l'écran et l'API.
  def update_training!(attributes, creator:)
    attrs = attributes.to_h.symbolize_keys
    # Un taux de TVA vidé vaut 0 (le défaut de la colonne, NOT NULL) : sans ça,
    # vider le champ levait une NotNullViolation, un 500 à l'écran comme à l'API.
    attrs[:vat_rate] = 0 if attrs.key?(:vat_rate) && attrs[:vat_rate].to_s.strip.empty?
    price = attrs.extract!(*ParticipantList::BASE_PRICE_FIELDS)
    transaction do
      update!(attrs)
      participant_list_root(creator: creator).recordable.update_base_price!(price, creator: creator) if price.any?
    end
  end

  # LE CALCUL DU PRIX de la session (2026-11-04) — `PriceEstimate` : le sien, ou
  # celui que pré-remplit le modèle de son type. Une seule porte pour l'écran et
  # l'API : enregistrer les entrées, puis appliquer le prix arrondi au tarif de base.
  def price_estimate_view = PriceEstimate.for_session(self)

  def save_price_estimate!(attributes)
    estimate = PriceEstimate.from(attributes, vat_rate: PriceEstimate.session_vat(self))
    update!(price_estimate: estimate.to_h)
    estimate
  end

  # Le prix TVAC arrondi devient le prix de base (le tarif que facture
  # l'inscription), au taux de TVA du calcul. Un calcul pré-rempli par le type
  # s'enregistre au passage : la session garde ce sur quoi son prix repose.
  # nil : rien à appliquer (aucun coût, ou aucun nombre de participant·es).
  def apply_price_estimate!(creator:)
    estimate = price_estimate_view
    cents = estimate.selected_price_incl_vat_cents # le prix pratiqué s'il est indiqué (2026-11-11)
    return nil unless cents

    transaction do
      update!(price_estimate: estimate.to_h) if price_estimate.blank?
      update_training!({ vat_rate: estimate.vat_rate, price_euros: (cents / 100.0).to_s }, creator: creator)
    end
    estimate
  end

  # Animateurs de CETTE activité : ids de CONTACTS du hub (2026-10-07, Michael —
  # ils étaient des Users ; un formateur extérieur n'a pas de compte). Résolus
  # dans le hub seulement : un id forgé d'un autre hub ne sort rien.
  def facilitator_ids = Array(self[:facilitator_ids]).map(&:to_i)
  def facilitator_ids=(v)
    self[:facilitator_ids] = Array(v).reject(&:blank?).map(&:to_i).uniq
  end
  def facilitators = hub.contacts.where(id: facilitator_ids).tries_par_nom_affiche
  # Durcissement : les ids servis à un écran qui les renvoie, sans les contacts
  # disparus ni étrangers, dans l'ordre de la liste.
  def facilitator_ids_du_hub = facilitator_ids & hub.contacts.where(id: facilitator_ids).pluck(:id)
  def access_contact_ids_du_hub = access_contact_ids & hub.contacts.where(id: access_contact_ids).pluck(:id)

  # Accès My Semisto ACCORDÉS à CETTE activité en plus des participants (l'organisateur,
  # le formateur… — mandat Michael 2026-07-10, parité legacy `access_contact_ids`). Ids
  # de CONTACTS (pas d'Users) : un accédant est une personne du CRM, résolue LIVE vers
  # son Member par le portail. Même forme que facilitator_ids.
  def access_contact_ids = Array(self[:access_contact_ids]).map(&:to_i)
  def access_contact_ids=(v)
    self[:access_contact_ids] = Array(v).reject(&:blank?).map(&:to_i).uniq
  end
  # Durcissement : les contacts DU HUB seulement (un id étranger resté en base
  # ne sort ni à l'écran ni dans un accès).
  def access_contacts = hub.contacts.where(id: access_contact_ids)

  # Checklist : [{ "label", "done" }]. Écriture depuis un texte (une par ligne, l'état
  # coché est préservé par label) ou depuis un tableau.
  def checklist = Array(self[:checklist]).map { |i| i.to_h.symbolize_keys }
  def checklist=(value)
    if value.is_a?(String)
      done = checklist.select { |i| i[:done] }.map { |i| i[:label] }.to_set
      self[:checklist] = value.split(/\r?\n/).map(&:strip).reject(&:blank?).map { |l| { label: l, done: done.include?(l) } }
    else
      self[:checklist] = Array(value).map { |i| i.to_h.symbolize_keys }
    end
  end
  def checklist_text = checklist.map { |i| i[:label] }.join("\n")
  def checklist_progress = [ checklist.count { |i| i[:done] }, checklist.size ]

  # ISC-837/838 — les RÉGLAGES DE LA FORMATION d'un projet `kind: academy` : ce que
  # l'écran « Réglages de la formation » (`TrainingsController`) et l'API laissent
  # écrire — une seule liste, deux portes. Un blanc détache un référentiel ; la
  # validation `training_refs_in_same_hub` refuse un référentiel d'un autre hub.
  TRAINING_SETTINGS = [
    :training_type_id, :training_location_id,
    :academy_status, :vat_rate, :max_participants,
    :registration_mode, :requires_accommodation, :share_participant_directory,
    :checklist, :coordinator_note, :activity_feedback, :photo_album_url,
    :documents_sent, :expenses_received,
    { facilitator_ids: [], access_contact_ids: [] }
  ].freeze

  # Applique le GABARIT du type d'activité à cette activité (idempotent, ADDITIF —
  # ne détruit jamais l'existant). Pose les animateurs par défaut si aucun, et
  # compose les catégories/packs par défaut manquants (recordables, sous la
  # ParticipantList). Les gabarits de checklist et de tâches du type ont été
  # retirés le 2026-10-28 : les tâches d'une session viennent de son workflow.
  # `creator` : auteur des recordables composés (défaut = créateur de l'activité).
  def apply_template!(creator: nil)
    return false unless academy? && training_type
    tt = training_type
    changed = false

    if facilitator_ids.empty? && (du_hub = tt.trainer_ids_du_hub).any?
      update!(facilitator_ids: du_hub) # durcissement : jamais un id de contact disparu
      changed = true
    end

    changed |= compose_default_pricing!(tt, creator || self.creator) if tt.default_categories.any? || tt.default_packs.any?
    changed
  end

  # ParticipantList racine de l'activité (installée si absente).
  #
  # ISC-837 — plus de `name: "Participants"` en dur : l'outil prend son titre FR
  # canonique (`ui.tool_participant_list` = « Formation »), et suit le nom
  # personnalisé du hub s'il y en a un. Un littéral ici, c'était le seul endroit
  # de l'app où le nom de cet outil se décidait deux fois.
  # Parité interface ↔ API — la racine du CALENDRIER du projet, installée au
  # besoin. Le composer d'événement de `/calendar` et `POST /api/v1/calendar/events`
  # posent leur événement ICI : un projet sans outil Calendrier en reçoit un.
  def schedule_root!(creator:)
    tools.find_by(kind: "schedule")&.root_recording ||
      install_tool!(kind: "schedule", creator: creator).root_recording
  end

  def participant_list_root(creator:)
    (tools.find_by(kind: "participant_list") || install_tool!(kind: "participant_list", creator: creator)).root_recording
  end

  # La racine de l'outil « Conception » (scène `Concept`), installée si absente.
  #
  # Pendant de `participant_list_root` pour un projet design : `plan` ne se
  # choisit pas au picker (`Tool::UNINSTALLABLE_KINDS`), si bien qu'un design
  # créé à l'écran ou par l'API naissait SANS sa tuile « Conception » — elle
  # n'apparaissait qu'après qu'un coordinateur eut ouvert la Conception depuis
  # Design Labs (projet 205, 2026-10-05). La création l'appelle donc pour tout
  # design.
  def conception_root(creator:)
    (tools.find_by(kind: "plan") || install_tool!(kind: "plan", creator: creator)).root_recording
  end

  # ISC-839/840 — la racine de l'outil « Formation », SANS effet de bord : c'est
  # la cible des cartes d'Academio et de la tuile du dock, atteintes en GET. Un
  # `participant_list_root` y installerait l'outil au premier regard.
  # nil = l'outil n'est pas installé sur ce projet.
  # `detect` et non `find_by` : les écrans qui listent des formations (la liste
  # d'Academio, le planning, le reporting, le bilan) préchargent `tools:
  # :root_recording` — une requête par carte pour trouver la même chose serait
  # un N+1 posé par la porte qu'on vient d'ouvrir.
  def training_root = tools.detect { |t| t.kind == "participant_list" }&.root_recording

  # 2026-11-04 — les inscrit·es d'une session, toutes situations confondues
  # (annulé·es compris : leur trace compte). C'est ce qui interdit de supprimer
  # la session (TrainingsController#trash) : elle s'annule à la place.
  def academy_participants_count
    root = training_root
    return 0 unless root

    root.children.where(recordable_type: "Participant").active.count
  end

  # Cycle de vie du bucket (statut ; pas de spine — Project EST le bucket). Utilisé
  # notamment par la gestion des templates (#133 / Basecamp art. 1094) : un template
  # archivé sort de la grille ET de « Créer depuis un template » (scope .active).
  def archived? = status == "archived"
  def trashed?  = status == "trashed"

  # #904 — le QG ne s'archive pas et ne se jette pas. Il est le projet singleton
  # du hub : l'Agenda du hub et le fil du hub y vivent, et l'index unique partiel
  # `index_projects_single_hq_per_hub` interdit d'en faire naître un second. Un QG
  # corbeillé, c'est donc un hub amputé SANS sortie automatique — `ensure_hq!` ne
  # peut pas en créer un de remplacement, l'index le refuse.
  #
  # La règle vit ICI et non dans le contrôleur : l'API privée `/api/v1` atteint
  # les mêmes transitions par une autre porte (invariant « pas d'architecture
  # parallèle »), et une garde de vue se contourne par un PATCH forgé.
  HqProtege = Class.new(StandardError)
  # ISC-1131 — même garde, même raison, pour le projet du Terranova Builder : il
  # est le singleton GLOBAL qui porte toutes les demandes du réseau, et l'index
  # unique partiel interdit d'en faire naître un second. L'archiver ou le jeter
  # laisserait le Builder sans bucket, sans réparation automatique possible.
  BuilderProtege = Class.new(StandardError)

  def archive!
    refuse_si_hq!
    refuse_si_builder!
    update!(status: "archived")
  end

  # #807 — `trashed_at` se pose et se retire AVEC le statut : une corbeille sans
  # date ne sait ni dire « jeté il y a 3 jours », ni être purgée.
  def restore!  = update!(status: "active", trashed_at: nil)

  def trash!
    refuse_si_hq!
    refuse_si_builder!
    update!(status: "trashed", trashed_at: Time.current)
  end

  # #806 — le renommage LAISSE UNE TRACE. Un projet qui change de nom sans rien
  # dire, c'est l'équipe qui cherche « Verger nord » le lendemain sans savoir
  # qu'il s'appelle « Verger Est » ni qui l'a décidé. L'ancien nom voyage dans
  # `details` : la trace reste lisible même une fois le nom re-changé. Rien n'est
  # écrit quand le nom n'a pas bougé. Au MODÈLE (parité interface ↔ API) : l'écran
  # et `PATCH /api/v1/projects/{id}` renomment par la même porte.
  def record_rename!(from:, actor:)
    return if from == name

    Event.create!(bucket: self, target: self, actor: actor,
                  action: "project_renamed", details: { from: from, to: name })
  end

  def refuse_si_hq!
    raise HqProtege, I18n.t("errors.project.hq_protected") if hq?
  end

  def refuse_si_builder!
    raise BuilderProtege, I18n.t("errors.project.builder_protected") if builder?
  end

  # #807 — ce qui INTERDIT la purge automatique. Un projet peut porter des
  # écritures comptables (dépenses, allocations de dépense, recettes) : les
  # détruire avec lui fausserait les livres, et `expense_allocations.project_id`
  # est NOT NULL — on ne peut même pas se contenter de délier. Un projet qui
  # porte de la compta reste donc À LA CORBEILLE indéfiniment, restaurable, et
  # l'Adminland le DIT plutôt que de le purger en silence. Sa suppression
  # définitive est une décision comptable, pas une tâche de fond.
  def purgeable? = expenses.none? && expense_allocations.none? && revenues.none? && revenue_allocations.none?

  # #809 — instancier un modèle REJOUE son contenu. Jusqu'ici, seuls les to-dos
  # étaient clonés : un modèle « Formation » qui portait son message d'accueil,
  # sa fiche technique, ses colonnes de cartes et son déroulé de journée
  # renaissait avec ses outils VIDES. Le modèle promettait un projet prêt à
  # l'emploi et livrait un squelette, ce qui oblige à tout retaper — c'est-à-dire
  # à faire le travail que le modèle devait épargner.
  #
  # TRANSACTIONNEL, tout ou rien : un clone à moitié posé serait pire que pas de
  # clone du tout — il faudrait deviner ce qui manque avant de recommencer.
  #
  # Les PERSONNES ne sont pas copiées (v1, écart assumé vs les options
  # `include_people` / `include_comments` de Basecamp) : seule la personne qui
  # instancie devient membre. Un modèle qui ressusciterait l'équipe d'il y a six
  # mois donnerait des accès à des gens qui n'ont rien demandé.
  # #904 — jamais depuis le QG. On recopie `template.kind` : partir du QG
  # revenait à demander un second `kind: "hq"` dans le hub, que la validation
  # refuse — l'utilisateur récoltait une 500 en un clic, sans confirmation.
  def self.create_from_template(template, hub:, name:, creator:)
    raise HqProtege, I18n.t("errors.project.hq_protected") if template.hq?

    transaction do
      project = create!(hub: hub, name: name, kind: template.kind, creator: creator)
      project.project_memberships.find_or_create_by!(user: creator)
      template.tools.ordered.each do |tool|
        nouvel_outil = project.install_tool!(kind: tool.kind, name: tool.name, creator: creator, url: tool.url)
        clone_tool_content(tool, nouvel_outil, project, creator)
      end
      project
    end
  end

  # #111 / #133 — un MODÈLE de projet neuf, vide : un projet ordinaire marqué
  # `is_template`, dont l'auteur devient membre. Sans nom, il prend le nom par
  # défaut de l'écran. Une seule écriture pour les Réglages du hub et l'API
  # (`POST /api/v1/hub_settings/templates`).
  def self.create_template!(hub:, name:, creator:)
    nom = name.to_s.strip.presence || I18n.t("ui.templates_default_name")
    project = hub.projects.create!(name: nom, kind: "circle", creator: creator, is_template: true)
    project.project_memberships.find_or_create_by!(user: creator)
    project
  end

  # Dupliquer un modèle = le re-cloner (outils + contenu) ; le résultat RESTE un
  # modèle, pas un projet instancié. Même écriture pour l'écran et l'API.
  def duplicate_template!(creator:)
    copy = Project.create_from_template(self, hub: hub, name: "#{name} (copie)", creator: creator)
    copy.update!(is_template: true)
    copy
  end

  # Le contenu d'un outil, par type. Les outils absents de cette table
  # s'installent vides — c'est une DÉCISION par outil, pas un oubli : un chat
  # rejoué ferait naître un projet avec une conversation qui n'a jamais eu lieu.
  def self.clone_tool_content(source_tool, target_tool, project, creator)
    source_root = source_tool.root_recording
    target_root = target_tool.root_recording
    return unless source_root && target_root

    case source_tool.kind
    when "todoset"       then clone_todoset_content(source_root, target_root, project, creator)
    when "message_board" then clone_message_board_content(source_root, target_root, project, creator)
    when "vault"         then clone_vault_content(source_root, target_root, project, creator)
    when "card_table"    then clone_card_table_content(source_root, target_root, project, creator)
    when "schedule"      then clone_schedule_content(source_root, target_root, project, creator)
    end
  end

  def self.clone_todoset_content(source_set, target_set, project, creator)
    source_set.children.where(recordable_type: "Todolist").active.order(:position, :created_at).each do |list|
      new_list = Recording.compose!(bucket: project, creator: creator, parent: target_set,
                                    recordable: Todolist.new(
                                      hill_position: list.recordable.hill_position,
                                      tracked_on_hill: list.recordable.tracked_on_hill,
                                      hill_color: list.recordable.hill_color,
                                      # ISC-598 — la liste système reste système dans le clone : sans le
                                      # drapeau, les tâches libres du gabarit renaîtraient dans une liste
                                      # VISIBLE nommée « Tâches libres ».
                                      loose: list.recordable.loose
                                    ), title: list.title)
      list.children.where(recordable_type: "Todo").active.order(:position, :created_at).each do |todo|
        # #809 — les NOTES suivent la tâche. Une to-do de modèle porte souvent
        # tout son mode d'emploi dans ses notes ; les perdre ne laisse qu'un
        # titre, et le modèle ne dit plus comment faire.
        # Ni assigné, ni échéance, ni état de complétion : un clone naît neuf.
        nouvelle = Recording.compose!(bucket: project, creator: creator, parent: new_list,
                                      recordable: Todo.new, title: todo.title)
        copier_texte_riche(todo.recordable.notes, nouvelle.recordable, :notes)
      end
    end
  end

  def self.clone_message_board_content(source_board, target_board, project, creator)
    source_board.children.where(recordable_type: "Message").active.order(:created_at, :id).each do |message|
      nouveau = Recording.compose!(bucket: project, creator: creator, parent: target_board,
                                   recordable: Message.new(category: message.recordable.category),
                                   title: message.title)
      copier_texte_riche(message.recordable.body, nouveau.recordable, :body)
    end
  end

  # Le coffre est RÉCURSIF : un sous-dossier est un `Vault` enfant d'un `Vault`.
  # Les téléversements et les liens cloud ne sont pas clonés — copier des octets
  # (ActiveStorage) est un autre geste que copier une structure, et un lien cloud
  # pointe une ressource extérieure qui, elle, n'a pas été dupliquée.
  def self.clone_vault_content(source_vault, target_vault, project, creator)
    source_vault.children.where(recordable_type: %w[Vault Document]).active.order(:position, :created_at).each do |enfant|
      if enfant.recordable_type == "Vault"
        sous_dossier = Recording.compose!(bucket: project, creator: creator, parent: target_vault,
                                          recordable: Vault.new, title: enfant.title)
        clone_vault_content(enfant, sous_dossier, project, creator)
      else
        document = Recording.compose!(bucket: project, creator: creator, parent: target_vault,
                                      recordable: Document.new, title: enfant.title)
        copier_texte_riche(enfant.recordable.body, document.recordable, :body)
      end
    end
  end

  # `install_tool!` vient de poser les quatre colonnes par défaut. Le modèle, lui,
  # a PEUT-ÊTRE les siennes — renommées, recolorées, en plus grand nombre. On
  # remplace donc les colonnes d'installation par celles du modèle, sinon un
  # tableau à six colonnes en rendrait quatre et le clone mentirait.
  #
  # Toutes les cartes atterrissent dans TRIAGE, quelle que soit leur colonne
  # d'origine (parité Basecamp) : un modèle propose du travail à faire, il ne
  # prétend pas qu'il est déjà en cours ou terminé.
  def self.clone_card_table_content(source_table, target_table, project, creator)
    target_table.children.where(recordable_type: "CardColumn").destroy_all

    colonnes = source_table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at)
    nouvelles = colonnes.map.with_index do |colonne, i|
      Recording.compose!(bucket: project, creator: creator, parent: target_table, position: i,
                         recordable: CardColumn.new(kind: colonne.recordable.kind,
                                                    color: colonne.recordable.color,
                                                    on_hold_enabled: colonne.recordable.on_hold_enabled),
                         title: colonne.title)
    end
    triage = nouvelles.find { |c| c.recordable.kind == "triage" } || nouvelles.first
    return unless triage

    colonnes.each do |colonne|
      colonne.children.where(recordable_type: "Card").active.order(:position, :created_at).each do |carte|
        nouvelle = Recording.compose!(bucket: project, creator: creator, parent: triage,
                                      recordable: Card.new, title: carte.title)
        copier_texte_riche(carte.recordable.content, nouvelle.recordable, :content)
      end
    end
  end

  # Les événements gardent leurs dates ABSOLUES : les dates relatives à
  # l'instanciation font l'objet de leur propre issue (#811), et les inventer ici
  # produirait deux mécaniques concurrentes. Les occurrences GÉNÉRÉES d'une série
  # (`recurrence_role: "instance"`) sont sautées — les recopier ferait naître des
  # doublons que plus rien ne rattache à leur série. La récurrence elle-même
  # n'est pas reconduite : un événement de modèle renaît en événement simple.
  def self.clone_schedule_content(source_schedule, target_schedule, project, creator)
    source_schedule.children.where(recordable_type: "ScheduleEntry").active
                   .without_cancelled_events # ISC-1038 (#1161) — un événement annulé ne se duplique pas
                   .where.not(id: instances_de_serie(source_schedule))
                   .order(:created_at, :id).each do |entree|
      evenement = entree.recordable
      nouvelle = Recording.compose!(bucket: project, creator: creator, parent: target_schedule,
                                    recordable: ScheduleEntry.new(starts_at: evenement.starts_at,
                                                                  ends_at: evenement.ends_at,
                                                                  all_day: evenement.all_day,
                                                                  location: evenement.location),
                                    title: entree.title)
      copier_texte_riche(evenement.notes, nouvelle.recordable, :notes)
    end
  end

  def self.instances_de_serie(source_schedule)
    source_schedule.children.where(recordable_type: "ScheduleEntry")
                   .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                   .where("se.recurrence_role = ?", "instance").select(:id)
  end

  # Copier un corps ActionText. On assigne le `Content` lui-même et non son rendu
  # (`to_s` rendrait les pièces jointes en HTML de PARTIAL, qu'on stockerait
  # ensuite comme du contenu — le corps cesserait d'être modifiable). Les pièces
  # jointes restent donc des références : le clone PARTAGE le blob de l'original,
  # il n'en fait pas une copie. C'est le comportement d'un copier-coller, et
  # l'écart est assumé pour cette v1.
  def self.copier_texte_riche(source, cible, methode)
    return if source.blank? || source.body.blank?

    cible.public_send("#{methode}=", source.body)
    cible.save!
  end

  private

  # Compose les catégories/packs par défaut du gabarit qui manquent (par label/nom),
  # sous la ParticipantList de l'activité. Jamais destructif. Renvoie true si ajout.
  def compose_default_pricing!(type, creator)
    list = participant_list_root(creator: creator)
    added = false

    existing_labels = list.children.where(recordable_type: "ParticipantCategory").active
                          .filter_map { |r| r.recordable&.label&.downcase }.to_set
    next_pos = list.children.where(recordable_type: "ParticipantCategory").maximum(:position).to_i
    type.default_categories.each do |c|
      label = c[:label].to_s.strip
      next if label.blank? || existing_labels.include?(label.downcase)
      next_pos += 1
      Recording.compose!(bucket: self, creator: creator, parent: list,
                         recordable: ParticipantCategory.new(label: label, price_cents: c[:price_cents].to_i,
                                                             deposit_cents: c[:deposit_cents].to_i, quota: c[:max_spots], position: next_pos),
                         title: label)
      added = true
    end

    existing_packs = list.children.where(recordable_type: "TrainingPack").active
                         .filter_map { |r| r.recordable&.name&.downcase }.to_set
    pack_pos = list.children.where(recordable_type: "TrainingPack").maximum(:position).to_i
    type.default_packs.each do |p|
      name = p[:name].to_s.strip
      next if name.blank? || existing_packs.include?(name.downcase)
      pack_pos += 1
      Recording.compose!(bucket: self, creator: creator, parent: list,
                         recordable: TrainingPack.new(name: name, price_cents: p[:price_cents].to_i,
                                                      deposit_cents: p[:deposit_cents].to_i, position: pack_pos),
                         title: name)
      added = true
    end

    added
  end

  # ISC-596 — refuse un fichier non-image ou trop lourd avec une erreur lisible
  # (jamais un 500), sur le modèle de User#avatar_must_be_a_reasonable_image.
  def icon_must_be_a_reasonable_image
    return unless icon.attached?

    unless ICON_CONTENT_TYPES.include?(icon.content_type)
      errors.add(:icon, I18n.t("errors.project_icon.invalid_type"))
    end
    if icon.byte_size.to_i > ICON_MAX_BYTES
      errors.add(:icon, I18n.t("errors.project_icon.too_large"))
    end
  end

  def training_refs_in_same_hub
    if training_type && training_type.hub_id != hub_id
      errors.add(:base, "Le type d'activité doit appartenir à ce hub.")
    end
    if training_location && training_location.hub_id != hub_id
      errors.add(:base, "Le lieu de formation doit appartenir à ce hub.")
    end
    # Durcissement : animateur·rices et accès My Semisto accordés sont des
    # contacts DU HUB. Un id d'un autre hub donnerait à cette personne l'accès
    # à l'activité par le portail (`AccessibleActivities`). Contrôlé quand la
    # liste change, pour qu'une ligne ancienne n'empêche pas le reste.
    %i[facilitator_ids access_contact_ids].each do |champ|
      next unless will_save_change_to_attribute?(champ)

      # Seuls les ids AJOUTÉS : un id resté d'un contact supprimé ou fusionné,
      # renvoyé par l'écran avec le reste, ne bloque pas l'enregistrement.
      ids = Array(self[champ]).map(&:to_i) - Array(attribute_in_database(champ)).map(&:to_i)
      next if ids.empty?

      etrangers = ids - Contact.where(hub_id: hub_id, id: ids).pluck(:id)
      errors.add(champ, :other_hub, message: I18n.t("errors.project.contacts_other_hub", default: "ne sont pas des contacts de ce hub")) if etrangers.any?
    end
  end

  # La pièce des @mentions du projet (bug Michael 2026-08-19) : qui PEUT être
  # cité dans un recording de ce bucket = qui peut le VOIR. `all_access` : tout
  # le hub — c'est le sens du mode. `invite_only` : les membres du projet, la
  # même pièce fermée que le chat (ISC-483) — citer quelqu'un du dehors n'a pas
  # de destinataire et fuiterait l'existence du projet.
  public def mentionable_users
    access == "all_access" ? hub.users : members
  end

  # Michael, 2026-10-31 : « sur un projet accessible à tout le hub, le sélecteur
  # affiche tous les membres du hub et on peut assigner quelqu'un qui n'a pas
  # rejoint le projet ». QUI PEUT-ON DÉSIGNER (assigner une tâche ou une carte,
  # prévenir en publiant, animer une rétrospective) = qui peut VOIR le recording,
  # la même pièce que les @mentions. `all_access` : tout le hub, puisque tout le
  # hub voit la tâche dans « Mes tâches ». `invite_only` : les membres seulement,
  # inchangé — désigner quelqu'un du dehors lui poserait une tâche invisible.
  # Une relation (et non un tableau) : les appelants filtrent (`where(id:)`,
  # `pluck`) autant qu'ils listent.
  public def assignable_users
    mentionable_users.par_nom
  end

  def ensure_nova_membership
    project_memberships.find_or_create_by!(user: User.nova)
  rescue ActiveRecord::RecordNotUnique
    nil # race — already a member
  end
end
