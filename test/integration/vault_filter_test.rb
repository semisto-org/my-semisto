require "test_helper"

# « Filter… » sur Docs et fichiers (relevé sur l'écran Docs & Files de Basecamp :
# New… · All files · Docs · File type · Sort manually · Filter…).
#
# Nous avions le filtre par TYPE et le tri, pas le champ libre. Un coffre de
# chantier se remplit vite : retrouver « le devis de la clôture » à l'œil ne tient
# plus passé vingt pièces.
class VaultFilterTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
  end

  def document(titre, corps: "<div>texte</div>")
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                             recordable: Document.new, title: titre)
    rec.recordable.update!(body: corps)
    rec
  end

  def lien(titre, url: "https://exemple.test/x")
    Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                       recordable: CloudLink.new(url: url, service: "other"), title: titre)
  end

  test "le filtre réduit le coffre au titre cherché" do
    document("Plan de plantation 2026")
    lien("Tableur de suivi des arrosages")

    get vault_path(@vault, q: "plantation", ancienne: 1)

    assert_match "Plan de plantation 2026", response.body
    assert_no_match "Tableur de suivi", response.body
  end

  test "le filtre ignore les accents" do
    document("Devis clôture définitive")
    get vault_path(@vault, q: "cloture", ancienne: 1)
    assert_match "Devis clôture", response.body,
      "personne ne tape les accents dans un champ de filtre"
  end

  test "le filtre atteint le CORPS d'un document, pas seulement son titre" do
    document("Note de chantier", corps: "<div>Commande de paillage chez Bruns</div>")
    document("Autre note", corps: "<div>Rien à voir</div>")

    get vault_path(@vault, q: "paillage", ancienne: 1)

    assert_match "Note de chantier", response.body
    assert_no_match "Autre note", response.body
  end

  test "filtre, type et tri se composent au lieu de s'effacer" do
    document("Plan de plantation 2026")

    get vault_path(@vault, q: "plantation", type: "documents", sort: "name", ancienne: 1)

    assert_response :success
    assert_match "Plan de plantation 2026", response.body
    # Les pastilles de type et les liens de tri doivent reconduire le filtre.
    assert_select "[data-testid=vault-filter][href*=?]", "q=plantation"
    assert_select "[data-testid=vault-filter-q-clear][href*=?]", "sort=name"
  end
end
