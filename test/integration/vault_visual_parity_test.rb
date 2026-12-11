require "test_helper"

# Parité visuelle de DOCS & FICHIERS — invariants de composition, relevés au
# `getComputedStyle` sur le vrai Basecamp le 2026-08-03
# (Reference/Basecamp/VISUAL-SPEC.md §11).
#
# Mesuré : leur coffre est une LISTE. `article.vaultable-line` occupe toute la
# largeur du panneau, fait 85,8 px, et ne porte **aucun cadre** — ni fond, ni
# bordure, ni rayon, ni ombre, ni padding. Les lignes se suivent sans écart :
# c'est leur hauteur constante qui fait la grille.
#
# Nous en faisions une grille de trois colonnes de petites cartes bordées, où
# un nom de fichier un peu long était tronqué alors que 1120 px de panneau
# attendaient à côté.
class VaultVisualParityTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                       recordable: Document.new(body: "Le plan"), title: "Plan de plantation 2026")
  end

  test "le titre de l'écran est à leur échelle" do
    get vault_path(@vault, ancienne: 1)

    classes = css_select("h1").first["class"].to_s
    assert_includes classes, "text-2xl"
    assert_includes classes, "font-extrabold"
  end

  test "le coffre est une liste, pas une grille de vignettes" do
    get vault_path(@vault, ancienne: 1)

    liste = css_select("[data-testid=vault-list]").first
    assert liste, "les éléments du coffre se rendent en liste"
    classes = liste["class"].to_s
    assert_not_includes classes, "grid-cols", "leur coffre n'a pas de colonnes : une ligne par élément"
    assert_not_includes classes, "lg:grid-cols"
  end

  test "un élément est une ligne, pas une carte" do
    get vault_path(@vault, ancienne: 1)

    item = css_select("[data-testid=vault-item]").first
    assert item, "le coffre doit rendre au moins un élément"
    classes = item["class"].to_s
    assert_includes classes, "border-b", "leur ligne se sépare de la suivante par un filet"
    assert_not_includes classes, "rounded-2xl"
    assert_not_includes classes, "shadow"
    assert_not_includes classes, "bg-white", "une carte blanche dans un panneau blanc, c'est un cadre pour rien"
  end
end
