require "test_helper"

# LE REGISTRE DES ÉTATS VIDES — un seul, et la probe qui NOMME les écrans qui
# s'en écartent.
#
# Relevé IN SITU au `getComputedStyle` sur leur `section.blank-slate` le
# 2026-08-03, écran Check-ins vide, viewport 616×757, thème CLAIR
# (Reference/Basecamp/VISUAL-SPEC.md §14) :
#
#   480 × 155 · border 2px dashed rgb(255,232,139) · radius 8 · padding 16
#   background rgb(255,255,255) · flex ROW · align-items center · gap 8
#   text-align START · svg 24 px + contenu 14 px / 400
#
# Chez nous, TROIS registres coexistaient pour la même idée : la pile centrée
# de `shared/empty` (`py-16`, pousse de 64 px, accroche sérif 20 px, corps
# centré), le cadre du chat (`rounded-xl` + fond teinté, en pile, sans icône),
# le cadre des transferts d'e-mails (`rounded-xl` + filet d'un pixel + texte
# centré) — plus des phrases grises nues hors de tout cadre sur six écrans
# d'outil. Trois dessins presque pareils se lisent plus mal qu'un seul dessin
# assumé : l'œil compare et ne sait pas quoi conclure de l'écart.
class EmptyStateRegistryTest < ActionDispatch::IntegrationTest
  # Les outils dont l'écran RACINE, fraîchement installé, n'a rien à montrer.
  #
  # Absents, et pourquoi :
  #   card_table  — l'installation pose quatre colonnes : sa racine n'est
  #                 jamais vide (ses colonnes vides sont un autre état) ;
  #   plan        — son état « sans fond de plan » est une zone de DÉPÔT de
  #                 fichier, une affordance d'upload, pas un état vide (hors
  #                 périmètre de l'issue #582) ;
  #   questionnaire : Check-ins, outil caché : son adresse v1 redirige vers le
  #                 projet en React (décision 2026-12-04) ;
  #   external_link / reporting — pas d'écran de recording racine ;
  #   schedule    — son écran racine n'est JAMAIS vide au sens du DOM, et c'est
  #                 une décision mesurée, pas un oubli. Depuis #590 (§12) la vue
  #                 par défaut est l'agenda, et l'agenda rend « un jour sans
  #                 événement APPARAÎT QUAND MÊME » : un calendrier sans le
  #                 moindre événement affiche donc la suite complète des jours
  #                 de sa fenêtre. Il n'y a pas d'écran blanc à meubler. Le
  #                 registre reste posé sur la liste « Prochains événements »
  #                 de la vue grille (`schedules/show.html.erb`), qui, elle,
  #                 peut être vide.
  #                 J'ai essayé l'inverse pendant ce rebase — ajouter `schedule`
  #                 ici — et la probe a eu raison contre moi : y répondre aurait
  #                 voulu dire poser un état vide par-dessus une décision écrite
  #                 et mesurée de #580/#590. Une décision du projet ne se
  #                 renverse pas au fil d'une passe de composition.
  ECRANS_VIDABLES = {
    "message_board"    => "tableau de messages sans message",
    "todoset"          => "to-dos sans liste",
    "vault"            => "docs et fichiers sans document",
    "inbox"            => "transferts d'e-mails sans e-mail",
    "campfire"         => "chat sans message",
    "palette"          => "palette sans plante",
    "participant_list" => "liste de participants sans participant"
  }.freeze

  # Le partiel pose `empty-state` ; le chat garde `chat-empty`, épinglé par
  # `chat_visual_parity_test.rb` — mais il rend LE MÊME partiel (test plus bas).
  SELECTEUR = "[data-testid=empty-state], [data-testid=chat-empty]".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)
  end

  # --- L'accueil, dernier exempté (H7, boucle accueil) ----------------------
  #
  # L'accueil sans projet rendait encore la pile centrée d'AVANT le registre
  # (py-16, pousse 64 px, accroche 2xl) — le seul écran resté hors de cette
  # probe, et c'est par là qu'il a filé. La copie chaleureuse du design reste
  # (home.empty_title / home.empty_body, CTA « Nouveau projet ») : le partiel
  # a des paramètres pour exactement ça.
  test "l'accueil sans projet rend l'état vide du registre, action comprise" do
    @projet.update!(status: "trashed")

    get root_path
    assert_response :success

    assert_select "[data-testid=empty-state]", 1
    assert_select "[data-testid=empty-state] [data-testid=empty-action][href=?]", new_project_path, 1
    assert_select "[class*=py-16]", 0, "la pile centrée d'avant ne doit pas revenir"
  end

  # --- Le registre, sur un écran de référence -------------------------------

  test "l'état vide est une rangée bordée de pointillés, pas une pile centrée" do
    get tool_screen_path("todoset")
    classes = classes_de_l_etat_vide

    # La structure mesurée : flex ROW (le défaut de `flex`), items-center, gap 8.
    assert_includes classes, "flex", "mesuré chez eux : `display: flex`"
    assert_not_includes classes, "flex-col", "leur bloc est une RANGÉE — icône à gauche, texte à droite"
    assert_includes classes, "items-center", "mesuré : `align-items: center`"
    assert_includes classes, "gap-4", "redesign 2026-10-24 : la pousse de 40 px respire à 16 px du texte"

    # Redesign 2026-10-24 : plus de cadre en pointillés — un fond vert pâle, rayon 14, padding 20.
    assert_not_includes classes, "border-dashed"
    assert_includes classes, "rounded-xl"
    assert_includes classes, "p-5"
    assert_not_includes classes, "py-16", "la pile centrée d'avant respirait sur 128 px de haut"
  end

  # Redesign 2026-10-24 (PR 3) : l'état vide se pose sur le vert pâle de la
  # charte (#eef0dc), sans filet. La parité Basecamp portait sur la structure
  # (rangée, alignement à gauche, action offerte) : elle est gardée.
  test "le fond est le vert pâle de la charte, sans filet" do
    get tool_screen_path("todoset")
    classes = classes_de_l_etat_vide

    assert_includes classes, "bg-vertpale"
    assert_not_includes classes, "border-2"
    assert_not_includes classes, "bg-white"
  end

  # Contre-intuitif, et mesuré : `text-align: start`. Le texte centré d'avant
  # obligeait l'œil à chercher le début de chaque ligne.
  test "le texte est aligné à gauche, dans un conteneur à l'échelle" do
    get tool_screen_path("todoset")
    bloc = css_select(SELECTEUR).first

    assert_not_includes bloc.to_s, "text-center", "mesuré : `text-align: start`"
    assert_not_includes bloc.to_s, "mx-auto max-w-xs", "le corps ne se recentre plus sur lui-même"

    contenu = bloc.css("div").first
    assert contenu, "le bloc porte un conteneur de texte, comme leur `div.blank-slate__content`"
    assert_includes contenu["class"].to_s, "text-sm", "mesuré : 14 px (15 chez nous, plancher de lisibilité)"
    assert_includes contenu["class"].to_s, "font-normal", "mesuré : poids 400"
  end

  # 480 mesurés ; `max-w-lg` = 512 est le cran d'échelle le plus proche. L'écart
  # de 32 px est consigné dans VISUAL-PARITY, pas caché.
  test "le bloc est borné et centré dans le panneau" do
    get tool_screen_path("todoset")
    classes = classes_de_l_etat_vide

    assert_includes classes, "max-w-lg"
    assert_includes classes, "mx-auto", "mesuré : `margin: 0 52px` — centré dans les 584 du panneau"
  end

  # La pousse botanique, signature du design Semisto, ouvre la rangée à 40 px
  # (redesign 2026-10-24 ; elle était à 24 px).
  test "la pousse fait 40 px et ouvre la rangée" do
    get tool_screen_path("todoset")
    svg = css_select("#{SELECTEUR.split(', ').map { |s| "#{s} svg" }.join(', ')}").first

    assert svg, "le bloc ouvre sur la pousse"
    assert_includes svg["class"].to_s, "h-10"
    assert_includes svg["class"].to_s, "w-10"
    assert_includes svg["class"].to_s, "flex-none", "l'icône ne se laisse pas comprimer par un texte long"
    assert_equal "true", svg["aria-hidden"]
  end

  # Doctrine du partiel, conservée : un état vide qui DÉCRIT sans OFFRIR laisse
  # l'utilisateur exactement là où il était.
  test "l'action reste offerte, dans le bloc de contenu" do
    get tool_screen_path("todoset")

    assert_select "[data-testid=empty-state] [data-testid=empty-action]", 1,
      "l'écran to-dos vide propose « Nouvelle liste » — l'action vit DANS le bloc"
  end

  # --- Un seul registre : le chat rend le MÊME partiel ----------------------

  test "l'état vide du chat porte exactement le cadre du registre" do
    get tool_screen_path("todoset")
    reference = classes_de_l_etat_vide

    get tool_screen_path("campfire")
    chat = css_select("[data-testid=chat-empty]").first
    assert chat, "le salon vide porte son état vide"

    assert_equal reference, chat["class"].to_s,
      "le chat avait SON dessin (`rounded-xl`, `bg-humus-50/60`, `p-5`, en pile, sans icône). " \
      "Il rend désormais `shared/empty` : un seul registre, une seule chaîne de classes."
  end

  # Les trois comportements de l'état vide du chat survivent au registre : ils
  # sont épinglés en propre par `chat_visual_parity_test.rb`, ce test-ci vérifie
  # seulement que le passage au partiel ne les a pas emportés.
  test "le chat garde sa copie : il explique ET nomme l'action" do
    get tool_screen_path("campfire")

    assert_select "[data-testid=chat-empty]", text: /conversation informelle du projet/

    gras = css_select("[data-testid=chat-empty] .font-bold").first
    assert gras, "l'action nommée reste en gras — l'emphase fait partie du message"
    assert_equal I18n.t("ui.chat_empty_next"), gras.text.strip
  end

  # --- La complétude : aucun écran d'outil vidable ne l'oublie ---------------

  test "chaque écran d'outil qui peut être vide passe par le registre" do
    manquants = ECRANS_VIDABLES.reject do |kind, _|
      get tool_screen_path(kind)
      response.successful? && css_select(SELECTEUR).size >= 1
    end

    assert_empty manquants.values,
      "Écrans d'outil dont l'état vide n'est pas au registre : " \
      "#{manquants.map { |kind, quoi| "#{kind} (#{quoi})" }.join(', ')}. " \
      "Remède : `<%= render \"shared/empty\", heading: … %>` — une phrase grise nue n'est pas un état vide."
  end

  # Les ÉCRANS D'OUTIL ne gardent aucune phrase grise nue. Une phrase seule,
  # hors de tout cadre, n'annonce pas un état vide : elle se lit comme un écran
  # qui n'a pas fini de charger. La probe précédente dit qu'un état vide EXISTE ;
  # celle-ci dit qu'il n'en reste pas un second, écrit à la main juste à côté.
  #
  # Elle s'arrête aux vues d'écran d'outil — le périmètre de l'issue #582. Les
  # phrases nues des LENTILLES et de My Semisto sont listées comme dette nommée
  # dans `Reference/Basecamp/VISUAL-PARITY.md`, pas converties cette nuit.
  VUES_D_OUTIL = %w[
    message_boards todosets vaults questionnaires inboxes campfires
    schedules palettes participant_lists folders
  ].freeze

  test "aucun écran d'outil ne garde une phrase grise nue à la place du registre" do
    nues = VUES_D_OUTIL.flat_map { |dir| Dir[Rails.root.join("app/views/#{dir}/**/*.html.erb")] }.filter_map do |f|
      source = File.read(f).gsub(/<%#.*?%>/m, "")
      lignes = source.lines.each_with_index.filter_map do |ligne, i|
        # Le motif exact qui traînait sur six écrans : un `<p>` gris dont tout
        # le contenu est une clé i18n d'absence.
        i + 1 if ligne.match?(/<p[^>]*class="[^"]*text-loam-[45]00[^"]*"[^>]*>\s*<%=\s*t\("(ui|[a-z_]+)\.(aucun|aucune|pas_de|vide|.*_vide|.*_empty)/)
      end
      [ f.sub("#{Rails.root}/", ""), lignes ] if lignes.any?
    end

    assert_empty nues,
      "Phrases grises nues restées sur un écran d'outil : " \
      "#{nues.map { |f, l| "#{f}:#{l.join(',')}" }.join(' · ')}. " \
      "Remède : `render \"shared/empty\", heading: …` — le registre vit à un seul endroit."
  end

  private

  def classes_de_l_etat_vide
    bloc = css_select(SELECTEUR).first
    assert bloc, "cet écran devrait porter un état vide au registre"
    bloc["class"].to_s
  end

  # Installe l'outil et rend le chemin de son écran. Les routes suivent toutes
  # `<kind>_path(recording_racine)` — même convention que ShellVisualParityTest.
  def tool_screen_path(kind)
    tool = @projet.tools.find_by(kind: kind) || @projet.install_tool!(kind: kind, creator: @user)
    send("#{kind}_path", tool.root_recording)
  end
end
