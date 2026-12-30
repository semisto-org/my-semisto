require "test_helper"

# ── #1204 — L'HABIT DE LA LECTURE SEULE, GARDÉ PAR SA FORME ───────────────────
#
# #1170 a posé la FRONTIÈRE au modèle : toute écriture sur un projet dont on
# n'est pas membre répond 403 (`ProjectWriteGuarded`). Ce banc-ci ne la redouble
# pas. Il tient l'autre moitié : un écran ne doit pas PROPOSER un geste que le
# modèle refusera ensuite.
#
# ── POURQUOI CE BANC INTERDIT UNE FORME, ET NON UNE LISTE D'ÉCRANS ───────────
#
# Une liste d'écrans écrite à la main se périme au premier outil ajouté, et rien
# ne le dit. Ici, DEUX choses sont dérivées et non recopiées :
#
#   1. LES ÉCRANS. La liste vient de `Tool::KINDS` — le registre des outils du
#      produit. Un type d'outil neuf entre dans ce banc le jour où il entre dans
#      la constante, sans qu'on y pense. Un type qu'on oublierait de router y est
#      signalé (`ECRANS_PAR_KIND` doit couvrir `Tool::KINDS`, et un test le
#      vérifie) plutôt que silencieusement sauté.
#
#   2. LES GESTES. On ne cherche pas des `data-testid` nommés un par un — on
#      cherche la FORME d'un geste d'écriture dans le DOM rendu : un formulaire
#      non-GET, un lien vers un `…/new` ou un `…/edit`, un `data-turbo-method`.
#      Un bouton neuf rougit sans qu'on ait à l'inscrire quelque part.
#
# LES DEUX EXCEPTIONS, NOMMÉES :
#
#   · LE BOOKMARK passe — décision explicite de Michael du 2026-09-09, « aucune
#     action qui crée des données sur le projet — si ce n'est faire un bookmark ».
#     `Bookmark` n'est pas gardé au modèle non plus : les deux moitiés disent la
#     même chose.
#   · LES FORMULAIRES GET (filtres, tris, recherche) ne sont pas des écritures.
#     Ils ne sont donc pas cherchés : le balayage ne retient que les `method=post`.
#
# La lecture, elle, doit RESTER : chaque écran est aussi vérifié `:success` et le
# banc échouerait si l'on « réglait » un geste visible en refermant l'écran.
class GestesDecritureLectureSeuleTest < ActionDispatch::IntegrationTest
  # Les gestes d'écriture, par leur FORME. `form` est filtré ensuite sur sa
  # méthode : `form_with` rend `method="post"` pour tout ce qui n'est pas un GET,
  # le vrai verbe voyageant dans `_method`.
  SELECTEURS_ECRITURE = [
    "form",
    "a[href*='/new']",
    "a[href$='/edit']",
    "a[data-turbo-method]",
    "button[data-turbo-method]",
    "a[data-testid]"
  ].freeze

  # Les écrans de GESTION que leur URL ne trahit pas : « Modifier les
  # catégories… » pointe sur `…/categories`, pas sur `…/edit`. Ce cas-là a
  # échappé au premier balayage et s'est vu À L'ŒIL sur la capture de la PR —
  # d'où cette seconde lecture par le NOM du geste, et d'où la règle qui va avec :
  # une garde de forme réduit le travail de l'œil, elle ne le remplace pas.
  #
  # Le mot est borné (`-new-`, pas `newest`) : sans ça, « Trier par le plus
  # récent » (`mb-sort-newest`) passerait pour une création.
  TESTID_DECRITURE = /(?:\A|-)(?:new|edit|nouveau|nouvelle|ajouter|supprimer)(?:-|\z)/

  # Le seul geste toléré, et il est le même qu'au modèle.
  BOOKMARK = "pt-bookmark".freeze

  # kind d'outil → le helper de chemin de son écran. `reporting` n'a pas de
  # recording racine (c'est une lecture agrégée) ; `external_link` et
  # `designer_map` (`Tool::URL_KINDS`) sont des liens sortants : aucun n'a
  # d'écran d'outil à balayer. Les nommer ici plutôt que les omettre — un
  # silence ne se relit pas.
  # `campfire` : le chat n'a plus d'écran d'outil (2026-12), `/campfires/:id` redirige
  # vers la Messagerie (la Messagerie v1 `/messaging` a ses propres gestes, tenus
  # par `ProjectWriteGuarded` au modèle).
  SANS_ECRAN = (Tool::URL_KINDS + %w[reporting campfire]).freeze
  # Le Calendrier n'a plus d'écran à lui (2026-10-29) : son adresse renvoie au
  # calendrier du hub. Sa racine reste installée (elle porte les événements).
  # Check-ins (outil caché, décision 2026-12-04) : sans écran React, son adresse
  # v1 redirige vers le projet.
  REDIRIGES = Tool::OFF_TAB_KINDS + %w[questionnaire]
  ECRANS_PAR_KIND = {
    "message_board" => :message_board_path,
    "todoset" => :todoset_path,
    "card_table" => :card_table_path,
    "vault" => :vault_path,
    "inbox" => :inbox_path,
    "participant_list" => :participant_list_path,
    "palette" => :palette_path,
    # D15 — l'outil s'appelle « plan », son recordable est la scène Concept.
    "plan" => :concept_path,
    # 2026-10-27 — la racine de l'outil « Rétrospective » est la liste des rétros.
    "retrospective" => :retrospective_board_path
  }.freeze

  # ── DEUX CONSTATS MESURÉS, ÉCRITS PLUTÔT QUE CONTOURNÉS ─────────────────────
  #
  # 1. LA CONCEPTION NE S'OUVRE PAS EN LECTURE. `ConceptsController` résout sa
  #    scène par `Recording.readable_with_design_coordination` (#1059/ISC-950) et
  #    non par `openable_recordings` : un membre du hub non membre du projet y
  #    prend un 404, là où tous les autres outils du même projet s'ouvrent. Ce
  #    n'est PAS le sujet de cette issue — la doctrine de lecture appartient à
  #    #1170 et à l'ISA, et le périmètre le dit — mais ce n'est pas une raison
  #    pour la sauter en silence : l'écran est donc vérifié FERMÉ. Le jour où la
  #    Conception s'ouvrira, ce test rougira et réclamera son balayage.
  LECTURE_NON_OUVERTE = %w[plan].freeze

  # 2. LA BOÎTE MAIL N'A AUCUN GESTE D'ÉCRITURE, MÊME POUR UN MEMBRE — « on ne
  #    crée pas un email reçu » (`ProjectsHelper::NO_NEW_ACTION`). La réciproque
  #    (« un membre garde ses gestes ») ne peut donc rien prouver là ; l'exiger
  #    quand même ferait rougir un écran juste.
  SANS_GESTE_MEME_POUR_UN_MEMBRE = %w[inbox].freeze

  setup do
    @hub = hubs(:wallonie)
    @proprio = users(:one)   # admin du hub, membre du projet
    @lecteur = users(:two)   # membre du hub, PAS du projet
    Membership.find_or_create_by!(user: @lecteur, hub: @hub) { |m| m.role = "member" }

    @projet = Project.create!(hub: @hub, name: "Cursus 2026-2027", kind: "circle",
                              creator: @proprio, access: "invite_only")
    @projet.project_memberships.find_or_create_by!(user: @proprio)

    @racines = {}
    (Tool::KINDS - SANS_ECRAN).each do |kind|
      @racines[kind] = @projet.install_tool!(kind: kind, creator: @proprio).root_recording
    end

    # Du CONTENU réel dans chaque outil : un écran vide ne rend pas ses lignes,
    # donc ne rend pas les gestes portés par ses lignes — un banc sur des outils
    # vides passerait sans rien prouver.
    @message = composer(@racines["message_board"], Message.new(body: "Compte rendu"), "Réunion du 9 septembre")
    @todolist = composer(@racines["todoset"], Todolist.new, "Préparer le cursus")
    @todo = composer(@todolist, Todo.new, "Écrire le programme")
    @document = composer(@racines["vault"], Document.new, "Charte du verger")
    @evenement = composer(@racines["schedule"],
                          ScheduleEntry.new(starts_at: 2.days.from_now, ends_at: 2.days.from_now + 1.hour),
                          "Journée de terrain")
  end

  # ── LES ÉCRANS D'OUTIL ──────────────────────────────────────────────────────

  test "aucun geste d'écriture sur les écrans d'outil d'un projet lu sans en être membre" do
    connecter(@lecteur)
    ecrans_doutil.each { |nom, chemin| assert_ecran_sans_geste(nom, chemin) }
  end

  test "aucun geste d'écriture sur les écrans d'ÉLÉMENT d'un projet lu sans en être membre" do
    connecter(@lecteur)
    ecrans_delement.each { |nom, chemin| assert_ecran_sans_geste(nom, chemin) }
  end

  test "aucun geste d'écriture sur la page du projet lui-même" do
    connecter(@lecteur)
    # La page v1 reste servie en `?ancienne=1` ; la page ordinaire est l'accueil React (la même règle y est
    # prouvée par `AccueilDuProjet.test.tsx` : lecture seule, rien qui écrive).
    assert_ecran_sans_geste("page du projet", project_path(@projet, ancienne: 1))
    get project_path(@projet)
    assert_redirected_to "/app/projects/#{@projet.id}"
  end

  # ── LA RÉCIPROQUE : LA CORRECTION NE RETIRE RIEN À QUI A LE DROIT ───────────
  #
  # Sans ce banc, masquer TOUT passerait les trois tests ci-dessus.

  test "un membre du projet, lui, voit toujours ses gestes sur chaque écran d'outil" do
    connecter(@proprio)
    ecrans_doutil(sauf: SANS_GESTE_MEME_POUR_UN_MEMBRE).each do |nom, chemin|
      get chemin
      assert_response :success, "#{nom} : #{chemin}"
      assert gestes_decriture(response.body).any?,
             "#{nom} (#{chemin}) : un MEMBRE doit garder ses gestes — la lecture seule ne déborde pas"
    end
  end

  test "un membre du projet garde ses gestes sur les écrans d'élément" do
    connecter(@proprio)
    ecrans_delement.each do |nom, chemin|
      get chemin
      assert_response :success, "#{nom} : #{chemin}"
      assert gestes_decriture(response.body).any?, "#{nom} (#{chemin}) : les gestes d'un membre restent"
    end
  end

  # ── LE BOOKMARK RESTE OFFERT ────────────────────────────────────────────────

  test "le bookmark est rendu au lecteur non membre, sur chaque écran d'élément" do
    connecter(@lecteur)
    ecrans_delement.each do |nom, chemin|
      get chemin
      assert_select "[data-testid=#{BOOKMARK}]", 1,
                    "#{nom} : le bookmark est la seule action tolérée (Michael, 2026-09-09) — le masquer est une régression"
    end
  end

  # ── LA PORTE DE SORTIE, À LA PLACE DU GESTE MASQUÉ ─────────────────────────

  test "la barre d'un écran d'outil offre « Demander l'accès » là où vivaient ses actions" do
    connecter(@lecteur)
    get message_board_path(@racines["message_board"], ancienne: 1)
    assert_response :success
    assert_select "[data-testid=pt-lecture-seule]", 1
    assert_select "[data-testid=pt-demander-acces]", 1
  end

  test "un membre ne voit jamais la pastille de lecture seule" do
    connecter(@proprio)
    get message_board_path(@racines["message_board"], ancienne: 1)
    assert_select "[data-testid=pt-lecture-seule]", 0
  end

  # ── LE CONSTAT MESURÉ SUR LA CONCEPTION, TENU PAR UN TEST ───────────────────

  test "la Conception reste fermée au lecteur non membre — constat de #1204, décision de #1170" do
    connecter(@lecteur)
    LECTURE_NON_OUVERTE.each do |kind|
      get send(ECRANS_PAR_KIND.fetch(kind), @racines.fetch(kind))
      assert_response :not_found,
                      "l'outil #{kind} s'ouvre désormais en lecture : il faut le faire entrer dans le " \
                      "balayage des gestes d'écriture ci-dessus, et retirer son nom de LECTURE_NON_OUVERTE"
    end
  end

  # ── LA GARDE DE LA GARDE : le registre des écrans suit le registre des outils ─

  test "chaque type d'outil du produit a un écran dans ce banc" do
    couverts = (ECRANS_PAR_KIND.keys + SANS_ECRAN + REDIRIGES).sort
    assert_equal Tool::KINDS.sort, couverts,
                 "un type d'outil est apparu dans Tool::KINDS sans entrer ici : ajoutez son écran " \
                 "(ou nommez-le dans SANS_ECRAN en disant pourquoi) — sinon la lecture seule n'y est plus prouvée"
  end

  # ── L'ÉCRAN NE REMPLACE PAS LA FRONTIÈRE ───────────────────────────────────
  #
  # Le rappel qui empêche la dérive inverse : si un jour quelqu'un « réglait » ce
  # banc en retirant la garde du modèle, ce test-ci rougirait.

  test "forcer la route d'écriture répond 403 même sans bouton à l'écran" do
    connecter(@lecteur)
    assert_no_difference -> { Recording.where(recordable_type: "Comment").count } do
      post message_comments_path(@message), params: { comment: { body: "forgé à la main" } }
    end
    assert_response :forbidden, "masquer un bouton n'est pas une sécurité : la garde reste au modèle"
  end

  private
    def composer(parent, recordable, titre)
      Recording.compose!(bucket: @projet, creator: @proprio, parent: parent,
                         recordable: recordable, title: titre)
    end

    def connecter(user)
      sign_in_as user
      post switch_hub_path(@hub)
    end

    def ecrans_doutil(sauf: [])
      ECRANS_PAR_KIND.filter_map do |kind, helper|
        racine = @racines[kind]
        next unless racine
        next if LECTURE_NON_OUVERTE.include?(kind) || sauf.include?(kind)

        [ "outil #{kind}", send(helper, racine, ancienne: 1) ]
      end
    end

    # La carte n'est plus ici : sa page v1 n'est servie qu'à une session Academy, que seul un membre lit
    # (`Project.readable_in_hub`). La carte en lecture seule d'un projet ordinaire vit en React, et sa règle se
    # prouve dans `api_my_project_card_table_test` (lecteur d'un projet invite_only : aucune écriture),
    # `api_gestes_de_l_element_test` (le signet seul reste permis) et le vitest `TableauDeCartes.test.tsx`
    # (Page d'une carte, lecture seule).
    #
    # Le message non plus (#293) : sa page v1 redirige vers l'app React, y compris pour un lecteur. Sa règle se
    # prouve dans `api_my_project_message_write_test` (lecteur : 403 `read_only_project` partout), `project_read_only_test`
    # (`edit` absent de la page d'un message pour un lecteur), `api_my_project_message_test` (lecteur : lit, mais ne commente ni ne suit) et le vitest
    # `Message.test.tsx` (projet en lecture seule : ni composeur, ni Suivre, ni gestes, ni Modifier).
    #
    # Le document non plus (#294) : sa page v1 redirige vers l'app React, y compris pour un lecteur. Sa règle se
    # prouve dans `api_my_project_documents_test` (lecteur : lit, `edit` nul, 403 `read_only_project` au composeur,
    # à la publication et à la correction), `api_gestes_de_l_element_test` (le signet seul reste permis, aucun autre
    # geste offert à qui n'est pas membre) et le vitest `Document.test.tsx` (lecteur : tout se lit, aucun geste).
    def ecrans_delement
      {
        "liste de tâches" => todolist_path(@todolist, ancienne: 1),
        "tâche" => todo_path(@todo, ancienne: 1)
      }.to_a
    end

    def assert_ecran_sans_geste(nom, chemin)
      get chemin
      assert_response :success,
                      "#{nom} (#{chemin}) : la LECTURE doit rester ouverte — un 404 ne « règle » pas un bouton de trop"
      trouves = gestes_decriture(response.body)
      assert_empty trouves,
                   "#{nom} (#{chemin}) — geste(s) d'écriture rendu(s) à un lecteur non membre :\n  " +
                   trouves.join("\n  ")
    end

    # Le balayage : DANS `<main>` seulement. L'en-tête, la My Bar et les tiroirs
    # du shell portent des gestes qui n'appartiennent à aucun projet (se
    # déconnecter, marquer une notification lue) ; les compter ferait rougir tout
    # écran pour une raison étrangère à l'issue.
    def gestes_decriture(html)
      main = Nokogiri::HTML(html).at("main")
      return [] unless main

      main.css(SELECTEURS_ECRITURE.join(", ")).filter_map do |noeud|
        next if bookmark?(noeud)
        next if noeud.name == "form" && (noeud["method"] || "get").downcase == "get"
        # `a[data-testid]` ratisse large exprès : on ne garde que ceux dont le NOM
        # dit un geste d'écriture. Les liens déjà pris par leur URL passent, eux,
        # par les sélecteurs précédents.
        next if lien_nomme_sans_ecriture?(noeud)

        "<#{noeud.name}> #{noeud["action"] || noeud["href"]} #{"[#{noeud["data-testid"]}]" if noeud["data-testid"]}".squish
      end
    end

    # Un `<a>` retenu par le seul `data-testid` ne compte que si son NOM dit un
    # geste d'écriture ET que son URL ne l'a pas déjà dénoncé.
    def lien_nomme_sans_ecriture?(noeud)
      return false unless noeud.name == "a"

      href = noeud["href"].to_s
      return false if href.include?("/new") || href.end_with?("/edit") || noeud["data-turbo-method"]

      !noeud["data-testid"].to_s.match?(TESTID_DECRITURE)
    end

    def bookmark?(noeud)
      noeud["data-testid"] == BOOKMARK || noeud.css("[data-testid=#{BOOKMARK}]").any?
    end
end
