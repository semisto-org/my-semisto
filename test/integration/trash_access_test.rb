require "test_helper"

# La corbeille et les archives d'un projet, et la corbeille du hub.
#
# `set_project` — qui refuse un projet auquel on n'a pas accès — n'était posé
# que sur `:show`. Les écrans `trash` et `archived` faisaient leur propre
# `current_hub.projects.find(...)`, sans contrôle : un membre du hub qui n'est
# pas membre d'un projet `invite_only` pouvait y lire les titres de tout ce qui a
# été mis à la corbeille ou archivé. Même famille que ISC-443 — la règle d'accès
# ne tient que si elle est posée sur TOUTES les portes du contrôleur.
class TrashAccessTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    Membership.find_by(user: @user, hub: @hub)&.update_column(:role, "member")

    @ferme = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                             access: "invite_only", creator: users(:two))
    @ferme.project_memberships.find_or_create_by!(user: users(:two))
    # #1170 — le décor est posé par users(:two), membre du cercle fermé. La
    # personne connectée, elle, n'en est pas membre : c'est la question du banc.
    @secret = ecrire_en_tant_que(users(:two)) do
      board = @ferme.install_tool!(kind: "message_board", name: "Annonces", creator: users(:two)).root_recording
      Recording.compose!(bucket: @ferme, creator: users(:two), parent: board,
                         recordable: Message.new, title: "Secret du cercle fermé")
    end
  end

  test "la corbeille d'un projet fermé est refusée à qui n'y a pas accès" do
    ecrire_en_tant_que(users(:two)) { @secret.trash! } # #1170 — écrit par son membre

    get trash_project_path(@ferme)
    assert_response :not_found
    get "/api/v1/my/projects/#{@ferme.id}/trash"
    assert_response :not_found
    assert_no_match "Secret du cercle fermé", response.body
  end

  test "les archives d'un projet fermé sont refusées de la même façon" do
    ecrire_en_tant_que(users(:two)) { @secret.archive! } # #1170 — écrit par son membre

    get archived_project_path(@ferme)
    assert_response :not_found
    get "/api/v1/my/projects/#{@ferme.id}/archived"
    assert_response :not_found
  end

  test "un membre du projet, lui, voit bien sa corbeille" do
    @ferme.project_memberships.create!(user: @user)
    ecrire_en_tant_que(users(:two)) { @secret.trash! } # #1170 — écrit par son membre

    get trash_project_path(@ferme)
    assert_redirected_to "/app/projets/#{@ferme.id}/corbeille"
    get "/api/v1/my/projects/#{@ferme.id}/trash"
    assert_response :success
    assert_match "Secret du cercle fermé", response.body
  end

  # ── La corbeille du hub (« View everything in the trash ») ─────────────────

  # Adminland est réservé aux admins du hub, comme le leur. Un membre ordinaire
  # n'y entre pas — et donc n'y lit rien.
  test "la corbeille du hub est refusée à un membre ordinaire" do
    ecrire_en_tant_que(users(:two)) { @secret.trash! } # #1170 — écrit par son membre

    get hub_settings_trash_path
    assert_redirected_to root_path
    get root_path(ancienne: 1) # la racine redirige vers l'écran React : on lit la page v1 que la personne aurait vue
    assert_response :success
    assert_no_match "Secret du cercle fermé", response.body
  end

  test "un admin du hub voit toute la corbeille, et peut restaurer" do
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")
    ecrire_en_tant_que(users(:two)) { @secret.trash! } # #1170 — écrit par son membre

    get hub_settings_trash_path
    assert_response :success
    assert_match "Secret du cercle fermé", response.body

    assert_select "[data-testid=hub-trash-restore]", 1
    patch restore_recording_path(@secret)
    assert_equal "active", @secret.reload.status
  end

  test "la corbeille du hub dit d'où vient chaque élément" do
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")
    ecrire_en_tant_que(users(:two)) { @secret.trash! } # #1170 — écrit par son membre

    get hub_settings_trash_path
    assert_select "[data-testid=hub-trash-project]", 1 do |noeuds|
      assert_equal @ferme.name, noeuds.first.text.strip,
        "sans le projet, un titre à la corbeille du hub ne dit pas d'où il vient"
    end
  end

  test "aucune fuite entre hubs dans la corbeille du hub" do
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")
    cat = Project.create!(hub: hubs(:catalunya), name: "Cercle Cat", kind: "circle",
                          access: "all_access", creator: @user)
    board = cat.install_tool!(kind: "message_board", name: "Anuncis", creator: @user).root_recording
    ailleurs = Recording.compose!(bucket: cat, creator: @user, parent: board,
                                  recordable: Message.new, title: "Missatge esborrat")
    ailleurs.trash!

    get hub_settings_trash_path
    assert_no_match "Missatge esborrat", response.body
  end

  test "Adminland mène à la corbeille du hub" do
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")

    get hub_settings_root_path
    assert_select "[data-testid=hub-settings-trash-link]", 1 do |noeuds|
      assert_equal "/app/hub/reglages/trash", noeuds.first["href"],
        "un écran qu'aucun lien ne désigne n'existe que pour qui connaît son URL"
    end
  end

  # Une liste tronquée doit le DIRE : sinon les 200 lignes se lisent comme un total.
  test "la troncature s'annonce" do
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")
    board = @ferme.tools.find_by(kind: "message_board").root_recording
    (HubSettings::TrashController::PER_PAGE + 1).times do |i|
      Recording.compose!(bucket: @ferme, creator: @user, parent: board,
                         recordable: Message.new, title: "Jeté #{i}").trash!
    end

    get hub_settings_trash_path
    assert_select "[data-testid=hub-trash-truncated]", 1
  end
end
