require "application_system_test_case"

# #893 — la démonstration AU NAVIGATEUR.
#
# Deux choses ne se prouvent qu'à l'écran : que le badge « Démo » se voit sans
# qu'on le cherche, et qu'aucun des six outils de chaque projet ne s'ouvre sur du
# vide. C'est aussi ce banc qui produit les captures jointes à la PR — une démo
# se juge à l'œil, pas à un compte de lignes.
class DemoProjects893SystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @user.update!(full_name: "Michael Brasseur")
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")
    @hub.poles.find_or_create_by!(canonical_key: "academy") { |p| p.label = "Academy" }
    @hub.poles.find_or_create_by!(canonical_key: "design_lab") { |p| p.label = "Design Lab" }
    @hub.ensure_hq!(@user)

    Current.hub = @hub
    Current.user = nil
    @projects = Demo::Seeder.new(hub: @hub, user: @user).call.projects
    Current.reset
  end

  def screenshot(name)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.save_screenshot(dir.join("#{name}.png").to_s)
  end

  test "les deux projets s'annoncent comme démonstration sur l'accueil" do
    sign_in_as @user
    visit projects_path(ancienne: 1)

    @projects.each do |project|
      assert_selector "[data-testid=project-card-#{project.id}] [data-testid=demo-badge]",
                      text: /Démo/i, wait: SERVER_WAIT
    end
    screenshot("893-accueil-les-deux-projets")
  end

  test "le projet de formation montre six outils, aucun vide" do
    sign_in_as @user
    training = @projects.find { |p| p.kind == "academy" }
    visit project_path(training, ancienne: 1)

    assert_selector "[data-testid=demo-badge]", text: /Démo/i, wait: SERVER_WAIT
    assert_text "Cursus Concepteur"
    screenshot("893-projet-formation")

    walk_tools(training)
  end

  test "le projet de design montre six outils, aucun vide" do
    sign_in_as @user
    design = @projects.find { |p| p.kind == "design" }
    visit project_path(design, ancienne: 1)

    assert_selector "[data-testid=demo-badge]", text: /Démo/i, wait: SERVER_WAIT
    assert_text "Jardin-forêt des Griants"
    screenshot("893-projet-design")

    walk_tools(design)
  end

  private

  # L'oracle qui compte vraiment : chaque outil s'ouvre, répond, et montre
  # quelque chose. Un écran vide en pleine présentation est le seul défaut que
  # cette issue ne peut pas se permettre.
  def walk_tools(project)
    project.tools.reload.each do |tool|
      root = tool.root_recording
      content = tool.kind == "campfire" ? root.recordable.lines.count : root.children.count
      assert_operator content, :>, 0, "#{project.name} / #{tool.kind} : rien à montrer"

      path = EverythingHelper::DEEP_LINKED_TYPES[root.recordable_type]
      next if path.nil?
      visit public_send(path, root)
      assert_no_text "Nous sommes désolés", wait: SERVER_WAIT
      screenshot("893-#{project.kind}-#{tool.kind}")
    end
  end
end
