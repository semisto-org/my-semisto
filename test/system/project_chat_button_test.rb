require "application_system_test_case"

# Le bouton « Chat » de la barre du projet (2026-10-05) — à l'écran, aux deux
# largeurs : le menu des salons s'ouvre, ses entrées reçoivent le clic, et la
# barre tient à 390 px. Captures dans tmp/screenshots/ pour la PR.
class ProjectChatButtonSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "QG de démonstration", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.install_tool!(kind: "message_board", creator: @user)
    @project.install_tool!(kind: "todoset", creator: @user)
    @project.install_tool!(kind: "vault", creator: @user)
    %w[general life random compta].each { |n| @project.install_tool!(kind: "campfire", name: n, creator: @user) }
    sign_in_as @user
  end

  test "plusieurs salons : le menu s'ouvre et ses salons mènent à la Messagerie" do
    visit project_path(@project, ancienne: 1)
    assert_no_selector ".tn-tools-grid", text: "general"
    find("[data-testid='project-chat-menu-trigger']").click
    assert_selector "[data-testid='project-chat-panel']", visible: true
    FileUtils.mkdir_p(Rails.root.join("tmp/screenshots"))
    page.save_screenshot(Rails.root.join("tmp/screenshots/chat-projet-desktop.png").to_s)

    channel = @project.rooms.first
    find("[data-testid='project-chat-salon-#{channel.id}']").click
    assert_current_path MessagingHub::Links.room(channel.root_recording)
  end

  test "à 390 px, le bouton et son menu restent dans l'écran" do
    on_mobile do
      visit project_path(@project, ancienne: 1)
      find("[data-testid='project-chat-menu-trigger']").click
      find("[data-testid='project-chat-panel']", visible: true)
      box = page.evaluate_script("(() => { const r = document.querySelector('[data-testid=project-chat-panel]').getBoundingClientRect(); return [r.left, r.right] })()")
      assert_operator box[0], :>=, 0
      assert_operator box[1], :<=, 390
      page.save_screenshot(Rails.root.join("tmp/screenshots/chat-projet-mobile.png").to_s)
    end
  end

  test "désactivé : la pastille l'annonce et l'active d'un clic" do
    @project.disable_chat!
    visit project_path(@project, ancienne: 1)
    page.save_screenshot(Rails.root.join("tmp/screenshots/chat-projet-desactive.png").to_s)
    find("[data-testid='project-chat'][data-state='off']").click
    assert_selector "[data-testid='project-chat'][data-state='on']"
  end
end
