require "application_system_test_case"

# #809 — « Enregistrer comme modèle » au navigateur : le geste depuis le ··· du
# projet, la confirmation, et le modèle qui atterrit dans l'Adminland pendant que
# le projet d'origine reste à sa place. Source de la capture jointe à la PR.
class ProjectSaveAsTemplateTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Formation type", kind: "circle",
                               creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: board,
                       recordable: Message.new(body: "<div>Bienvenue au cursus.</div>"), title: "Mot d'accueil")
    sign_in_as @user
  end

  test "enregistrer un projet comme modèle, sans perdre le projet" do
    visit project_path(@project, ancienne: 1)
    js_click "[data-testid=project-settings-menu] summary, [data-testid=project-settings-menu] button"
    assert_selector "[data-testid=project-save-as-template]"

    # `turbo_confirm` : on l'accepte comme un humain (vrai clic — un
    # `execute_script` qui ouvre un `confirm` ne rend jamais la main au pilote).
    accept_confirm { find("[data-testid=project-save-as-template]").click }

    assert_text I18n.t("ui.template_copy_name", name: "Formation type")
    screenshot_fullpage("809-modeles-adminland")

    template = @hub.projects.find_by!(is_template: true)
    assert_equal 1, template.recordings.where(recordable_type: "Message").count,
      "le modèle emporte le contenu, pas seulement les outils"

    # L'original n'a pas bougé : il est toujours sur l'accueil.
    visit root_path(ancienne: 1)
    assert_text "Formation type"
    assert_not @project.reload.is_template?
  end
end
