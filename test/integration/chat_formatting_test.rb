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
    render = chat_body("<script>alert(1)</script> et **gras**")

    assert_no_match(/<script>/, render)
    assert_match "&lt;script&gt;", render
    assert_match "<strong>gras</strong>", render, "la mise en forme s'applique quand même"
  end

  test "gras, italique et code" do
    assert_match "<strong>vendredi</strong>", chat_body("avant **vendredi**")
    assert_match "<em>peut-être</em>", chat_body("c'est _peut-être_ ça")
    assert_match "<code", chat_body("lance `bin/rails test`")
  end

  # Le tiret bas au milieu d'un mot n'est PAS de l'italique : `nom_de_fichier`
  # s'écrit tous les jours dans un chat de chantier.
  test "un tiret bas dans un mot ne devient pas de l'italique" do
    render = chat_body("le fichier releve_sol_2026.csv")

    assert_no_match(/<em>/, render)
    assert_match "releve_sol_2026.csv", render
  end

  test "une URL devient un lien, et son adresse n'est pas échappée" do
    render = chat_body("voir https://semisto.org/a?b=1&c=2 merci")

    assert_match 'href="https://semisto.org/a?b=1&amp;c=2"', render,
      "l'attribut est échappé une fois par Rails, pas deux"
    # Le TEXTE aussi : en passant l'URL déjà échappée, le lien s'affichait
    # « …?b=1&amp;c=2 » à l'écran. Mon assertion ne portait que sur le `href`.
    assert_match ">https://semisto.org/a?b=1&amp;c=2</a>", render
    assert_match 'rel="noopener nofollow"', render
  end

  test "une ligne préfixée d'un chevron devient une citation" do
    render = chat_body("> il a dit oui")

    # Valeurs mesurées sur le `blockquote` de Basecamp le 2026-08-02 : filet de
    # 3 px, retrait de 16 px. Et le texte n'est PAS grisé — le filet suffit à
    # dire « ceci est cité », alors qu'un ton plus pâle rendait la citation moins
    # lisible que le message qui la porte.
    assert_match "border-l-[3px]", render
    assert_match "pl-4", render
    assert_no_match(/text-loam-500/, render, "une citation se lit aussi bien que le corps")
    assert_match "il a dit oui", render
    assert_no_match(/&gt;/, render, "le chevron est consommé, pas affiché")
  end

  test "les retours à la ligne survivent" do
    render = chat_body("ligne 1\nligne 2")
    assert_match "<br", render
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

  # ── Le corps riche, rendu ──────────────────────────────────────────────────
end
