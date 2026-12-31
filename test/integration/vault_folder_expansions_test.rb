require "test_helper"

# #569 — l'état « quels dossiers sont ouverts » vit AU SERVEUR (la bonne idée
# reprise de la PR #505) : `folder_expansions`, calque de column_collapses — la
# présence de la ligne porte tout le sens —, et `users.keep_folders_open`, la
# bascule devenue préférence de lecture. Ouvert ici, ouvert au prochain
# chargement, depuis n'importe quel appareil ; ouvert chez soi, rien chez les
# autres.
class VaultFolderExpansionsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
  end

  test "ouvrir un dossier persiste : il revient OUVERT au prochain chargement" do
    folder = folder!("Archives")
    get vault_path(@vault, ancienne: 1)
    assert_select "details[data-kind=folder][open]", 0, "un dossier est fermé par défaut"

    patch toggle_vault_folder_path(@vault, folder), params: { open: "1" }
    assert_response :no_content

    get vault_path(@vault, ancienne: 1)
    assert_select "details[data-kind=folder][open]", 1
  end

  test "plusieurs dossiers restent ouverts ; replier n'en referme qu'un, et supprime sa ligne" do
    a, b = folder!("A"), folder!("B")
    patch toggle_vault_folder_path(@vault, a), params: { open: "1" }
    patch toggle_vault_folder_path(@vault, b), params: { open: "1" }
    get vault_path(@vault, ancienne: 1)
    assert_select "details[data-kind=folder][open]", 2

    patch toggle_vault_folder_path(@vault, a), params: { open: "0" }
    get vault_path(@vault, ancienne: 1)
    assert_select "details[data-kind=folder][open]", 1
    assert_equal 0, FolderExpansion.where(user: @user, recording: a).count,
      "refermer supprime la ligne — sa présence porte tout le sens"
  end

  test "l'interrupteur est une préférence user : tout s'ouvre, sans écrire une seule ligne" do
    folder!("A")
    folder!("B")
    patch vault_folders_keep_open_path, params: { keep_open: "1" }
    assert_response :no_content
    assert @user.reload.keep_folders_open?, "persisté sur users, pas dans le navigateur"
    assert_equal 0, FolderExpansion.count, "la préférence ouvre tout SANS matérialiser"

    get vault_path(@vault, ancienne: 1)
    assert_select "details[data-kind=folder][open]", 2
    assert_select "[data-testid=vault-keep-open] input[checked]", 1
  end

  # Le point que Michael a nommé (relevé Basecamp, déjà en prod côté client) :
  # « le réglage suit l'intention, il ne la contredit pas ». Éteindre nu
  # replierait TOUT alors que le lecteur n'a replié qu'un dossier — l'état des
  # autres est donc figé avant l'extinction.
  test "replier un dossier sous l'interrupteur : il s'éteint, les autres restent ouverts" do
    a = folder!("A")
    b = folder!("B")
    patch vault_folders_keep_open_path, params: { keep_open: "1" }

    patch toggle_vault_folder_path(@vault, a), params: { open: "0" }

    assert_not @user.reload.keep_folders_open?, "l'interrupteur s'éteint tout seul"
    get vault_path(@vault, ancienne: 1)
    assert_select "details[data-kind=folder][open]", 1, "seul le dossier replié se ferme"
    assert b.expanded_by?(@user), "l'état des autres est matérialisé avant l'extinction"
  end

  test "l'état est privé : ouvrir chez soi n'ouvre rien chez les autres" do
    folder = folder!("Archives")
    patch toggle_vault_folder_path(@vault, folder), params: { open: "1" }

    other = User.create!(email_address: "autre-coffre@terranova.test", password: "password-autre-9", full_name: "Autre")
    Membership.create!(user: other, hub: @hub, role: "member")
    @project.project_memberships.create!(user: other)

    delete session_path
    sign_in_as other
    post switch_hub_path(@hub)
    get vault_path(@vault, ancienne: 1)
    assert_select "details[data-kind=folder][open]", 0
    assert_not other.reload.keep_folders_open?
  end

  test "on ne déplie pas autre chose qu'un dossier, ni un dossier d'un autre hub" do
    document = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                  recordable: Document.new, title: "Charte")
    patch toggle_vault_folder_path(@vault, document), params: { open: "1" }
    assert_response :not_found

    other_hub = hubs(:catalunya)
    ca_project = Project.create!(hub: other_hub, name: "Cercle CA", kind: "circle", creator: @user)
    ca_project.project_memberships.create!(user: @user)
    vault_ca = ca_project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    foreign = Recording.compose!(bucket: ca_project, creator: @user, parent: vault_ca,
                                 recordable: Vault.new, title: "Étranger")

    patch toggle_vault_folder_path(@vault, foreign), params: { open: "1" }
    assert_response :not_found
    assert_equal 0, FolderExpansion.where(recording: foreign).count
  end

  test "la case rend l'état persisté — éteinte par défaut" do
    folder!("Archives")
    get vault_path(@vault, ancienne: 1)
    assert_select "[data-testid=vault-keep-open] input", 1
    assert_select "[data-testid=vault-keep-open] input[checked]", 0
  end

  private
    def folder!(title)
      Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                         recordable: Vault.new, title: title)
    end
end
