require "application_system_test_case"

# #813 — l'écran d'export au navigateur : lancer, voir l'archive apparaître prête
# avec ses compteurs, et le lien de téléchargement. Source de la capture jointe
# à la PR.
class HubExportTest < ApplicationSystemTestCase
  # Le banc système n'inclut pas les aides de file par défaut : on joue le job
  # nous-mêmes, comme le ferait le worker une minute plus tard.
  include ActiveJob::TestHelper

  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")

    projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "all_access")
    board = projet.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: projet, creator: @user, parent: board,
                       recordable: Message.new(body: "<div>Plan de plantation d'automne.</div>"),
                       title: "Plan de plantation")

    sign_in_as @user
  end

  test "lancer un export depuis l'Adminland, et le voir prêt" do
    # v2 (C9) : la carte du tableau de bord mène à l'écran React ; l'écran v1
    # reste servi à son adresse.
    visit hub_settings_exports_path

    assert_selector "[data-testid=export-start]"
    js_submit "[data-testid=export-start]"
    assert_selector "[data-testid=export-row]", count: 1

    # Le job tourne en file : on le joue, puis on recharge — c'est exactement ce
    # que verra l'admin qui revient sur l'écran une minute plus tard.
    perform_enqueued_jobs
    visit hub_settings_exports_path

    assert_text I18n.t("ui.exports_status_ready")
    assert_selector "[data-testid=export-download]"
    assert_selector "[data-testid=export-counts]"
    screenshot_fullpage("813-export-du-hub")

    export = @hub.hub_exports.last
    assert export.reload.downloadable?
    assert_operator export.recordings_count, :>, 0
  end
end
