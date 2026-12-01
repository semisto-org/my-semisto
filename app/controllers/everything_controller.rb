class EverythingController < ApplicationController
  before_action :require_hub

  # Everything (Basecamp art. 1162, ISC-46) — aggregates ALL the hub's content
  # cross-project, grouped by tool type, in reverse-chronological order, scoped
  # strictly to what the current user may see (hub + project access). Each tool
  # is a facet over the single Recording spine, never a parallel table.

  # ISC-628 (#772) — « La totale » N'EST PLUS une page agrégée : c'est un LANCEUR
  # à quatre cartes, et le contenu vit derrière elles, un écran par carte. Le
  # relevé du 2026-08-20 (VISUAL-SPEC §23) : chez eux `/everything` ne montre
  # QUE quatre cartes — All messages, All docs & files, All tasks, All comments.
  # Décision Michael du 2026-08-20 : on adopte leur lanceur.
  #
  # Les quatre écrans, et ce que chacun agrège. La table est la source unique :
  # le lanceur en tire ses cartes, les actions leur contenu, et la probe de
  # couverture son inventaire — trois lectures, une seule vérité.
  #
  # Deux regroupements méritent d'être justifiés, parce qu'ils ne tombent pas de
  # la table de Basecamp et qu'ils évitent une PERTE :
  #
  #   • `InboxForward` va dans MESSAGES. Un email transféré dans un projet
  #     atterrit sur son tableau de messages ; il se lit comme un message, pas
  #     comme une catégorie à part.
  #   • `Answer` (réponse de check-in) va dans COMMENTAIRES. C'est une réponse
  #     écrite à une question récurrente — le registre du commentaire.
  #
  # Sans ces deux rattachements, passer de sept sections à quatre cartes ferait
  # DISPARAÎTRE deux types déjà agrégés. Une page qui s'appelle « La totale » n'a
  # pas le droit de mentir par omission — c'était déjà la leçon d'ISC-46.
  SCREENS = [
    [ "messages", %w[Message InboxForward] ],
    [ "files",    %w[Document Upload CloudLink] ],
    [ "tasks",    %w[Todo Card] ],
    [ "comments", %w[Comment Answer] ]
  ].freeze

  # L'icône de carte de chaque écran, en 48 px comme le relevé.
  #
  # Des noms de `NAV_ICONS` et NON des types de recordable passés à
  # `recordable_icon` : cette table-là fait pointer `Message` ET `Comment` sur le
  # même glyphe (`message_board`), ce qui donnait DEUX cartes identiques sur
  # quatre — vu en capture. Quatre cartes dont deux se ressemblent, ce n'est plus
  # un lanceur, c'est une devinette. Le glyphe d'une carte est un choix de cette
  # page ; il ne se déduit pas du type qu'elle agrège. Un banc tient la
  # distinction.
  SCREEN_ICON = { "messages" => "message_board", "files" => "vault",
                  "tasks" => "todoset", "comments" => "comment" }.freeze

  # Recordable types that have a content screen behind the launcher.
  AGGREGATED_TYPES = SCREENS.flat_map(&:last).freeze

  # Les types qui n'ont VOLONTAIREMENT pas de section, et pourquoi. Écrit ici
  # plutôt que déduit d'un silence : « La totale » promet tout le contenu, et une
  # omission non écrite est indiscernable d'un oubli. Tenu par une probe.
  NOT_AGGREGATED = {
    "Campfire" => "racine d'outil : le salon EST l'outil, il vit au dock du projet",
    "CardTable" => "racine d'outil : le tableau EST l'outil ; ce sont ses cartes qui sont du contenu",
    "Inbox" => "racine d'outil : ce sont les emails transférés qui sont du contenu",
    "MessageBoard" => "racine d'outil : ce sont les messages qui sont du contenu",
    "ParticipantList" => "racine d'outil : ce sont les inscrits qui la remplissent",
    "Palette" => "racine d'outil : ce sont les espèces retenues qui la remplissent",
    "Concept" => "racine d'outil : ce sont ses patches et marqueurs qui la remplissent",
    "Patch" => "élément du canvas : il se lit sur la scène Concept, pas en flux",
    "PatchItem" => "ligne de composition d'un patch, lisible sur la scène",
    "CanvasFeature" => "élément de calque WASPA, lisible sur la scène",
    "SketchLayer" => "calque de croquis : il se dessine et se lit sur la scène Concept",
    "Questionnaire" => "racine d'outil : ce sont les réponses qui sont du contenu",
    # 2026-10-27 — l'outil « Rétrospective » : une rétro est une séance jouée
    # dans son outil, avec ses post-its ; ses commentaires entrent dans la
    # carte « Commentaires » comme les autres.
    "RetrospectiveBoard" => "racine d'outil : ce sont les rétrospectives qui la remplissent",
    "Retrospective" => "séance de rétro, lisible dans l'outil Rétrospective de son projet (ses actions sont des tâches, agrégées comme telles)",
    "RetroNote" => "post-it d'une rétro, lisible sur sa rétrospective",
    "Schedule" => "racine d'outil : ce sont les événements, et ils ont leur propre écran",
    "Todoset" => "racine d'outil : ce sont les tâches qui sont du contenu",
    "Vault" => "racine d'outil : ce sont les documents et fichiers qui sont du contenu",
    "CardColumn" => "contenant : une colonne n'a de sens qu'avec ses cartes, déjà listées",
    "Todolist" => "contenant : une liste n'a de sens qu'avec ses tâches, déjà listées",
    "TodoGroup" => "contenant : un groupe n'a de sens qu'avec ses tâches, déjà listées",
    "ParticipantCategory" => "contenant : une catégorie n'a de sens qu'avec ses inscrits",
    "Question" => "la question d'un check-in ; ce sont ses RÉPONSES qui sont du contenu",
    "ScheduleEntry" => "les événements ont leur propre écran, avec ses vues mois et agenda",
    "HillChartSnapshot" => "un point de mesure daté, lisible sur la colline de sa liste",
    "PlantMarker" => "élément d'un plan, lisible sur le plan lui-même",
    # ISC-931 — un rattachement n'est pas du contenu : c'est une PHRASE sur une
    # photo (« celle-ci montre le pommier »). Il se lit des deux bords où il a du
    # sens — la visionneuse de l'album et la fiche du plant — et nulle part
    # ailleurs. Ses COMMENTAIRES, eux, entrent normalement dans la carte
    # « Commentaires », comme ceux de tout recording visible.
    "WorksitePhotoLink" => "rattachement d'une photo : il se lit dans l'album et sur la fiche de ce qu'il montre",
    "PhaseTransition" => "historique de phase, lisible sur la fiche design",
    "Annotation" => "commentaire ancré, lisible sur son plan",
    "DesignVersion" => "version du plan, lisible dans la timeline de l'éditeur",
    "PlanPublication" => "réglage de la carte publique d'un plan, lisible dans la timeline de l'éditeur",
    "PaletteItem" => "élément d'une palette, lisible sur la palette elle-même",
    "Participant" => "une personne inscrite, pas du contenu : elle a sa fiche et l'annuaire",
    "Contact" => "une personne, pas du contenu : elle a l'annuaire",
    "SessionFeedback" => "un retour attaché à sa séance, lisible avec elle",
    "Timesheet" => "les heures ont leur propre écran (« Mes timesheets »)",
    "TrainingDocument" => "ressource pédagogique d'une activité, lisible avec elle",
    "TrainingPack" => "ressource pédagogique d'une activité, lisible avec elle",
    # 7b.4-V1.x T1 — l'amont : cinq registres qui se lisent ensemble, sur la
    # page « Analyse » de leur design. Les sortir en flux les priverait de leur
    # contexte (une note de terrain isolée ne dit rien du terrain).
    "SiteAnalysis" => "formulaire d'analyse, lisible sur la page Analyse de son design",
    "MethodologyItem" => "point coché d'une trame, lisible avec sa trame",
    "Interview" => "entrevue du porteur, lisible sur la page Analyse de son design",
    "ObservationNote" => "note de terrain, lisible dans le registre d'observations de son design",
    "SoilSample" => "échantillon, lisible dans le registre de sol de son design",
    "Quote" => "devis, lisible dans l'onglet Devis de son design",
    "QuoteLine" => "ligne d'un devis, lisible dans son devis",
    # T9 — le suivi se lit comme un JOURNAL, dans son écran : sorties du
    # flux, ses lignes perdraient le jardin dont elles parlent.
    "PlantRecord" => "ligne du registre des plantes, lisible dans le suivi de son design",
    "Intervention" => "geste d'entretien, lisible dans le journal de suivi",
    "FollowUpVisit" => "visite de suivi, lisible dans le journal de suivi",
    # ISC-1136 — une demande du Terranova Builder ne parle pas du hub qu'on
    # regarde : elle parle du produit. Les quatre cartes agrègent le travail
    # d'un collectif (messages, fichiers, tâches, commentaires) ; une demande
    # d'évolution n'est aucun des quatre, et sa lentille EST son écran — avec
    # ses onglets et, dès B3, ses tris. Ses COMMENTAIRES, eux, entrent
    # normalement dans la carte « Commentaires », comme ceux de tout recording
    # visible.
    "BuilderRequest" => "la lentille Terranova Builder EST son écran ; une demande parle du produit, pas du hub qu'on regarde",
    # 2026-10-24 — le Playbook est un manuel qu'on LIT dans son écran, chapitre
    # par chapitre, avec ses brouillons gardés par ses propres droits ; ses
    # commentaires entrent dans la carte « Commentaires » comme les autres.
    "PlaybookChapter" => "chapitre du Playbook, lisible dans le Playbook (sommaire et chapitres)",
    "PlaybookPage" => "page du Playbook, lisible dans le Playbook, où ses brouillons sont gardés par les droits du chapitre"
  }.freeze

  # Plafond PAR ÉCRAN — chaque écran a le sien, et c'est le point d'ISC-46 (E3) :
  # une limite globale partagée laissait un outil bavard affamer les autres.
  # Découper en quatre écrans ne dispense pas de la règle, elle la rend plus
  # évidente : un écran, une requête, sa limite.
  PER_GROUP_LIMIT = 50

  # Le LANCEUR. Quatre cartes, rien d'autre — c'est tout ce que leur écran fait.
  def index
    @screens = SCREENS.map(&:first)
  end

  # Les quatre destinations. Une action par écran plutôt qu'une action
  # paramétrée : chacune a sa route nommée, son titre et son fil d'Ariane, et un
  # `params[:screen]` sur une route unique aurait rendu ces quatre écrans
  # indiscernables dans les logs comme dans les tests.
  def messages = render_screen("messages")
  def files    = render_screen("files")
  def tasks    = render_screen("tasks")
  def comments = render_screen("comments")

  private

  # Le contenu d'UN écran : son type, sa limite, son filtre par personne.
  def render_screen(key)
    @key   = key
    @types = SCREENS.to_h.fetch(key)

    # Filtre par personne — il vivait sur la page agrégée ; il suit sur chaque
    # écran plutôt que de disparaître avec elle. Borné aux membres du hub : aucun
    # id d'un autre hub ne peut être sélectionné.
    @people    = current_hub.users.par_nom
    @person_id = params[:person_id].presence
    @person_id = nil unless @person_id && @people.exists?(id: @person_id)

    # L'isolation est en SQL (`visible_to`) : ni un autre hub ni un projet
    # inaccessible ne peut produire une ligne. Quatre écrans, c'est quatre
    # portes — elles passent toutes par celle-ci, jamais à côté.
    scope = Recording.visible_to(Current.user, current_hub).active
    scope = scope.where(creator_id: @person_id) if @person_id

    @items = scope.of_tool(@types)
                  .reverse_chronological
                  .preload(:bucket, :creator, :recordable)
                  .limit(PER_GROUP_LIMIT)
                  .to_a
    render :screen
  end
end
