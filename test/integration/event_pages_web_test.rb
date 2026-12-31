require "test_helper"

# G9.2/G9.3 — page riche liée à un événement (Document enfant). Création depuis
# l'événement, réutilisation de l'éditeur Document (show/edit/update top-level),
# fil d'ariane / lien retour POLYMORPHE, et non-régression des documents sous Vault.
class EventPagesWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @event = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: Time.current), title: "Atelier taille")
  end

  test "créer la page d'un événement compose un Document enfant et redirige vers son éditeur" do
    assert_difference -> { Recording.where(recordable_type: "Document").count }, 1 do
      post schedule_entry_page_path(@event), params: { document: { title: "Compte-rendu", body: "<div>À faire</div>" } }
    end
    doc = @event.recordable.page
    assert doc.present?
    assert_equal @event, doc.recording.parent
    assert_redirected_to document_path(doc.recording)
    follow_redirect!
    assert_match "À faire", response.body
  end

  test "créer une page quand elle existe déjà ne duplique pas (garde d'unicité)" do
    existing = Recording.compose!(bucket: @project, creator: @user, parent: @event,
      recordable: Document.new, title: "Déjà là")
    assert_no_difference -> { Recording.where(recordable_type: "Document").count } do
      post schedule_entry_page_path(@event), params: { document: { title: "Bis", body: "<div>x</div>" } }
    end
    assert_redirected_to document_path(existing)
  end

  test "new redirige vers la page existante au lieu d'un nouveau formulaire" do
    existing = Recording.compose!(bucket: @project, creator: @user, parent: @event,
      recordable: Document.new, title: "Déjà là")
    get new_schedule_entry_page_path(@event)
    assert_redirected_to document_path(existing)
  end

  test "back-link polymorphe : la page d'un événement renvoie vers l'événement (_top)" do
    post schedule_entry_page_path(@event), params: { document: { title: "CR", body: "<div>y</div>" } }
    doc = @event.recordable.page
    get document_path(doc.recording)
    assert_response :success
    # lien retour vers l'événement, cassant la frame de la modale
    assert_select "a[href=?][data-turbo-frame=_top]", schedule_entry_path(@event)
    assert_select "a", text: /Atelier taille/
  end

  test "non-régression : un document sous Vault garde son back-link vers le Vault" do
    # Dans un projet ordinaire, la page du document est celle de l'app React (#294) : son fil d'Ariane (retour
    # au dossier, nom du projet) se prouve dans `Document.test.tsx` et la page de l'API (`folder`, `project`).
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc = Recording.compose!(bucket: @project, creator: @user, parent: vault, recordable: Document.new, title: "Charte")
    get document_path(doc)
    assert_redirected_to "/app/projects/#{@project.id}/documents/document/#{doc.id}"

    # La v1 reste servie pour une session Academy : le retour vit dans le fil de la barre permanente, qui remonte
    # TOUTE la chaîne d'ancêtres : ici « projet › Docs ».
    session = session_academy!(hub: @hub, user: @user)
    the_vault = session.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc = Recording.compose!(bucket: session, creator: @user, parent: the_vault, recordable: Document.new, title: "Charte")
    doc.recordable.update!(body: "<div>v1</div>")
    get document_path(doc)
    assert_response :success
    assert_select "[data-testid=perma-crumbs] a[href=?]", vault_path(the_vault)
    assert_select "[data-testid=perma-crumbs] a[href=?]", project_path(session)
    # La distinction historique « ce lien-ci casse la frame, celui-là non » n'a
    # plus lieu d'être : la barre est rendue par le LAYOUT, donc jamais à
    # l'intérieur d'une frame. `_top` y est uniforme et sans effet de bord.
  end

  test "éditer la page d'un événement réutilise l'éditeur Document (snapshot de version)" do
    post schedule_entry_page_path(@event), params: { document: { title: "CR", body: "<div>v1</div>" } }
    doc = @event.recordable.page
    assert_difference -> { DocumentVersion.count }, 1 do
      patch document_path(doc.recording), params: { document: { title: "CR", body: "<div>v2</div>" } }
    end
    follow_redirect!
    assert_match "v2", response.body
  end

  test "isolation multi-hub : impossible de créer la page d'un événement d'un autre hub" do
    other_hub = Hub.create!(name: "Autre hub")
    other_project = Project.create!(hub: other_hub, name: "X", kind: "circle", creator: @user)
    # #1170 — la garde d'écriture du modèle lit `Current.user` ET le hub du projet :
    # @user n'est membre d'aucun projet de cet autre hub, donc le décor se pose
    # sous l'identité de son membre. Créer l'adhésion suffit — c'est d'ailleurs
    # l'état que l'application produit toujours (`ProjectsController#create`).
    other_project.project_memberships.find_or_create_by!(user: @user)
    other_schedule = other_project.install_tool!(kind: "schedule", name: "Cal", creator: @user).root_recording
    other_event = Recording.compose!(bucket: other_project, creator: @user, parent: other_schedule,
      recordable: ScheduleEntry.new(starts_at: Time.current), title: "Ailleurs")
    # current_hub = @hub → l'événement d'other_hub est introuvable (in_hub) → 404
    # (en intégration l'exception est rescue en 404, pas levée : assert_response, pas assert_raises).
    post schedule_entry_page_path(other_event), params: { document: { title: "z", body: "<div>z</div>" } }
    assert_response :not_found
    assert_nil other_event.recordable.page, "aucune page ne doit être créée pour un événement d'un autre hub"
  end
end
