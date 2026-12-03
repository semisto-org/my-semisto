require "test_helper"

# Les canaux des projets ARCHIVÉS (Michael, 2026-10-07) : absents de la colonne
# au quotidien, retrouvés par l'« Aller à », lisibles mais figés — le bandeau
# dit qu'il faut désarchiver le projet pour réactiver le canal.
class MessagerieArchivesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
    end
    sign_in_as @moi

    @projet = Project.create!(hub: @hub, name: "Verger d'Erpent", kind: "circle", creator: @autre)
    @projet.project_memberships.create!(user: @autre)
    @projet.project_memberships.create!(user: @moi)
    @salon = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    @salon.recordable.lines.create!(creator: @autre, body: "La haie est plantée")
    @mienne = @salon.recordable.lines.create!(creator: @moi, body: "Avant")
    @projet.archive!
    post switch_hub_path(@hub)
  end

  test "le canal d'un projet archivé n'est que dans la section cachée que la recherche révèle" do
    get messagerie_path(liste: 1)
    assert_response :success

    assert_select "[data-testid=messagerie-canal]", text: /Verger/, count: 0
    assert_select "section[data-testid=messagerie-archives][hidden]" do
      assert_select "a[data-testid=messagerie-canal-archive][hidden][data-list-filter-en-recherche][data-list-filter-target=row]", text: /Verger d'Erpent/
    end
  end

  test "un projet archivé dont je ne suis pas membre n'apparaît pas" do
    etranger = Project.create!(hub: @hub, name: "Projet des autres", kind: "circle", creator: @autre)
    etranger.project_memberships.create!(user: @autre)
    etranger.install_tool!(kind: "campfire", name: "Chat", creator: @autre)
    etranger.archive!

    get messagerie_path(liste: 1)
    assert_select "[data-testid=messagerie-canal-archive]", count: 1
  end

  test "le canal archivé se lit, sans composer, avec le bandeau qui dit de désarchiver" do
    get messagerie_salon_path(@salon)
    assert_response :success

    assert_select "[data-testid=campfire-line]", text: /La haie est plantée/
    assert_select "form#composer", count: 0
    assert_select "[data-testid=messagerie-sourdine]", count: 0
    assert_select "[data-testid=messagerie-pastille-archive]", text: "archivé"
    assert_select "[data-testid=canal-archive]", text: /désarchive le projet/
    assert_select "[data-testid=canal-archive-desarchiver]"
    # Ni réaction, ni réponse dans le menu de la ligne.
    assert_select "[data-testid=chat-boost-menu-emoji]", count: 0
    assert_select "[data-testid=campfire-line-reply]", count: 0
    assert_select "[data-testid=campfire-line-thread]", count: 0
    # Ouvert, il reste en vue dans la colonne : on sait où l'on est.
    assert_select "section[data-testid=messagerie-archives]:not([hidden])" do
      assert_select "a[data-testid=messagerie-canal-archive][aria-current=page]:not([hidden])"
    end
  end

  test "qui ne peut pas écrire dans le projet lit à qui demander, sans bouton" do
    Membership.find_by(user: @moi, hub: @hub).update_column(:role, "member")
    @projet.update_columns(access: "invite_only")
    @projet.project_memberships.find_by(user: @moi).destroy!
    get messagerie_salon_path(@salon)
    assert_response :success
    assert_select "[data-testid=canal-archive]", text: /un membre du projet doit le désarchiver/
    assert_select "[data-testid=canal-archive-desarchiver]", count: 0
  end

  test "on ne peut plus y écrire, même en forgeant la requête" do
    assert_no_difference -> { CampfireLine.count } do
      post campfire_campfire_lines_path(@salon), params: { campfire_line: { body: "Encore un mot" } }
    end
    assert_response :forbidden
  end

  test "on ne retouche pas non plus une ligne d'un canal archivé" do
    patch campfire_campfire_line_path(@salon, @mienne), params: { campfire_line: { body: "Après" } }
    assert_response :forbidden
    assert_equal "Avant", @mienne.reload.body
  end

  test "désarchiver depuis le bandeau réactive le projet et ramène au canal" do
    patch project_path(@projet), params: { project: { status: "active" }, canal: @salon.id }
    assert_redirected_to messagerie_salon_path(@salon)
    assert_equal "active", @projet.reload.status

    get messagerie_salon_path(@salon)
    assert_select "form#composer"
    assert_select "[data-testid=canal-archive]", count: 0
  end

  test "un canal d'un autre projet ne détourne pas le retour" do
    autre = Project.create!(hub: @hub, name: "Autre", kind: "circle", creator: @autre)
    autre.project_memberships.create!(user: @moi)
    ailleurs = autre.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording

    patch project_path(@projet), params: { project: { status: "active" }, canal: ailleurs.id }
    assert_redirected_to project_path(@projet)
  end

  test "un canal archivé ouvert n'est pas celui qu'on rouvre en revenant" do
    get messagerie_salon_path(@salon)
    get messagerie_path
    assert_response :success
  end
end
