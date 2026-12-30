require "test_helper"

# Docs & Files — deux relevés du même écran :
#
#   V4. Chez eux un dossier s'ouvre EN PLACE (`.vaultable-line--folder`, un
#       triangle par ligne). Chez nous, le nom du dossier NAVIGUAIT : trois
#       dossiers à inspecter, c'était trois allers-retours, et l'on perdait son
#       filtre, son tri et sa place à chaque fois.
#   V3. Leur bascule « Keep folders open », qui n'a de sens qu'une fois V4 là :
#       sans ouverture en place, il n'y a rien à garder ouvert.
class VaultFolderExpandTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)
    @vault = @projet.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    @dossier = Recording.compose!(bucket: @projet, creator: @user, parent: @vault,
                                  recordable: Vault.new, title: "Devis")
  end

  test "la carte d'un dossier porte une frame paresseuse vers son contenu" do
    get vault_path(@vault, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=vault-item][data-kind=folder]", 1
    # La frame part VIDE, avec sa source en attente : elle se charge à la
    # première ouverture. Un `src` posé d'emblée chargerait les trois dossiers
    # d'un coffre à chaque affichage, sans que personne n'en ouvre un.
    assert_select "[data-testid=vault-apercu-frame][data-src=?]", apercu_vault_path(@dossier), 1
    assert_select "[data-testid=vault-apercu-frame][src]", 0
  end

  test "l'aperçu liste le contenu du dossier" do
    # Le sous-dossier est nommé pour passer APRÈS le document dans l'ordre
    # alphabétique : sinon le tri par titre suffirait et la règle « dossiers en
    # tête » ne serait pas prouvée.
    Recording.compose!(bucket: @projet, creator: @user, parent: @dossier,
                       recordable: Document.new, title: "Devis clôture")
    Recording.compose!(bucket: @projet, creator: @user, parent: @dossier,
                       recordable: Vault.new, title: "Zone humide")

    get apercu_vault_path(@dossier)
    assert_response :success

    assert_select "[data-testid=vault-apercu-item]", 2
    assert_match "Devis clôture", response.body
    # Les dossiers en tête : on descend une arborescence avant de lire un fichier.
    assert response.body.index("Zone humide") < response.body.index("Devis clôture")
  end

  test "un dossier vide le dit" do
    get apercu_vault_path(@dossier)
    assert_select "[data-testid=vault-apercu-empty]", 1
  end

  # Ce qui est à la corbeille n'est plus dans le dossier.
  test "l'aperçu ignore ce qui est à la corbeille" do
    discarded = Recording.compose!(bucket: @projet, creator: @user, parent: @dossier,
                              recordable: Document.new, title: "Ancien devis")
    discarded.trash!

    get apercu_vault_path(@dossier)
    assert_select "[data-testid=vault-apercu-item]", 0
  end

  # Le bornage : une frame est une requête comme une autre.
  #
  # #1170 — CE QU'ELLE BORNE A CHANGÉ. Elle bornait la LECTURE ; depuis le
  # 2026-09-09 le dossier d'un projet du hub se lit (« pas de projet secret »), et
  # ce qui reste borné est l'ÉCRITURE. Ce qui n'a PAS changé : un projet d'un
  # autre hub, et un projet à la corbeille, restent invisibles à tout le monde.
  test "l'aperçu d'un dossier d'un projet fermé se LIT, sans s'écrire" do
    closed = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            access: "invite_only", creator: users(:two))
    closed.project_memberships.find_or_create_by!(user: users(:two))
    folder = ecrire_en_tant_que(users(:two)) do
      vault = closed.install_tool!(kind: "vault", name: "Docs", creator: users(:two)).root_recording
      Recording.compose!(bucket: closed, creator: users(:two), parent: vault,
                         recordable: Vault.new, title: "Privé")
    end
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    get apercu_vault_path(folder)
    assert_response :success
    assert_not closed.writable_by?(@user)
  end

  # Le nom continue de mener DANS le dossier : ouvrir en place ne remplace pas
  # d'y entrer, ça évite d'avoir à le faire pour regarder.
  test "le nom du dossier mène toujours au dossier" do
    get vault_path(@vault, ancienne: 1)
    assert_select "[data-testid=vault-item][data-kind=folder] summary a[href=?]", vault_path(@dossier, ancienne: 1), 1
  end

  test "la bascule « garder les dossiers ouverts » est là, et sait où persister" do
    get vault_path(@vault, ancienne: 1)

    assert_select "[data-testid=vault-keep-open]", 1
    # #569 — l'état vit sur `users`, plus dans le localStorage : la bascule
    # porte l'URL de persistance, pas une clé de navigateur par coffre.
    assert_select "[data-vault-keep-open-url-value=?]", vault_folders_keep_open_path, 1
    assert_select "[data-action*=?]", "folder-expand:collapsed@document->vault-keep-open#disable", 1
  end

  # Sans dossier, la bascule ne s'affiche pas : une case qui ne pourrait rien
  # ouvrir n'est pas un réglage, c'est du bruit.
  test "pas de dossier, pas de bascule" do
    @dossier.trash!

    get vault_path(@vault, ancienne: 1)
    assert_select "[data-testid=vault-keep-open]", 0
  end
end
