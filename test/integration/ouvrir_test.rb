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
      project = Project.create!(hub: hub, name: "Verger #{titre}", kind: "circle", creator: createur, access: "invite_only")
      membres.each { |m| project.project_memberships.create!(user: m) }
      todoset = project.install_tool!(kind: "todoset", name: "À faire", creator: createur).root_recording
      list = Recording.compose!(bucket: project, creator: createur, parent: todoset, recordable: Todolist.new, title: "Chantier")
      [ project, Recording.compose!(bucket: project, creator: createur, parent: list, recordable: Todo.new, title: titre) ]
    end
  end

  test "une tâche d'un autre de mes hubs : le hub passe dans la session, puis sa page React s'ouvre" do
    elsewhere = hubs(:catalunya)
    assert @moi.memberships.exists?(hub: elsewhere), "le décor : je suis membre des deux hubs"
    project, task = projet_avec_tache(hub: elsewhere, createur: @moi, membres: [ @moi ], titre: "Planter")

    get "/open/recording/#{task.id}"
    assert_redirected_to "/app/projects/#{project.id}/todos/#{task.id}"
    assert_equal elsewhere.id, session[:hub_id]
  end

  test "un événement d'un autre de mes hubs : le hub passe dans la session, puis sa fiche React s'ouvre" do
    elsewhere = hubs(:catalunya)
    event = Current.set(user: @moi, hub: elsewhere) do
      project = Project.create!(hub: elsewhere, name: "Verger agenda", kind: "circle", creator: @moi, access: "invite_only")
      project.project_memberships.create!(user: @moi)
      agenda = project.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
      Recording.compose!(bucket: project, creator: @moi, parent: agenda, title: "Chantier",
                         recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 9)))
    end

    get "/open/recording/#{event.id}"
    assert_redirected_to "/app/events/#{event.id}"
    assert_equal elsewhere.id, session[:hub_id]
  end

  test "un projet : redirige vers sa page v1" do
    project, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Tailler")
    get "/open/project/#{project.id}"
    assert_redirected_to "/app/projects/#{project.id}"
    assert_equal @hub.id, session[:hub_id]
  end

  test "to=reporting : la page Rapports du projet, même garde" do
    project, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Rapports")
    get "/open/project/#{project.id}", params: { to: "reporting" }
    assert_redirected_to "/app/projects/#{project.id}/reporting"
    assert_equal @hub.id, session[:hub_id]
    project.update_column(:kind, "academy")
    sign_in_as @autre
    get "/open/project/#{project.id}", params: { to: "reporting" }
    assert_response :not_found
  end

  test "un hub dont je ne suis pas membre : 404, et la session ne bouge pas" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @autre, role: "admin")
    project, task = projet_avec_tache(hub: elsewhere, createur: @autre, membres: [ @autre ], titre: "Secret")

    get "/open/recording/#{task.id}"
    assert_response :not_found
    get "/open/project/#{project.id}"
    assert_response :not_found
    assert_not_equal elsewhere.id, session[:hub_id]
  end

  test "un projet sur invitation où je ne suis pas : il s'ouvre en lecture, comme en v1" do
    project, task = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Privé")
    sign_in_as @autre
    get "/open/recording/#{task.id}"
    assert_response :redirect
    get "/open/project/#{project.id}"
    assert_redirected_to "/app/projects/#{project.id}"
    assert_not project.writable_by?(@autre), "lire n'ouvre pas l'écriture"
  end

  test "une session Academy où je ne suis pas : 404" do
    project, task = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Session")
    project.update_column(:kind, "academy")
    sign_in_as @autre
    get "/open/recording/#{task.id}"
    assert_response :not_found
    get "/open/project/#{project.id}"
    assert_response :not_found
  end

  test "une mention : la suivre la marque lue, puis mène à ce dont elle parle" do
    _, task = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi, @autre ], titre: "Greffer")
    mention = Notification.create!(recipient: @moi, actor: @autre, recording: task, kind: "mention", hub: @hub)

    get "/open/notification/#{mention.id}"
    assert_response :redirect
    assert mention.reload.read_at, "suivre une mention la marque lue, comme en v1"
  end

  test "la mention de quelqu'un d'autre : 404, et elle reste non lue" do
    _, task = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi, @autre ], titre: "Greffer")
    own = Notification.create!(recipient: @autre, actor: @moi, recording: task, kind: "mention", hub: @hub)

    get "/open/notification/#{own.id}"
    assert_response :not_found
    assert_nil own.reload.read_at
  end

  test "une liste archivée s'ouvre dans sa page React, qui la sert avec son bouton Restaurer" do
    elsewhere = hubs(:catalunya)
    project, task = projet_avec_tache(hub: elsewhere, createur: @moi, membres: [ @moi ], titre: "Pailler")
    list = task.parent
    list.archive!

    get "/open/recording/#{list.id}"
    assert_redirected_to "/app/projects/#{project.id}/todolists/#{list.id}"
    assert_equal elsewhere.id, session[:hub_id]
  end

  test "une liste à la corbeille : 404, comme un objet absent" do
    elsewhere = hubs(:catalunya)
    _, task = projet_avec_tache(hub: elsewhere, createur: @moi, membres: [ @moi ], titre: "Bouturer")
    list = task.parent
    list.trash!

    get "/open/recording/#{list.id}"
    assert_response :not_found
  end

  test "un identifiant inconnu : 404" do
    get "/open/recording/0"
    assert_response :not_found
  end
  # Onglet Documents v2 : les gestes d'écriture confiés à la v1, sur un dossier.
  def coffre_de(project, hub:, createur:)
    Current.set(user: createur, hub: hub) { project.install_tool!(kind: "vault", name: "Docs & fichiers", creator: createur).root_recording }
  end

  test "geste nouveau_document sur un dossier d'un autre de mes hubs : l'éditeur s'ouvre, dans ce hub" do
    elsewhere = hubs(:catalunya)
    project, = projet_avec_tache(hub: elsewhere, createur: @moi, membres: [ @moi ], titre: "Semer")
    vault = coffre_de(project, hub: elsewhere, createur: @moi)

    get "/open/recording/#{vault.id}?geste=nouveau_document"
    assert_redirected_to "/vaults/#{vault.id}/documents/new"
    assert_equal elsewhere.id, session[:hub_id]
    # L'adresse v1 du composeur mène à celui de l'app React (#294), dans le hub posé par la porte.
    follow_redirect!
    assert_redirected_to "/app/projects/#{project.id}/documents/new?folder=#{vault.id}"
  end

  test "geste nouveau_lien : le formulaire v1 d'un lien cloud dans ce dossier" do
    project, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Lier")
    vault = coffre_de(project, hub: @hub, createur: @moi)
    get "/open/recording/#{vault.id}?geste=nouveau_lien"
    assert_redirected_to "/vaults/#{vault.id}/cloud_links/new"
  end

  test "geste nouveau : le dossier v1 s'ouvre avec son menu « + Nouveau » déplié" do
    project, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Ranger")
    vault = coffre_de(project, hub: @hub, createur: @moi)
    get "/open/recording/#{vault.id}?geste=nouveau"
    assert_redirected_to "/vaults/#{vault.id}?ancienne=1&nouveau=1"
    follow_redirect!
    assert_response :success
    assert_select "details[data-testid=vault-new-menu][open]"

    get "/vaults/#{vault.id}?ancienne=1"
    assert_select "details[data-testid=vault-new-menu]:not([open])"
  end

  test "geste telecharger : redirige vers la route v1 du zip pour qui écrit ; ailleurs que sur un dossier, ignoré" do
    project, task = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Archiver")
    vault = coffre_de(project, hub: @hub, createur: @moi)
    get "/open/recording/#{vault.id}?geste=telecharger"
    assert_redirected_to "/vaults/#{vault.id}/download"

    get "/open/recording/#{task.id}?geste=telecharger"
    assert_response :redirect
    assert_not_includes response.location, "/download"
  end

  test "the English gestures the React screens send lead to the same places as the former French ones" do
    project, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Archiver")
    vault = coffre_de(project, hub: @hub, createur: @moi)
    { "download" => "/vaults/#{vault.id}/download", "new_document" => "/vaults/#{vault.id}/documents/new",
      "new_link" => "/vaults/#{vault.id}/cloud_links/new", "new" => "/vaults/#{vault.id}?ancienne=1&nouveau=1" }.each do |intent, target|
      get "/open/recording/#{vault.id}?intent=#{intent}"
      assert_redirected_to target, intent
    end
  end

  test "un geste ailleurs que sur un dossier est ignoré : la page ordinaire s'ouvre" do
    project, task = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Écrire")
    vault = coffre_de(project, hub: @hub, createur: @moi)
    document = Current.set(user: @moi, hub: @hub) { Document.post!(vault, creator: @moi, title: "Compte rendu", body: "Texte") }

    get "/open/recording/#{document.id}?geste=nouveau_document"
    assert_redirected_to "/app/projects/#{project.id}/documents/document/#{document.id}"
    get "/open/recording/#{task.id}?geste=nouveau_document"
    assert_response :redirect
    assert_not_includes response.location, "documents/new"
  end

  test "la page d'un événement ne boucle pas : la porte mène à sa page v1, pas à l'écran React qui répond 404" do
    project, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Tailler")
    agenda = Current.set(user: @moi, hub: @hub) { project.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi).root_recording }
    event = Recording.compose!(bucket: project, creator: @moi, parent: agenda,
                                   recordable: ScheduleEntry.new(starts_at: Time.current), title: "Atelier taille")
    page = Recording.compose!(bucket: project, creator: @moi, parent: event, recordable: Document.new, title: "Compte rendu")

    get "/open/recording/#{page.id}"
    assert_redirected_to document_path(page)
    follow_redirect!
    assert_response :success
  end

  test "un geste sur un dossier d'un hub dont je ne suis pas membre : 404" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @autre, role: "admin")
    project, = projet_avec_tache(hub: elsewhere, createur: @autre, membres: [ @autre ], titre: "Loin")
    vault = coffre_de(project, hub: elsewhere, createur: @autre)

    get "/open/recording/#{vault.id}?geste=nouveau_document"
    assert_response :not_found
    assert_not_equal elsewhere.id, session[:hub_id]
  end

  # Un lecteur (projet sur invitation dont il n'est pas membre) ouvre le
  # dossier par la porte (lecture, `openable_by`) mais n'écrit pas : aucun
  # geste ne le mène à un formulaire, il retombe sur le dossier.
  test "un lecteur seul : le geste retombe sur le dossier, jamais sur un formulaire" do
    project, = projet_avec_tache(hub: @hub, createur: @moi, membres: [ @moi ], titre: "Privé")
    vault = coffre_de(project, hub: @hub, createur: @moi)
    sign_in_as @autre
    assert_not project.writable_by?(@autre), "le décor : l'autre ne fait que lire"

    %w[nouveau_document nouveau_lien nouveau telecharger].each do |action|
      get "/open/recording/#{vault.id}?geste=#{action}"
      assert_redirected_to "/app/projects/#{project.id}/documents/#{vault.id}", action
    end
  end

  test "un de mes brouillons d'un autre de mes hubs : son éditeur s'ouvre ; celui d'un autre, 404" do
    elsewhere = hubs(:catalunya)
    project, = projet_avec_tache(hub: elsewhere, createur: @moi, membres: [ @moi, @autre ], titre: "Rédiger")
    vault = coffre_de(project, hub: elsewhere, createur: @moi)
    mine = Draft.create!(user: @moi, hub: elsewhere, kind: "document", vault_recording: vault, title: "Compte rendu", body: "Premières lignes")
    own = Draft.create!(user: @autre, hub: elsewhere, kind: "document", vault_recording: vault, title: "Le sien", body: "Texte")

    get "/open/draft/#{mine.id}"
    assert_redirected_to "/drafts/#{mine.id}/edit"
    assert_equal elsewhere.id, session[:hub_id]

    get "/open/draft/#{own.id}"
    assert_response :not_found
  end
  # #154 : l'écran v2 renvoie vers la v1 sur l'étape où l'on est. Seule une
  # étape de la rétro passe ; le reste retombe sur sa page, comme avant.
  test "une rétrospective s'ouvre sur l'étape demandée, et seulement sur une étape qu'elle a" do
    retro = Current.set(user: @moi, hub: @hub) do
      project = Project.create!(hub: @hub, name: "Verger rétro", kind: "circle", creator: @moi)
      project.project_memberships.create!(user: @moi)
      board = project.install_tool!(kind: "retrospective", name: "Rétrospectives", creator: @moi).root_recording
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
