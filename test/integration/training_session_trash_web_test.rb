require "test_helper"

# 2026-11-04 : « SUPPRIMER LA SESSION » depuis les Réglages de la session.
# Michael voulait jeter une session créée en doublon et rien ne le permettait.
# La session part à la corbeille du hub (restaurable), admins du hub seulement,
# et jamais quand elle a des inscrit·es (elle s'annule à la place).
class TrainingSessionTrashWebTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)   # admin de wallonie
    @member = users(:two)  # membre de wallonie
    @activity = Project.create!(hub: @hub, name: "Immersion en double", kind: "academy", creator: @admin)
    @activity.project_memberships.create!(user: @admin)
    @activity.project_memberships.create!(user: @member)
  end

  test "un admin voit le bouton et met la session à la corbeille" do
    sign_in_hub @admin
    get edit_project_training_path(@activity)
    assert_select "[data-testid=session-trash-button]"

    patch trash_project_training_path(@activity)
    assert_redirected_to root_path # sans le grant `academio`, retour à l'accueil
    assert @activity.reload.trashed?
    assert_not_nil @activity.trashed_at
  end

  test "avec le grant Academy, retour à la liste des activités" do
    InterfaceGrant.create!(user: @admin, hub: @hub, interface: "academio")
    sign_in_hub @admin
    patch trash_project_training_path(@activity)
    assert_redirected_to academio_activities_path
  end

  test "une session avec des inscrit·es ne se supprime pas, ni à l'écran ni à la porte" do
    sign_in_hub @admin
    contact = @hub.contacts.create!(kind: "person", first_name: "Ada", last_name: "Inscrite")
    list = @activity.training_root || @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    Recording.compose!(bucket: @activity, parent: list, creator: @admin,
                      recordable: Participant.new(contact: contact, status: "registered", source: "form"))

    get edit_project_training_path(@activity)
    assert_select "[data-testid=session-trash-button]", count: 0
    assert_select "[data-testid=session-trash-blocked]", text: /1 inscrit·e/

    patch trash_project_training_path(@activity)
    assert_redirected_to edit_project_training_path(@activity)
    assert_not @activity.reload.trashed?
  end

  test "un membre non admin ne peut pas supprimer la session" do
    sign_in_hub @member
    get edit_project_training_path(@activity)
    assert_select "[data-testid=session-trash-button]", count: 0
    assert_select "[data-testid=session-trash-admins-only]"

    patch trash_project_training_path(@activity)
    assert_response :forbidden
    assert_not @activity.reload.trashed?
  end

  private

  def sign_in_hub(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end
end
