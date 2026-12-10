require "test_helper"

# Règle produit (Michael, 2026-07-07) : tout textarea de contenu libre est un
# éditeur riche ActionText — depuis #730 c'est LEXXY partout (partial partagé
# `shared/_rich_editor`), plus un Trix nu — le HTML TipTap importé du legacy
# doit se RENDRE, jamais s'afficher en code. Ce test épingle, surface par surface, la présence
# de l'éditeur riche dans les formulaires ET le rendu (non échappé) du HTML
# stocké. Exceptions assumées (et non testées ici) : champs-listes machine-parsés
# (packing_list, checklists, galeries — une entrée par ligne) et cellules du
# tableur Planto (l'éditeur canon des fiches botaniques, #242).
class RichTextareasTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "projet : description en éditeur riche, HTML legacy rendu (fiche, cartes)" do
    # Le formulaire de création n'a plus de description (Michael, 2026-10-28) :
    # elle se renseigne ensuite, dans « Nom et description ».
    # (L'écran de création est celui de l'app React : son absence de champ « Description » est tenue par
    # `NouveauProjet.test.tsx`, « pas de description à la création ».)
    get "/api/v1/my/projects/new", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_not_includes JSON.parse(response.body)["new_project"].keys, "description"

    post projects_path, params: { project: { name: "Forêt gourmande", kind: "design",
                                             description: "<div>Un <strong>jardin-forêt</strong> nourricier</div>" } }
    project = Project.order(:created_at).last
    assert_equal "Un jardin-forêt nourricier", project.description.to_plain_text

    get project_path(project, ancienne: 1)
    assert_response :success
    assert_select ".prose-sm strong", text: "jardin-forêt" # rendu, pas échappé
    assert_no_match "&lt;strong&gt;", response.body

    get projects_path(ancienne: 1)
    assert_response :success # cartes : to_plain_text, pas de HTML brut
    assert_no_match "<strong>Un", response.body
  end

  test "contact : notes en éditeur riche dans le formulaire (la fiche, elle, est en React)" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Dupont",
                                    notes: "<div>Rencontrée aux <em>4 Sources</em></div>")
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)
    get edit_contacto_contact_path(contact)
    assert_select "lexxy-editor#contact_notes", 1

    get contacto_contact_path(contact)
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "brouillon : quick-compose en éditeur riche, aperçu en texte brut, publication fidèle" do
    get drafts_path(v1: 1)
    assert_select "lexxy-editor", minimum: 1

    post drafts_path, params: { draft: { title: "Récolte", body: "<div>Pommes <strong>tardives</strong></div>" } }
    draft = Draft.order(:created_at).last
    assert_equal "Pommes tardives", draft.body.to_plain_text

    get drafts_path(v1: 1)
    assert_no_match "&lt;strong&gt;", response.body # aperçu to_plain_text

    board_project = @hub.projects.create!(name: "Verger", kind: "circle", creator: @user)
    board_project.project_memberships.create!(user: @user)
    board = board_project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    post publish_draft_path(draft), params: { message_board_id: board.id }
    message = Message.order(:created_at).last
    assert_equal "Pommes tardives", message.body.to_plain_text
  end

  test "brouillon vide : refus gracieux, pas de 500" do
    post drafts_path, params: { draft: { title: "Sans corps", body: "" } }
    assert_redirected_to drafts_path(v1: 1)
    assert_equal 0, Draft.where(title: "Sans corps").count
  end

  test "lien cloud : notes en éditeur riche au formulaire, rendues sur la fiche" do
    project = @hub.projects.create!(name: "Cercle docs", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    vault = project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording

    get new_vault_cloud_link_path(vault, retour: "academio") # le composeur v1 ; sans `retour`, React le sert
    assert_select "lexxy-editor", 1
  end

  test "finances : notes de recette et de dépense en éditeur riche" do
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)

    get new_administratio_revenue_path
    assert_select "lexxy-editor#revenue_notes", 1

    get new_administratio_expense_path
    assert_select "lexxy-editor#expense_notes", 1
  end

  test "événement de planning : hébergement et repas en éditeur riche (section logistique)" do
    # Une activité Academy : depuis le 2026-08-01 c'est le seul contexte où le
    # composer offre la logistique (et donc ses deux éditeurs riches).
    project = @hub.projects.create!(name: "Formation agenda", kind: "academy", creator: @user)
    project.project_memberships.create!(user: @user)
    schedule = project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording

    get new_schedule_schedule_entry_path(schedule, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=logistics-section]" do
      assert_select "lexxy-editor", minimum: 2 # accommodation_info + meals_info
    end
  end
end
