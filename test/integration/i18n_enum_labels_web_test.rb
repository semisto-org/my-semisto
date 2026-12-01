require "test_helper"

# #248 — les valeurs d'enum affichées sortent en FR (jamais la valeur brute
# anglaise), et le select « Ajouter un outil » n'a plus d'anglais Basecamp en dur.
class I18nEnumLabelsWebTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @admin
    post switch_hub_path(@hub)
    # Nom sans « Cercle » pour que l'eyebrow FR soit la seule source de ce mot.
    @project = Project.create!(hub: @hub, name: "Jardin IT", kind: "circle", creator: @admin)
    @project.project_memberships.create!(user: @admin)
  end

  # ISC-900 (#1036, Michael 2026-09-02) : « Type d'un projet : Standard,
  # Formation ou Design. » Le premier libellé change, et LUI SEUL — la clé
  # `circle` est du vocabulaire de code, comme pour les lentilles renommées la
  # veille. L'assertion porte donc sur le COUPLE : on interroge l'option par sa
  # valeur technique, inchangée, et on lit le nouveau libellé dessus.
  test "Nouveau projet : le select Type affiche des libellés FR, pas les valeurs brutes" do
    get new_project_path
    assert_response :success
    assert_select "option[value=circle]", text: "Standard"
    # « Formation » a quitté ce select : une session naît depuis Academy.
    assert_select "option[value=academy]", count: 0
    assert_select "option[value=design]", text: "Design"
    assert_select "option", text: "Cercle", count: 0
    # #731 — `hq` a QUITTÉ le sélecteur (le QG est un singleton né de
    # ensure_hq!) : son absence est désormais l'assertion.
    assert_select "option[value=hq]", count: 0
    assert_select "option", text: "circle", count: 0
  end

  # L'autre moitié d'ISC-900, et c'est celle qui compte le plus : renommer un
  # LIBELLÉ ne doit toucher aucune clé. Le jour où quelqu'un « nettoiera » en
  # renommant l'enum, ce banc rougira avant que routes, scopes, API et spec
  # OpenAPI ne se mettent à parler une langue que la base ne connaît pas.
  test "le renommage n'a pas déplacé la clé technique : tout continue de dire circle" do
    assert_includes Project::KINDS, "circle"
    assert_includes Project::CREATABLE_KINDS, "circle"
    assert_equal "circle", @project.reload.kind
    assert_includes Project.where(kind: "circle").pluck(:id), @project.id

    # Le formulaire soumet toujours la valeur technique, et le projet créé la porte.
    assert_difference "Project.count", 1 do
      post projects_path, params: { project: { name: "Chantier neuf", kind: "circle" } }
    end
    assert_equal "circle", Project.order(:id).last.kind
  end

  test "Projet : eyebrow kind en FR + select « Ajouter un outil » 100 % FR" do
    get project_path(@project)
    assert_response :success
    # ISC-900 — l'eyebrow passe par la MÊME clé que le sélecteur, donc il suit le
    # renommage sans qu'on le touche. C'est l'une des surfaces relevées dans la PR.
    assert_match "Standard", response.body # eyebrow (le projet n'a pas de pôle)
    assert_no_match(/Cercle/, response.body)
    # 2026-10-28 — « Ajouter un outil » vit dans « Réglages du projet ».
    get edit_project_path(@project)
    assert_select "option", text: "Tableau de messages"
    assert_select "option", text: "Docs et fichiers"
    # « Transferts d'e-mails » a quitté le sélecteur avec le masquage du
    # 2026-08-03 (voir `outils_masques_test.rb`) : il n'y a plus de libellé FR à
    # y vérifier, et son absence est désormais elle-même une assertion.
    assert_select "option", text: "Transferts d'e-mails", count: 0
    # plus aucun anglais Basecamp en dur dans le select
    assert_select "option", text: "Message Board", count: 0
    assert_select "option", text: "Docs & Files", count: 0
    assert_select "option", text: "Email Forwards", count: 0
  end

  test "Check-ins : la fréquence s'affiche « Hebdo », pas « weekly »" do
    q = @project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @admin).root_recording
    question = Recording.compose!(bucket: @project, creator: @admin, parent: q,
      recordable: Question.new(frequency: "weekly"), title: "Ça va ?")

    get questionnaire_path(q)
    assert_response :success
    assert_match "Hebdo", response.body

    get question_path(question)
    assert_response :success
    assert_match "Hebdo", response.body
  end

  test "Personnes et rôles : les selects rôle affichent Admin/Membre, pas les valeurs brutes" do
    get hub_settings_people_path
    assert_response :success
    assert_select "option[value=member]", text: "Membre"
    assert_select "option[value=admin]", text: "Admin"
    assert_select "option", text: "member", count: 0
  end

  test "Liste de participants : le statut s'affiche en FR" do
    list = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "M")
    Recording.compose!(bucket: @project, creator: @admin, parent: list,
      recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name)

    get participant_list_path(list)
    assert_response :success
    assert_match "Inscrit", response.body
  end
end
