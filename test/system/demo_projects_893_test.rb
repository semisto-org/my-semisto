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
    @projets = Demo::Seeder.new(hub: @hub, user: @user).call.projects
    Current.reset
  end

  def capture_ecran(nom)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.save_screenshot(dir.join("#{nom}.png").to_s)
  end

  test "les deux projets s'annoncent comme démonstration sur l'accueil" do
    sign_in_as @user
    visit projects_path(ancienne: 1)

    @projets.each do |projet|
      assert_selector "[data-testid=project-card-#{projet.id}] [data-testid=demo-badge]",
                      text: /Démo/i, wait: ATTENTE_SERVEUR
    end
    capture_ecran("893-accueil-les-deux-projets")
  end

  test "le projet de formation montre six outils, aucun vide" do
    sign_in_as @user
    formation = @projets.find { |p| p.kind == "academy" }
    visit project_path(formation, ancienne: 1)

    assert_selector "[data-testid=demo-badge]", text: /Démo/i, wait: ATTENTE_SERVEUR
    assert_text "Cursus Concepteur"
    capture_ecran("893-projet-formation")

    parcourir_les_outils(formation)
  end

  test "le projet de design montre six outils, aucun vide" do
    sign_in_as @user
    design = @projets.find { |p| p.kind == "design" }
    visit project_path(design, ancienne: 1)

    assert_selector "[data-testid=demo-badge]", text: /Démo/i, wait: ATTENTE_SERVEUR
    assert_text "Jardin-forêt des Griants"
    capture_ecran("893-projet-design")

    parcourir_les_outils(design)
  end

  private

  # L'oracle qui compte vraiment : chaque outil s'ouvre, répond, et montre
  # quelque chose. Un écran vide en pleine présentation est le seul défaut que
  # cette issue ne peut pas se permettre.
  def parcourir_les_outils(projet)
    projet.tools.reload.each do |outil|
      racine = outil.root_recording
      contenu = outil.kind == "campfire" ? racine.recordable.lines.count : racine.children.count
      assert_operator contenu, :>, 0, "#{projet.name} / #{outil.kind} : rien à montrer"

      chemin = EverythingHelper::DEEP_LINKED_TYPES[racine.recordable_type]
      next if chemin.nil?
      visit public_send(chemin, racine)
      assert_no_text "Nous sommes désolés", wait: ATTENTE_SERVEUR
      capture_ecran("893-#{projet.kind}-#{outil.kind}")
    end
  end
end
