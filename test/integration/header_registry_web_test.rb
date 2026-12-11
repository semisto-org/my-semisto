require "test_helper"

# #249 : les 8 écrans migrés adoptent le canon d'en-tête (shared/_interface_header :
# eyebrow + grand titre plum text-4xl), fini le petit h1 text-2xl font-bold d'un
# registre antérieur. On assert le NOUVEAU registre, jamais l'ancien.
class HeaderRegistryWebTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @admin
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Jardin IT", kind: "circle", creator: @admin)
    @project.project_memberships.create!(user: @admin)
    # Le composeur d'un projet ordinaire est celui de l'app React (#293) : celui de la v1 se mesure dans
    # une session Academy.
    @session = session_academy!(hub: @hub, user: @admin)
    @board = @session.install_tool!(kind: "message_board", name: "Annonces", creator: @admin).root_recording
    # De même, la page d'un document (#294) : celle de la v1 se mesure dans une session Academy.
    @vault = @session.install_tool!(kind: "vault", name: "Docs", creator: @admin).root_recording
    @document = Recording.compose!(bucket: @session, creator: @admin, parent: @vault,
      recordable: Document.new, title: "Charte du jardin")
  end

  def assert_canon_header(path)
    get path
    assert_response :success
    # grand titre plum du canon
    assert_select "h1.text-4xl.text-brand-600", { minimum: 1 }, "#{path} : grand titre canon attendu"
    # plus aucun petit h1 hors canon
    assert_select "h1.text-2xl", false, "#{path} : plus de petit h1 text-2xl hors canon"
  end

  test "les 8 écrans adoptent le registre d'en-tête canon (eyebrow + grand titre plum)" do
    [
      new_project_path(return_to: "conceptio"), # sans return_to, la page est celle de l'app React
      document_path(@document),
      reports_path(ancienne: 1),
      my_timesheets_path(ancienne: 1),
      hub_settings_root_path(ancienne: 1),
      activity_feed_path,
      everything_path(ancienne: 1),
      new_message_board_message_path(@board)
    ].each { |path| assert_canon_header(path) }
  end
end
