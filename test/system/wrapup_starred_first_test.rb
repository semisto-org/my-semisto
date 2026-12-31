require "application_system_test_case"

# #803 — le Résumé (Wrap-up) met les projets ÉTOILÉS en tête. L'ordre logique est
# tenu par `test/integration/wrapup_starred_first_test.rb` ; ici on le VOIT, et
# c'est la capture jointe à la PR.
class WrapupStarredFirstTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    # Le hub que le shell choisira tout seul, et lui seul : `set_current_hub`
    # retombe sur la PREMIÈRE appartenance, et l'ordre des fixtures ne se devine
    # pas. Même précaution que `activity_design_test`.
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all

    create_project("Ateliers", "Programme d'automne")
    create_project("Cercle IT", "Migration du serveur")
    create_project("Zonage du verger", "Rotation des cultures 2027", starred: true)
  end

  test "le Résumé range les projets étoilés d'abord" do
    sign_in_as @user
    visit activity_feed_path(vue: "resume")

    assert_selector "[data-testid=activity-wrapup]", wait: SERVER_WAIT
    pills = page.all("[data-testid=wrapup-project-pill]").map(&:text)
    assert_equal "Zonage du verger", pills.first,
      "l'étoile passe devant l'alphabet — sinon « Ateliers » ouvrait le résumé"
    screenshot_fullpage("803-resume-projets-etoiles-en-tete")
  end

  private

  def create_project(name, title, starred: false)
    project = Project.create!(hub: @hub, name: name, kind: "circle", creator: @user)
    project.project_memberships.find_or_create_by!(user: @user) { |m| m.starred = starred }
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: project, creator: @user, parent: board, recordable: Message.new, title: title)
             .record_event!(actor: @user, action: "created")
    project
  end
end
