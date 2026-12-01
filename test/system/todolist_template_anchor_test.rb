require "application_system_test_case"

# #811 — la date d'ancrage au navigateur. Elle vit dans UN champ visible et se
# recopie dans le champ caché de chaque carte : c'est ce que le contrôleur
# Stimulus fait, et ce qu'aucun test d'intégration ne peut prouver.
# Source de la capture jointe à la PR.
class TodolistTemplateAnchorTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")

    @projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording

    @modele = @hub.todolist_templates.create!(name: "Plantation d'un jardin-forêt", creator: @user)
    @modele.items.create!(title: "Commander les plants", due_offset_days: -7, position: 0)
    @modele.items.create!(title: "Planter", due_offset_days: 0, position: 1)
    @modele.items.create!(title: "Ranger le matériel", position: 2)

    sign_in_as @user
  end

  test "choisir une date d'ancrage cale tout l'échéancier du modèle déposé" do
    visit new_todoset_template_copy_path(@todoset)
    assert_selector "[data-testid=template-anchor]"
    assert_text "J-7"
    screenshot_fullpage("811-date-d-ancrage")

    js_fill "template-anchor-date", "2027-03-01"
    js_submit "[data-testid=use-template-#{@modele.id}]"

    assert_selector "h1", text: "À faire"
    liste = @todoset.children.where(recordable_type: "Todolist").last
    echeances = liste.children.where(recordable_type: "Todo").order(:position, :id).map { |t| t.recordable.due_on }
    assert_equal [ Date.new(2027, 2, 22), Date.new(2027, 3, 1), nil ], echeances,
      "la date choisie au champ visible a bien voyagé jusqu'au POST"
  end
end
