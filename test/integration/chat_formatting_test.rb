require "test_helper"

# La mise en forme du chat (C6, puis #597).
#
# Ce fichier a DEUX moitiés, et elles ne bougent pas ensemble.
#
# La moitié RENDU — tout ce qui appelle `chat_body` — n'a PAS été touchée par le
# passage à l'éditeur riche, et c'est délibéré : c'est la preuve de
# non-régression. Les lignes écrites avant #597 gardent leur corps texte et leur
# rendu markdown ; elles se lisent exactement comme la veille. Un test de rendu
# qu'il aurait fallu réécrire aurait dit le contraire.
#
# La moitié COMPOSER, elle, a changé. Il portait un sous-ensemble markdown
# appliqué au rendu (`**gras**`, `_italique_`, `` `code` ``, `> citation`), parce
# que le corps était une chaîne simple lue par les chatbots, par Nova et par la
# recherche. Michael a tranché (#568, verbatim du 2026-08-03) : « il nous faut le
# même éditeur que sur Basecamp ». C'est **Lexxy** — relevé de leur DOM, ce n'est
# pas Trix — et le corps riche se pose À CÔTÉ du corps texte, sans migration.
class ChatFormattingTest < ActionDispatch::IntegrationTest
  include ChatFormattingHelper
  include ActionView::Helpers::TagHelper
  include ActionView::Helpers::OutputSafetyHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @campfire = @project.install_tool!(kind: "campfire", name: "Salon", creator: @user).root_recording
  end

  # LA règle de sécurité : on échappe d'abord, on marque ensuite. L'ordre inverse
  # laisserait passer du HTML écrit par l'auteur du message.
  test "le HTML d'un message est échappé avant toute mise en forme" do
    rendu = chat_body("<script>alert(1)</script> et **gras**")

    assert_no_match(/<script>/, rendu)
    assert_match "&lt;script&gt;", rendu
    assert_match "<strong>gras</strong>", rendu, "la mise en forme s'applique quand même"
  end

  test "gras, italique et code" do
    assert_match "<strong>vendredi</strong>", chat_body("avant **vendredi**")
    assert_match "<em>peut-être</em>", chat_body("c'est _peut-être_ ça")
    assert_match "<code", chat_body("lance `bin/rails test`")
  end

  # Le tiret bas au milieu d'un mot n'est PAS de l'italique : `nom_de_fichier`
  # s'écrit tous les jours dans un chat de chantier.
  test "un tiret bas dans un mot ne devient pas de l'italique" do
    rendu = chat_body("le fichier releve_sol_2026.csv")

    assert_no_match(/<em>/, rendu)
    assert_match "releve_sol_2026.csv", rendu
  end

  test "une URL devient un lien, et son adresse n'est pas échappée" do
    rendu = chat_body("voir https://semisto.org/a?b=1&c=2 merci")

    assert_match 'href="https://semisto.org/a?b=1&amp;c=2"', rendu,
      "l'attribut est échappé une fois par Rails, pas deux"
    # Le TEXTE aussi : en passant l'URL déjà échappée, le lien s'affichait
    # « …?b=1&amp;c=2 » à l'écran. Mon assertion ne portait que sur le `href`.
    assert_match ">https://semisto.org/a?b=1&amp;c=2</a>", rendu
    assert_match 'rel="noopener nofollow"', rendu
  end

  test "une ligne préfixée d'un chevron devient une citation" do
    rendu = chat_body("> il a dit oui")

    # Valeurs mesurées sur le `blockquote` de Basecamp le 2026-08-02 : filet de
    # 3 px, retrait de 16 px. Et le texte n'est PAS grisé — le filet suffit à
    # dire « ceci est cité », alors qu'un ton plus pâle rendait la citation moins
    # lisible que le message qui la porte.
    assert_match "border-l-[3px]", rendu
    assert_match "pl-4", rendu
    assert_no_match(/text-loam-500/, rendu, "une citation se lit aussi bien que le corps")
    assert_match "il a dit oui", rendu
    assert_no_match(/&gt;/, rendu, "le chevron est consommé, pas affiché")
  end

  test "les retours à la ligne survivent" do
    rendu = chat_body("ligne 1\nligne 2")
    assert_match "<br", rendu
  end

  # Le stockage ne bouge pas : c'est toute la raison de ce choix.
  test "le corps stocké reste la chaîne brute" do
    post campfire_campfire_lines_path(@campfire), params: { campfire_line: { body: "avant **vendredi**" } }

    assert_equal "avant **vendredi**", @campfire.recordable.lines.last.body,
      "chatbots, Nova, recherche et diffusion lisent la même chaîne qu'avant"
  end

  test "le message rendu porte bien la mise en forme" do
    post campfire_campfire_lines_path(@campfire), params: { campfire_line: { body: "avant **vendredi**" } }

    get messagerie_salon_path(@campfire)
    assert_select "[data-testid=campfire-line-body] strong", text: "vendredi"
  end

  # La barre est REPLIÉE par défaut, comme chez eux : un composer de chat s'ouvre
  # sur un champ, pas sur une barre d'outils. Mesuré sur leur salon le
  # 2026-08-03 : `lexxy-toolbar` est en `display: none`, révélée par le « A ».
  test "la barre existe, repliée, derrière le bouton A" do
    get messagerie_salon_path(@campfire)

    assert_select "[data-testid=chat-format-toggle]", 1
    assert_select "lexxy-toolbar[data-testid=chat-format-bar][hidden]", 1
  end

  # L'ordre relevé sur LEUR barre le 2026-08-03, moins ce que l'issue met hors
  # périmètre (images/fichiers, surligneur, tableau, filet, indentation,
  # annuler/refaire). Le test porte sur la SÉQUENCE et pas sur la présence de
  # chacun : une barre qui aurait les dix boutons dans le désordre ne serait pas
  # la leur, et un `assert_select` par bouton ne l'aurait jamais dit.
  ORDRE_ATTENDU = %w[
    chat-format-bold chat-format-italic chat-format-strike chat-format-underline
    chat-format-heading chat-format-link chat-format-quote chat-format-code
    chat-format-bullet-list chat-format-number-list
  ].freeze

  test "la barre porte les dix outils, dans l'ordre relevé chez eux" do
    get messagerie_salon_path(@campfire)

    rendus = css_select("[data-testid=chat-format-bar] [data-testid^=chat-format-]")
      .map { |n| n["data-testid"] }
    assert_equal ORDRE_ATTENDU, rendus & ORDRE_ATTENDU,
      "leur ordre est gras · italique · barré · souligné | titres | lien | citation · code · listes"
  end

  # Chaque bouton parle à Lexxy par une COMMANDE. Un bouton sans `data-command`
  # est un bouton qui ne fait rien : la barre est déclarative, c'est le seul
  # câblage qu'il y ait.
  COMMANDES = {
    "chat-format-bold" => "bold", "chat-format-italic" => "italic",
    "chat-format-strike" => "strikethrough", "chat-format-underline" => "underline",
    "chat-format-quote" => "insertQuoteBlock", "chat-format-code" => "insertCodeBlock",
    "chat-format-bullet-list" => "insertUnorderedList", "chat-format-number-list" => "insertOrderedList",
    "chat-format-heading-large" => "setFormatHeadingLarge",
    "chat-format-heading-medium" => "setFormatHeadingMedium",
    "chat-format-heading-small" => "setFormatHeadingSmall",
    "chat-format-paragraph" => "setFormatParagraph", "chat-format-clear" => "clearFormatting"
  }.freeze

  test "chaque bouton de la barre porte sa commande Lexxy" do
    get messagerie_salon_path(@campfire)

    COMMANDES.each do |testid, commande|
      bouton = css_select("[data-testid=#{testid}]").first
      assert bouton, "le bouton #{testid} manque"
      assert_equal commande, bouton["data-command"]
    end
  end

  # « Jamais leurs couleurs ni leur anglais verbatim » (CLAUDE.md). Leur barre est
  # un filet `rgb(233,182,15)` sur fond `rgb(252,249,231)` et des `title` anglais
  # — les deux sont à eux.
  test "la barre parle français et ne porte aucune de leurs couleurs" do
    get messagerie_salon_path(@campfire)

    barre = css_select("[data-testid=chat-format-bar]").first.to_html
    assert_no_match(/233,\s*182,\s*15|252,\s*249,\s*231|#e9b60f|#fcf9e7/i, barre,
      "leur jaune est le leur : chez nous le filet et le fond viennent des tokens loam")
    # « Code » n'est PAS dans cette liste : c'est le même mot dans les deux
    # langues, et l'y mettre ferait rougir le test sur un libellé français
    # parfaitement correct — le genre d'assertion qui passe pour de mauvaises
    # raisons dans les deux sens.
    %w[Bold Italic Strikethrough Underline Quote Link Bullet\ list Numbered\ list].each do |anglais|
      assert_no_match(/title="#{anglais}"/, barre, "libellé anglais verbatim de Basecamp : #{anglais}")
    end
    assert_equal I18n.t("ui.chat_format_bold"), css_select("[data-testid=chat-format-bold]").first["title"]
    assert_equal I18n.t("ui.chat_format_number_list"), css_select("[data-testid=chat-format-number-list]").first["title"]
  end

  # ── Le corps riche, rendu ──────────────────────────────────────────────────

  test "une ligne riche se rend en HTML riche" do
    post campfire_campfire_lines_path(@campfire),
         params: { campfire_line: { rich_body: "<p>Rendez-vous <strong>vendredi</strong></p>" } }

    get messagerie_salon_path(@campfire)
    assert_select "[data-testid=campfire-line-body].tn-chat-rich strong", text: "vendredi"
  end

  # LE test qui compte le plus : une ligne écrite AVANT l'éditeur riche reste
  # lisible, et par le même chemin qu'avant (`chat_body`). Rien n'a été migré.
  test "une ligne ancienne, corps texte seul, reste lisible après le passage" do
    ancienne = @campfire.recordable.lines.create!(creator: @user, body: "avant **vendredi**\n> il a dit oui")

    get messagerie_salon_path(@campfire)

    corps = css_select("##{ActionView::RecordIdentifier.dom_id(ancienne)} [data-testid=campfire-line-body]").first
    assert corps, "une ligne ancienne doit encore rendre son corps"
    assert_not_includes corps["class"].to_s, "tn-chat-rich",
      "elle passe par `chat_body`, pas par le rendu riche — c'est ce qui prouve qu'elle n'a pas été migrée"
    assert_equal 1, corps.css("strong").size, "sa mise en forme markdown est rendue comme avant"
    assert_equal 1, corps.css("span.border-l-\\[3px\\]").size, "sa citation garde son filet de 3 px"
    assert_nil ancienne.reload.rich_text_rich_body, "aucun corps riche n'a été fabriqué dans son dos"
  end

  # Le chemin des chatbots (écriture plain par jeton API) ne bouge pas.
  test "une ligne de chatbot reste rendue par chat_body" do
    bot = @campfire.recordable.chatbots.create!(name: "GitHub", service: "github")
    ligne = bot.post_line("déploiement **terminé**")

    get messagerie_salon_path(@campfire)
    corps = css_select("##{ActionView::RecordIdentifier.dom_id(ligne)} [data-testid=campfire-line-body]").first
    assert_not_includes corps["class"].to_s, "tn-chat-rich"
    assert_equal 1, corps.css("strong").size
  end
end
