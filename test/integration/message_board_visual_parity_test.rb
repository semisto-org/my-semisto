require "test_helper"

# Parité visuelle du TABLEAU DE MESSAGES — invariants de composition, relevés
# au `getComputedStyle` sur le vrai Basecamp le 2026-08-03
# (Reference/Basecamp/VISUAL-SPEC.md §10).
#
# Mesuré : un message est une LIGNE de liste — `li.article-list__item`,
# `display: flex`, `gap: 8px`, `padding: 24px 0 16px`, séparée de la suivante
# par un filet d'un pixel. Trois enfants : l'avatar de 40 px, le lien qui porte
# le titre (16 px / 700) puis l'extrait, et la bulle de commentaires à
# l'extrémité droite.
#
# Nous en faisions des cartes, et nous placions l'AUTEUR au-dessus du titre :
# l'œil rencontrait « Louis Vanbelle · 19/07/2026 » avant de savoir de quoi
# parlait le message. Sur un tableau de messages, c'est le sujet qu'on balaie.
class MessageBoardVisualParityTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Messages", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: @board,
                                  recordable: Message.new(body: "Trois semaines sans pluie."),
                                  title: "Point météo et arrosage")
  end

  test "le titre de l'écran est à leur échelle" do
    get message_board_path(@board, ancienne: 1)

    classes = css_select("h1").first["class"].to_s
    assert_includes classes, "text-2xl"
    assert_includes classes, "font-extrabold"
  end

  test "un message est une ligne de liste, pas une carte" do
    get message_board_path(@board, ancienne: 1)

    ligne = css_select("[data-testid=mb-message-row]").first
    assert ligne, "les messages se rendent en liste"
    classes = ligne["class"].to_s
    assert_includes classes, "border-b", "leur ligne se sépare de la suivante par un filet"
    assert_not_includes classes, "rounded-2xl"
    assert_not_includes classes, "shadow"
    assert_not_includes classes, "hover:-translate-y"
  end

  # C'est le sujet qu'on balaie : il passe avant la signature.
  test "le sujet précède la signature" do
    get message_board_path(@board, ancienne: 1)

    # On compare les deux BLOCS de texte, dans la ligne : l'avatar précède le
    # titre dans le DOM (c'est leur colonne de gauche, 40 px) et porte le nom
    # en `title`, ce qui rendrait une comparaison sur la chaîne trompeuse.
    ligne = css_select("[data-testid=mb-message-row]").first.to_s
    titre = css_select("[data-testid=mb-message-title]").first
    signature = css_select("[data-testid=mb-message-byline]").first
    assert titre
    assert signature, "la signature vit dans son propre bloc de méta"
    assert_includes titre["class"].to_s, "text-base", "16 px mesurés chez eux"
    assert_includes titre["class"].to_s, "font-bold", "poids 700 mesuré chez eux"
    assert ligne.index(titre.to_s) < ligne.index(signature.to_s),
      "l'auteur venait avant le sujet : on savait qui avant de savoir quoi"
  end

  # Leur liste occupe toute la largeur du panneau. La nôtre s'arrêtait à
  # `max-w-3xl` (768 px) dans un panneau de 1120 : deux tiers perdus.
  test "la liste occupe la largeur du panneau" do
    get message_board_path(@board, ancienne: 1)

    liste = css_select("[data-testid=mb-message-list]").first
    assert liste
    assert_not_includes liste["class"].to_s, "max-w-"
  end

  # L'avatar fait 40 px chez eux — c'est la même colonne que dans le chat.
  test "l'avatar fait 40 px, comme partout ailleurs chez eux" do
    get message_board_path(@board, ancienne: 1)

    assert_select "[data-testid=mb-message-row] .h-10", 1
  end
end
