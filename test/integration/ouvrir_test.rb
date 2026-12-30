require "test_helper"

# v2, la porte /open/:type/:id. Ce que ce banc gèle :
# - elle pose le hub de l'objet dans la session, puis redirige vers l'écran v1 ;
# - un objet d'un hub dont je ne suis pas membre répond 404, comme un objet absent ;
# - un objet d'un projet que je ne peux ni modifier ni lire (session Academy
#   dont je ne suis pas) répond 404 aussi ; un projet sur invitation s'ouvre
#   en lecture, comme en v1.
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

  test "une tâche d'un autre de mes hubs : le hub passe dans la session, puis sa page React s'ouvre" do
    ailleurs = hubs(:catalunya)
    assert @moi.memberships.exists?(hub: ailleurs), "le décor : je suis membre des deux hubs"
    projet, tache = projet_avec_tache(hub: ailleurs, createur: @moi, membres: [ @moi ], titre: "Planter")

    get "/open/recording/#{tache.id}"
    assert_redirected_to "/app/projects/#{projet.id}/todos/#{tache.id}"
    assert_equal ailleurs.id, session[:hub_id]
  end

  test "un événement d'un autre de mes hubs : le hub passe dans la session, puis sa fiche React s'ouvre" do
    ailleurs = hubs(:catalunya)
    evenement = Current.set(user: @moi, hub: ailleurs) do
      projet = Project.create!(hub: ailleurs, name: "Verger agenda", kind: "circle", creator: @moi, access: "invite_only")
      projet.project_memberships.create!(user: @moi)
      agenda = projet.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
      Recording.compose!(bucket: projet, creator: @moi, parent: agenda, title: "Chantier",
                         recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 9)))
    end

    get "/open/recording/#{evenement.id}"
    assert_redirected_to "/app/events/#{evenement.id}"
    assert_equal ailleurs.id, session[:hub_id]
  end

  test "un projet : redirige vers sa page v1" do
    projet, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Tailler")
    get "/open/project/#{projet.id}"
    assert_redirected_to "/app/projects/#{projet.id}"
    assert_equal @hub.id, session[:hub_id]
  end

  test "to=reporting : la page Rapports du projet, même garde" do
    projet, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Rapports")
    get "/open/project/#{projet.id}", params: { to: "reporting" }
    assert_redirected_to "/app/projects/#{projet.id}/reporting"
    assert_equal @hub.id, session[:hub_id]
    projet.update_column(:kind, "academy")
    sign_in_as @autre
    get "/open/project/#{projet.id}", params: { to: "reporting" }
    assert_response :not_found
  end

  test "un hub dont je ne suis pas membre : 404, et la session ne bouge pas" do
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    ailleurs.memberships.create!(user: @autre, role: "admin")
    projet, tache = projet_avec_tache(hub: ailleurs, createur: @autre, membres: [ @autre ], titre: "Secret")

    get "/open/recording/#{tache.id}"
    assert_response :not_found
    get "/open/project/#{projet.id}"
    assert_response :not_found
    assert_not_equal ailleurs.id, session[:hub_id]
  end

  test "un projet sur invitation où je ne suis pas : il s'ouvre en lecture, comme en v1" do
    projet, tache = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Privé")
    sign_in_as @autre
    get "/open/recording/#{tache.id}"
    assert_response :redirect
    get "/open/project/#{projet.id}"
    assert_redirected_to "/app/projects/#{projet.id}"
    assert_not projet.writable_by?(@autre), "lire n'ouvre pas l'écriture"
  end

  test "une session Academy où je ne suis pas : 404" do
    projet, tache = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Session")
    projet.update_column(:kind, "academy")
    sign_in_as @autre
    get "/open/recording/#{tache.id}"
    assert_response :not_found
    get "/open/project/#{projet.id}"
    assert_response :not_found
  end

  test "une mention : la suivre la marque lue, puis mène à ce dont elle parle" do
    _, tache = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi, @autre ], titre: "Greffer")
    mention = Notification.create!(recipient: @moi, actor: @autre, recording: tache, kind: "mention", hub: @hub)

    get "/open/notification/#{mention.id}"
    assert_response :redirect
    assert mention.reload.read_at, "suivre une mention la marque lue, comme en v1"
  end

  test "la mention de quelqu'un d'autre : 404, et elle reste non lue" do
    _, tache = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi, @autre ], titre: "Greffer")
    sienne = Notification.create!(recipient: @autre, actor: @moi, recording: tache, kind: "mention", hub: @hub)

    get "/open/notification/#{sienne.id}"
    assert_response :not_found
    assert_nil sienne.reload.read_at
  end

  test "une liste archivée s'ouvre dans sa page React, qui la sert avec son bouton Restaurer" do
    ailleurs = hubs(:catalunya)
    projet, tache = projet_avec_tache(hub: ailleurs, createur: @moi, membres: [ @moi ], titre: "Pailler")
    liste = tache.parent
    liste.archive!

    get "/open/recording/#{liste.id}"
    assert_redirected_to "/app/projects/#{projet.id}/todolists/#{liste.id}"
    assert_equal ailleurs.id, session[:hub_id]
  end

  test "une liste à la corbeille : 404, comme un objet absent" do
    ailleurs = hubs(:catalunya)
    _, tache = projet_avec_tache(hub: ailleurs, createur: @moi, membres: [ @moi ], titre: "Bouturer")
    liste = tache.parent
    liste.trash!

    get "/open/recording/#{liste.id}"
    assert_response :not_found
  end

  test "un identifiant inconnu : 404" do
    get "/open/recording/0"
    assert_response :not_found
  end
  # Onglet Documents v2 : les gestes d'écriture confiés à la v1, sur un dossier.
  def coffre_de(projet, hub:, createur:)
    Current.set(user: createur, hub: hub) { projet.install_tool!(kind: "vault", name: "Docs & fichiers", creator: createur).root_recording }
  end

  test "geste nouveau_document sur un dossier d'un autre de mes hubs : l'éditeur s'ouvre, dans ce hub" do
    ailleurs = hubs(:catalunya)
    projet, = projet_avec_tache(hub: ailleurs, createur: @moi, membres: [ @moi ], titre: "Semer")
    coffre = coffre_de(projet, hub: ailleurs, createur: @moi)

    get "/open/recording/#{coffre.id}?geste=nouveau_document"
    assert_redirected_to "/vaults/#{coffre.id}/documents/new"
    assert_equal ailleurs.id, session[:hub_id]
    # L'adresse v1 du composeur mène à celui de l'app React (#294), dans le hub posé par la porte.
    follow_redirect!
    assert_redirected_to "/app/projects/#{projet.id}/documents/new?folder=#{coffre.id}"
  end

  test "geste nouveau_lien : le formulaire v1 d'un lien cloud dans ce dossier" do
    projet, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Lier")
    coffre = coffre_de(projet, hub: @hub, createur: @moi)
    get "/open/recording/#{coffre.id}?geste=nouveau_lien"
    assert_redirected_to "/vaults/#{coffre.id}/cloud_links/new"
  end

  test "geste nouveau : le dossier v1 s'ouvre avec son menu « + Nouveau » déplié" do
    projet, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Ranger")
    coffre = coffre_de(projet, hub: @hub, createur: @moi)
    get "/open/recording/#{coffre.id}?geste=nouveau"
    assert_redirected_to "/vaults/#{coffre.id}?ancienne=1&nouveau=1"
    follow_redirect!
    assert_response :success
    assert_select "details[data-testid=vault-new-menu][open]"

    get "/vaults/#{coffre.id}?ancienne=1"
    assert_select "details[data-testid=vault-new-menu]:not([open])"
  end

  test "geste telecharger : redirige vers la route v1 du zip pour qui écrit ; ailleurs que sur un dossier, ignoré" do
    projet, tache = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Archiver")
    coffre = coffre_de(projet, hub: @hub, createur: @moi)
    get "/open/recording/#{coffre.id}?geste=telecharger"
    assert_redirected_to "/vaults/#{coffre.id}/download"

    get "/open/recording/#{tache.id}?geste=telecharger"
    assert_response :redirect
    assert_not_includes response.location, "/download"
  end

  test "the English gestures the React screens send lead to the same places as the former French ones" do
    projet, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Archiver")
    coffre = coffre_de(projet, hub: @hub, createur: @moi)
    { "download" => "/vaults/#{coffre.id}/download", "new_document" => "/vaults/#{coffre.id}/documents/new",
      "new_link" => "/vaults/#{coffre.id}/cloud_links/new", "new" => "/vaults/#{coffre.id}?ancienne=1&nouveau=1" }.each do |intent, target|
      get "/open/recording/#{coffre.id}?intent=#{intent}"
      assert_redirected_to target, intent
    end
  end

  test "un geste ailleurs que sur un dossier est ignoré : la page ordinaire s'ouvre" do
    projet, tache = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Écrire")
    coffre = coffre_de(projet, hub: @hub, createur: @moi)
    document = Current.set(user: @moi, hub: @hub) { Document.post!(coffre, creator: @moi, title: "Compte rendu", body: "Texte") }

    get "/open/recording/#{document.id}?geste=nouveau_document"
    assert_redirected_to "/app/projects/#{projet.id}/documents/document/#{document.id}"
    get "/open/recording/#{tache.id}?geste=nouveau_document"
    assert_response :redirect
    assert_not_includes response.location, "documents/new"
  end

  test "la page d'un événement ne boucle pas : la porte mène à sa page v1, pas à l'écran React qui répond 404" do
    projet, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Tailler")
    agenda = Current.set(user: @moi, hub: @hub) { projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi).root_recording }
    evenement = Recording.compose!(bucket: projet, creator: @moi, parent: agenda,
                                   recordable: ScheduleEntry.new(starts_at: Time.current), title: "Atelier taille")
    page = Recording.compose!(bucket: projet, creator: @moi, parent: evenement, recordable: Document.new, title: "Compte rendu")

    get "/open/recording/#{page.id}"
    assert_redirected_to document_path(page)
    follow_redirect!
    assert_response :success
  end

  test "un geste sur un dossier d'un hub dont je ne suis pas membre : 404" do
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    ailleurs.memberships.create!(user: @autre, role: "admin")
    projet, = projet_avec_tache(hub: ailleurs, createur: @autre, membres: [ @autre ], titre: "Loin")
    coffre = coffre_de(projet, hub: ailleurs, createur: @autre)

    get "/open/recording/#{coffre.id}?geste=nouveau_document"
    assert_response :not_found
    assert_not_equal ailleurs.id, session[:hub_id]
  end

  # Un lecteur (projet sur invitation dont il n'est pas membre) ouvre le
  # dossier par la porte (lecture, `openable_by`) mais n'écrit pas : aucun
  # geste ne le mène à un formulaire, il retombe sur le dossier.
  test "un lecteur seul : le geste retombe sur le dossier, jamais sur un formulaire" do
    projet, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Privé")
    coffre = coffre_de(projet, hub: @hub, createur: @moi)
    sign_in_as @autre
    assert_not projet.writable_by?(@autre), "le décor : l'autre ne fait que lire"

    %w[nouveau_document nouveau_lien nouveau telecharger].each do |geste|
      get "/open/recording/#{coffre.id}?geste=#{geste}"
      assert_redirected_to "/app/projects/#{projet.id}/documents/#{coffre.id}", geste
    end
  end

  test "un de mes brouillons d'un autre de mes hubs : son éditeur s'ouvre ; celui d'un autre, 404" do
    ailleurs = hubs(:catalunya)
    projet, = projet_avec_tache(hub: ailleurs, createur: @moi, membres: [ @moi, @autre ], titre: "Rédiger")
    coffre = coffre_de(projet, hub: ailleurs, createur: @moi)
    mien = Draft.create!(user: @moi, hub: ailleurs, kind: "document", vault_recording: coffre, title: "Compte rendu", body: "Premières lignes")
    sien = Draft.create!(user: @autre, hub: ailleurs, kind: "document", vault_recording: coffre, title: "Le sien", body: "Texte")

    get "/open/draft/#{mien.id}"
    assert_redirected_to "/drafts/#{mien.id}/edit"
    assert_equal ailleurs.id, session[:hub_id]

    get "/open/draft/#{sien.id}"
    assert_response :not_found
  end
  # #154 : l'écran v2 renvoie vers la v1 sur l'étape où l'on est. Seule une
  # étape de la rétro passe ; le reste retombe sur sa page, comme avant.
  test "une rétrospective s'ouvre sur l'étape demandée, et seulement sur une étape qu'elle a" do
    retro = Current.set(user: @moi, hub: @hub) do
      projet = Project.create!(hub: @hub, name: "Verger rétro", kind: "circle", creator: @moi)
      projet.project_memberships.create!(user: @moi)
      board = projet.install_tool!(kind: "retrospective", name: "Rétrospectives", creator: @moi).root_recording
      Retrospective.start!(board, creator: @moi, title: "Rétro de fin de projet", kind: "end_of_project")
    end

    base = "/app/projects/#{retro.bucket_id}/retrospectives/#{retro.id}?board=#{retro.parent_id}"
    get "/open/recording/#{retro.id}?step=kiss"
    assert_redirected_to "#{base}&step=kiss"
    assert_equal @hub.id, session[:hub_id]

    get "/open/recording/#{retro.id}?step=observations"
    assert_redirected_to base

    get "/open/recording/#{retro.id}?step=//ailleurs.exemple.org"
    assert_redirected_to base
  end
end
