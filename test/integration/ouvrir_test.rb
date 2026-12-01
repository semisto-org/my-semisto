require "test_helper"

# v2, la porte /ouvrir/:type/:id. Ce que ce banc gèle :
# - elle pose le hub de l'objet dans la session, puis redirige vers l'écran v1 ;
# - un objet d'un hub dont je ne suis pas membre répond 404, comme un objet absent ;
# - un objet d'un projet où je n'ai pas accès répond 404 aussi.
class OuvrirTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @moi
  end

  def projet_avec_tache(hub:, createur:, membres:, titre:)
    Current.set(user: createur, hub: hub) do
      projet = Project.create!(hub: hub, name: "Verger #{titre}", kind: "circle", creator: createur, access: "invite_only")
      membres.each { |m| projet.project_memberships.create!(user: m) }
      todoset = projet.install_tool!(kind: "todoset", name: "À faire", creator: createur).root_recording
      liste = Recording.compose!(bucket: projet, creator: createur, parent: todoset, recordable: Todolist.new, title: "Chantier")
      [ projet, Recording.compose!(bucket: projet, creator: createur, parent: liste, recordable: Todo.new, title: titre) ]
    end
  end

  test "une tâche d'un autre de mes hubs : le hub passe dans la session, puis la tâche s'ouvre" do
    ailleurs = hubs(:catalunya)
    assert @moi.memberships.exists?(hub: ailleurs), "le décor : je suis membre des deux hubs"
    _, tache = projet_avec_tache(hub: ailleurs, createur: @moi, membres: [ @moi ], titre: "Planter")

    get "/ouvrir/recording/#{tache.id}"
    assert_response :redirect
    assert_equal ailleurs.id, session[:hub_id]
    follow_redirect!
    assert_response :success
  end

  test "un projet : redirige vers sa page v1" do
    projet, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Tailler")
    get "/ouvrir/projet/#{projet.id}"
    assert_redirected_to "/projects/#{projet.id}"
    assert_equal @hub.id, session[:hub_id]
  end

  test "un hub dont je ne suis pas membre : 404, et la session ne bouge pas" do
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    ailleurs.memberships.create!(user: @autre, role: "admin")
    projet, tache = projet_avec_tache(hub: ailleurs, createur: @autre, membres: [ @autre ], titre: "Secret")

    get "/ouvrir/recording/#{tache.id}"
    assert_response :not_found
    get "/ouvrir/projet/#{projet.id}"
    assert_response :not_found
    assert_not_equal ailleurs.id, session[:hub_id]
  end

  test "un projet sur invitation où je ne suis pas (et sans être admin) : 404" do
    _, tache = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Privé")
    sign_in_as @autre
    get "/ouvrir/recording/#{tache.id}"
    assert_response :not_found
  end

  test "un identifiant inconnu : 404" do
    get "/ouvrir/recording/0"
    assert_response :not_found
  end
end
