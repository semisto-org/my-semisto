require "test_helper"

# #479 — le défaut d'origine : GET /schedules/<id d'un Todoset> rendait un
# calendrier intitulé « To-dos ». Un recording visible mais d'un AUTRE type
# que l'écran doit être un 404 — en lecture comme en écriture.
# (show_exceptions :rescuable — on asserte le 404 rendu, pas l'exception.)
class ToolScreenTypeMismatchTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Croisement", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @todoset  = @project.install_tool!(kind: "todoset", creator: @user).root_recording
    @schedule = @project.install_tool!(kind: "schedule", creator: @user).root_recording
  end

  test "un écran d'outil refuse l'id d'un recording visible d'un autre type" do
    %w[schedules messages documents todolists cards vaults questions plans].each do |screen|
      get "/#{screen}/#{@todoset.id}"
      assert_response :not_found, "/#{screen}/<Todoset> doit être un 404, pas une page plausible"
    end
    get "/todosets/#{@schedule.id}"
    assert_response :not_found, "/todosets/<Schedule> doit être un 404"
  end

  test "l'écriture aussi : les params de l'écran A ne mutent jamais un recordable de type B" do
    title_before = @todoset.title
    patch "/messages/#{@todoset.id}", params: { message: { title: "Détourné" } }
    assert_response :not_found
    assert_equal title_before, @todoset.reload.title, "le PATCH refusé ne doit rien écrire"
  end
end
