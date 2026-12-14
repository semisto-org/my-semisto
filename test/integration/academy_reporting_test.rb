require "test_helper"

class AcademyReportingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Formation taille", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.install_tool!(kind: "reporting", name: "Reporting", creator: @user)
    @list = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @cat = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                              recordable: ParticipantCategory.new(label: "Standard", quota: 10), title: "Standard")
    contact = @hub.contacts.create!(kind: "person", first_name: "A", email: "a@example.com")
    Recording.compose!(bucket: @project, creator: @user, parent: @list,
                       recordable: Participant.new(contact: contact, participant_category: @cat.recordable, status: "registered"), title: "A")
  end

  test "academy project reporting shows participant count and fill rate" do
    get project_reporting_path(@project, ancienne: 1)
    assert_response :success
    assert_match "participant", response.body
    assert_match "Standard", response.body
    assert_match "1/10", response.body
  end
  # Epic #355 (P4) — la ligne « dont adhésions ASBL : N × 1 € » apparaît quand des
  # adhésions sont nées de cette activité (opt-in au 1er paiement).
  test "le bilan financier montre les adhésions ASBL issues de l'activité" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Opt", last_name: "In", email: "optin@example.com")
    participant = Recording.compose!(bucket: @project, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, participant_category: @cat.recordable,
        status: "registered", membership_opt_in: true), title: "Opt").recordable
    participant.payments.create!(amount_cents: 12000, status: "pending").mark_paid!

    get project_reporting_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=memberships-line]", text: I18n.t("ui.dont_adhesions_asbl", count: 1)
  end

  test "sans adhésion issue de l'activité, pas de ligne adhésions" do
    get project_reporting_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=memberships-line]", count: 0
  end
end
