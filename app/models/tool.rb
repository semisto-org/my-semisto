class Tool < ApplicationRecord
  KINDS = %w[
    message_board todoset vault card_table campfire questionnaire schedule inbox external_link
    participant_list palette plan reporting designer_map retrospective
  ].freeze

  # Les outils dont l'URL EST la destination : le formulaire déplie un champ
  # URL pour eux, et un projet peut en porter plusieurs (plusieurs liens,
  # plusieurs cartes du Designer).
  URL_KINDS = %w[designer_map external_link].freeze

  # Décision Michael, 2026-08-03 — « masque cet outil pour le moment ».
  #
  # MASQUER n'est pas SUPPRIMER, et les deux listes ci-dessous disent deux choses
  # différentes. `HIDDEN_KINDS` retire l'outil de la vue là où il est déjà
  # installé ; `UNINSTALLABLE_KINDS` ferme seulement la porte d'entrée. Un outil
  # peut donc rester visible chez qui l'a déjà sans qu'on puisse en ajouter un
  # nouveau — c'est exactement ce que Michael a demandé pour Participants,
  # Palette végétale, Plan et Transferts d'e-mails, là où Check-ins disparaît.
  #
  # Rien n'est détruit : les enregistrements restent en base, leurs écrans
  # restent joignables par lien direct, l'API continue de les servir. Le jour où
  # ces outils reviennent, ce sont ces deux constantes qui changent, et rien
  # d'autre — pas une migration, pas une vue.
  HIDDEN_KINDS = %w[questionnaire].freeze
  UNINSTALLABLE_KINDS = (HIDDEN_KINDS + %w[participant_list palette plan inbox]).freeze
  # `external_link` ferme la marche : c'est le seul type qui déplie un champ de
  # plus (l'URL). Le laisser au milieu de la liste faisait sauter le formulaire
  # en cours de choix. L'appartenance vient de la règle, l'ordre du lecteur.
  # La carte du Semisto Designer se range juste avant lui : elle déplie le même
  # champ.
  INSTALLABLE_KINDS = (KINDS - UNINSTALLABLE_KINDS - URL_KINDS + URL_KINDS).freeze

  # LE CHAT N'EST PLUS UN OUTIL DU DOCK (Michael, 2026-10-05). Depuis la
  # Messagerie façon Slack, un salon s'ouvre là-bas ; sur la page du projet il
  # n'a plus de tuile, plus d'entrée dans « Ajouter un outil », plus de case au
  # picker de création. Il se pilote depuis le bouton « Chat » de la barre du
  # projet (`projects/_chat_button`), qui active, désactive et ajoute des salons.
  #
  # Ce n'est NI un masquage NI une porte fermée au sens des listes ci-dessus :
  # le salon reste un `Tool` comme avant, `enabled` dit toujours s'il compte
  # dans la Messagerie (`Campfire.ids_for_member`), le hub peut toujours
  # l'éteindre (`togglable_kinds`), et l'API l'installe comme avant. Seule la
  # page du projet change de geste.
  OFF_DOCK_KINDS = %w[campfire].freeze

  # LE CALENDRIER N'EST PLUS UN ONGLET DU PROJET (Michael, 2026-10-29) : « tout
  # concentrer sur le calendrier global ». Plus d'onglet, plus de ligne dans
  # « Réglages du projet », plus d'entrée dans « Ajouter un outil », plus de
  # case au picker de création ; l'écran du calendrier de projet renvoie à
  # `/calendar` filtré sur le projet.
  #
  # L'outil RESTE installé, et c'est voulu : il est le parent des événements
  # (le lien événement ↔ projet), il fait entrer le projet au calendrier du
  # hub (`Project.with_calendar`) et porte le flux iCal du projet. Un projet
  # neuf le reçoit donc toujours (champ caché du picker), et le premier
  # événement l'installe s'il manque (`Project#schedule_root!`).
  OFF_TAB_KINDS = %w[schedule].freeze

  belongs_to :project
  belongs_to :root_recording, class_name: "Recording", optional: true, inverse_of: :tool_instance

  validates :kind, inclusion: { in: KINDS }
  validates :url, presence: true, if: :url_kind?
  # Une carte du Designer se lit par son numéro : une URL qui n'en porte pas
  # donnerait une tuile qui ne sait rien afficher.
  validate :designer_map_url_reconnue, if: -> { kind == "designer_map" && url.present? }

  before_save :oublier_carte_designer, if: -> { kind == "designer_map" && persisted? && will_save_change_to_url? }
  after_commit :rafraichir_carte_designer_plus_tard, on: %i[create update],
               if: -> { kind == "designer_map" && saved_change_to_url? }

  # ── #1025 — la doctrine ci-dessus, RENDUE PILOTABLE PAR HUB ──────────────────
  #
  # Les deux constantes restent la règle DU PRODUIT : un type non installable le
  # reste, quoi que règle un hub. Ce qui s'ajoute, c'est le réglage D'UN HUB
  # (`hubs.disabled_tools`), et il vaut les DEUX constantes à la fois — masquer
  # là où l'outil est déjà installé ET fermer la porte d'entrée. Un seul des deux
  # effets ne désactiverait rien : masquer sans fermer laisserait réinstaller,
  # fermer sans masquer laisserait l'outil dans les quarante projets qui l'ont.
  #
  # Le hub par défaut est `Current.hub` — le scoping multi-hubs de toute l'app.
  # Il se passe explicitement là où il n'y a pas de requête (tests, tâches).
  def self.disabled_kinds_for(hub = Current.hub) = Array(hub&.disabled_tools).map(&:to_s)

  # Ce qui ne SE MONTRE PAS dans ce hub. Le seul endroit qui additionne les deux
  # règles : tout lecteur passe par ici, ou par le scope `visible` qui l'emploie.
  def self.hidden_kinds_for(hub = Current.hub) = HIDDEN_KINDS + disabled_kinds_for(hub)

  # Ce qu'on peut INSTALLER dans ce hub. Dérivé, jamais recopié.
  def self.installable_kinds_for(hub = Current.hub) = INSTALLABLE_KINDS - disabled_kinds_for(hub)

  # Ce que propose « Ajouter un outil » sur la page du projet : la même liste,
  # moins ce qui ne vit plus dans le dock (le Chat, qui a son propre bouton).
  def self.dock_installable_kinds_for(hub = Current.hub) = installable_kinds_for(hub) - OFF_DOCK_KINDS - OFF_TAB_KINDS

  # « Ce hub propose-t-il cet outil ? » — pour les lecteurs qui raisonnent sur un
  # `kind` et non sur une collection (l'abonnement d'office aux salons).
  def self.hub_offers?(kind, hub = Current.hub) = hidden_kinds_for(hub).exclude?(kind.to_s)

  # Les types qui reçoivent une BASCULE à l'écran des outils. Les non installables
  # n'en reçoivent pas : ils sont posés à la demande par un outil métier (une
  # palette naît d'un design, une liste de participants d'une formation), et leur
  # offrir une commande sans effet serait un bouton qui ment.
  def self.togglable_kinds = INSTALLABLE_KINDS

  scope :enabled, -> { where(enabled: true) }
  # La seule porte par laquelle une vue liste des outils. Posée en scope et non
  # en `reject` dans la vue : sinon chaque nouvel écran qui liste des outils
  # devrait se souvenir du masquage, et un seul oubli le fait réapparaître.
  # Depuis 2026-08-04 elle absorbe AUSSI la bascule par-projet (`enabled`,
  # « Customize tools ») : un outil éteint disparaît de tous les écrans qui
  # passent par cette porte, sans qu'aucun n'ait à y penser. `shown?` est la
  # même règle, à l'instance — pour les collections déjà chargées (cartes de
  # l'accueil), où rappeler le scope relancerait une requête par carte.
  # #1025 — la règle du hub entre ICI, une seule fois : `Project.with_calendar`
  # (merge SQL) et `ProjectsController#show` en héritent sans rien savoir d'elle.
  scope :visible, ->(hub = Current.hub) { where(enabled: true).where.not(kind: hidden_kinds_for(hub)) }

  def shown?(hub = Current.hub) = enabled && self.class.hidden_kinds_for(hub).exclude?(kind)

  # ── #825 — les réglages PAR INSTANCE ─────────────────────────────────────────
  #
  # Un projet peut porter deux Calendriers ou deux Chats ; jusqu'ici les deux se
  # comportaient exactement pareil. Ce registre dit, pour chaque `kind`, quels
  # réglages existent et ce qu'ils valent QUAND ILS NE SONT PAS ÉCRITS — et ce
  # défaut est toujours le comportement d'avant. Une instance installée hier n'a
  # donc rien dans son `settings` et ne bouge pas d'un pouce.
  #
  # C'est aussi le seul endroit qui autorise une clé : `ToolsController` borne
  # son `permit` là-dessus, si bien qu'un `settings[auto_subscribe]` posté sur un
  # Calendrier par un formulaire forgé n'est pas écrit — il n'existe pas pour ce
  # type.
  SETTING_DEFAULTS = {
    # Calendrier : « Afficher les tâches datées ». Coupé, l'instance ne montre
    # que des événements — dans ses vues ET dans son flux iCal.
    "schedule" => { "show_dated_todos" => true },
    # Chat : « Abonner les membres du projet ». Coupé, personne n'est abonné
    # d'office et la salle ne « se réveille » pas (#795) : seuls la cloche et
    # les @mentions font parler l'instance.
    "campfire" => { "auto_subscribe" => true }
  }.freeze

  def self.setting_keys_for(kind) = SETTING_DEFAULTS.fetch(kind, {}).keys

  def setting_keys = self.class.setting_keys_for(kind)

  # `settings` peut contenir la clé à `nil` (un formulaire qui poste un champ
  # vide) : `fetch` seul rendrait `nil` là où l'on attend le défaut. D'où le
  # passage explicite par la présence de la valeur.
  def setting(key)
    default = SETTING_DEFAULTS.dig(kind, key.to_s)
    value = settings.is_a?(Hash) ? settings[key.to_s] : nil
    value.nil? ? default : value
  end

  # Le Calendrier de cette instance mêle-t-il les tâches datées aux événements ?
  def show_dated_todos? = setting("show_dated_todos") != false

  # Ce Chat abonne-t-il d'office les membres du projet ?
  def auto_subscribe? = setting("auto_subscribe") != false

  def settings_editable? = setting_keys.any?

  # ── Parité interface ↔ API — LES GESTES D'UNE INSTANCE, au modèle ──────────
  #
  # Ils vivaient dans `ToolsController` (#808, #825) ; l'API les appelle aussi
  # (`PATCH/DELETE /api/v1/projects/{id}/tools/{tool_id}`), donc la règle monte
  # ici plutôt que d'être recopiée.

  INSTANCE_FIELDS = %w[enabled name url description].freeze

  # #808 — le nom, l'URL et la description d'une INSTANCE, et la bascule
  # `enabled` (ÉTEINDRE, pas supprimer). Un nom vidé retombe sur le défaut du
  # hub (`display_name`) : c'est ainsi qu'on ANNULE un renommage. L'URL n'est
  # acceptée que d'un lien externe. #825 — les réglages sont bornés PAR TYPE
  # (`SETTING_DEFAULTS`) et castés en booléens. Rend le booléen d'`update` :
  # une URL vidée sur un lien externe est refusée par la validation, et le
  # refus se DIT à l'appelant.
  def update_instance(attrs, settings: nil)
    attrs = attrs.to_h.stringify_keys.slice(*INSTANCE_FIELDS)
    attrs["name"] = attrs["name"].presence if attrs.key?("name")
    attrs.delete("url") unless url_kind?
    settings_list = cast_settings(settings)
    attrs["settings"] = self.settings.merge(settings_list) if settings_list.any?
    return false unless update(attrs)

    # 2026-10-28 — l'onglet et le titre de sa page disent le même nom : un
    # outil renommé renomme sa racine (le titre en tête de l'écran de l'outil).
    root_recording.update!(title: display_name) if saved_change_to_name? && root_recording && root_recording.title != display_name
    true
  end

  # Les réglages arrivent en cases à cocher : « présent » vaut vrai. On ne lit
  # que les clés déclarées pour ce type — un jsonb qui mélangerait `"0"`,
  # `false` et `nil` pour dire la même chose serait illisible six mois plus tard.
  def cast_settings(raw)
    raw = raw.to_unsafe_h if raw.respond_to?(:to_unsafe_h)
    return {} unless raw.is_a?(Hash) && setting_keys.any?

    raw = raw.stringify_keys
    setting_keys.filter_map { |key| [ key, ActiveModel::Type::Boolean.new.cast(raw[key]) ] if raw.key?(key) }.to_h
  end

  # #808 — on ne retire que ce dont personne ne se sert : un lien externe à tout
  # moment, toute autre instance seulement VIDE.
  def removable? = url_kind? || empty?

  def url_kind? = URL_KINDS.include?(kind)

  # #808 — une instance d'outil se RETIRE quand elle est vide. « Vide » ne veut
  # pas dire « sans enfants » : l'installation d'un Tableau de cartes pose ses
  # quatre colonnes (Triage / Normal / Pas maintenant / Terminé). Prises pour du
  # contenu, elles rendraient à jamais irretirable exactement l'outil que
  # l'issue #808 donne en exemple — « un Tableau de cartes ajouté par erreur ».
  # Ce qui compte, c'est ce que quelqu'un y a MIS : pour un tableau, ses cartes ;
  # partout ailleurs, les enfants de la racine. Un outil sans racine (reporting,
  # un agrégat) n'a rien à perdre — il est vide par nature.
  def empty?
    return true if root_recording.nil?

    children = root_recording.children.active
    return children.none? unless kind == "card_table"

    Recording.where(parent_id: children.select(:id)).active.none?
  end

  # Le nom affiché : l'override POSÉ SUR CETTE INSTANCE, sinon le nom par défaut
  # du hub (« Rename project tools »), sinon la clé i18n du type. Renommer une
  # instance ne touche donc jamais le défaut du hub — c'est tout l'intérêt.
  def display_name = name.presence || default_name

  # Le nom qu'aurait l'instance sans renommage — le repli des onglets, et
  # l'indication grisée du champ « nom » dans « Réglages du projet ».
  def default_name
    # Un lien externe sans titre se nomme par son ADRESSE. Lui répondre « Lien
    # externe » ne dirait pas où mène l'onglet.
    return url if kind == "external_link"
    # Une carte du Designer se nomme comme sur le Designer, dès qu'on l'a lue.
    return designer_card["name"] if kind == "designer_map" && designer_card&.dig("name").present?

    project.hub.tool_name_for(kind) || I18n.t("ui.tool_#{kind}", default: kind.to_s.titleize)
  end
  # ── LA CARTE DU SEMISTO DESIGNER (Michael, 2026-10-07) ───────────────────────
  #
  # Ce qu'on a lu de la carte (nom, étape, contour, palette…) est gardé sur
  # l'instance, dans `settings["designer"]`, avec l'heure de lecture. La page du
  # projet ne part donc jamais chercher le Designer pendant qu'elle se rend :
  # elle montre la dernière lecture et, si elle date, en demande une nouvelle
  # en arrière-plan (`DesignerMapRefreshJob`).
  DESIGNER_CARD_TTL = 1.hour

  def designer_map_id = SemistoDesigner.map_id_from(url)

  def designer_card
    card = settings.is_a?(Hash) ? settings["designer"] : nil
    card.is_a?(Hash) ? card : nil
  end

  def designer_card_stale?
    read = Time.zone.parse(designer_card&.dig("fetched_at").to_s) rescue nil
    read.nil? || read < DESIGNER_CARD_TTL.ago
  end

  # Une demande au plus par période : dix rendus de la page ne lancent pas dix
  # lectures quand le Designer tarde à répondre.
  def refresh_designer_card_later
    return unless kind == "designer_map" && SemistoDesigner.configured?

    requested = Time.zone.parse(settings.to_h["designer_requested_at"].to_s) rescue nil
    return if requested && requested > 5.minutes.ago

    update_column(:settings, settings.to_h.merge("designer_requested_at" => Time.current.iso8601))
    DesignerMapRefreshJob.perform_later(self)
  end

  def store_designer_card!(card)
    update_column(:settings, settings.to_h.merge("designer" => card.merge("fetched_at" => Time.current.iso8601)))
  end

  # Tools lay out in columns (left→right) and positions (top→bottom) on the
  # project home. Stable, deterministic order so the no-JS fallback is sane.
  scope :ordered, -> { order(:column, :position, :id) }
  # L'ordre des ONGLETS du projet (2026-10-28) : une seule ligne. Une
  # disposition héritée de l'ancienne grille (positions par colonne) se lit
  # rangée par rangée, de gauche à droite, comme on lisait la grille.
  scope :tab_ordered, -> { order(:position, :column, :id) }

  private

  def designer_map_url_reconnue
    errors.add(:url, :designer_map_url) unless designer_map_id
  end

  # Une autre carte : la lecture de l'ancienne ne vaut plus rien.
  def oublier_carte_designer
    self.settings = settings.to_h.except("designer", "designer_requested_at")
  end

  def rafraichir_carte_designer_plus_tard
    DesignerMapRefreshJob.perform_later(self) if SemistoDesigner.configured?
  end
end
