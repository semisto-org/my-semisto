require "application_system_test_case"

# Home — tableau de bord d'organisation (direction design Basecamp, docs/design-direction-basecamp.md).
# Peuple un hub réaliste (projets par pôle, membres, outils, favori, activité) puis capture
# desktop + mobile pour la PR. Vérifie l'épicentre : salutation + phrase d'état + cartes projet.
class HomeDashboardTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    # Hub choisi par défaut par la Tenancy (robuste quel que soit l'ordre des fixtures).
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @hub.ensure_default_poles!

    design = @hub.poles.find_by(canonical_key: "design_lab")
    academy = @hub.poles.find_by(canonical_key: "academy")
    nursery = @hub.poles.find_by(canonical_key: "nursery")
    in_situ = @hub.poles.find_by(canonical_key: "in_situ")

    specs = [
      { name: "Jardin-forêt école", kind: "design", pole: design,
        description: "Conception et plantation du jardin-forêt pédagogique aux 4 Sources.", tools: %w[message_board todoset] },
      { name: "Formation sol vivant 2026", kind: "circle", pole: academy,
        description: "Cursus de printemps : théorie et ateliers autour du sol vivant.", tools: %w[message_board card_table] },
      { name: "Pépinière — semis de printemps", kind: "design", pole: nursery,
        description: "Multiplication des espèces comestibles et suivi des semis.", tools: %w[todoset] },
      { name: "Chantier haie d'Yvoir", kind: "circle", pole: in_situ,
        description: "Plantation d'une haie comestible de 120 m avec les bénévoles.", tools: %w[message_board] }
    ]

    @projects = specs.map do |s|
      proj = Project.create!(hub: @hub, name: s[:name], kind: s[:kind], creator: @user,
                             pole: s[:pole], description: s[:description])
      proj.project_memberships.create!(user: @user)
      proj.project_memberships.create!(user: users(:two))
      s[:tools].each { |k| proj.install_tool!(kind: k, name: nil, creator: @user) }
      proj
    end

    # Un favori épinglé en tête du Home.
    @projects.first.project_memberships.find_by!(user: @user).update!(starred: true)

    # Activité récente réaliste (acteurs alternés, horodatage échelonné).
    boards = @projects.select { |p| p.tools.exists?(kind: "message_board") }
    boards.each_with_index do |proj, i|
      target = proj.tools.find_by(kind: "message_board").root_recording.recordable
      Event.create!(actor: (i.even? ? @user : users(:two)), bucket: proj,
                    target: target, action: "updated", created_at: (i + 1).hours.ago)
    end
  end

  test "the home dashboard renders the epicenter and captures responsive screenshots" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    assert_selector "h1", wait: ATTENTE_SERVEUR
    greetings = [ I18n.t("ui.bonjour"), I18n.t("ui.bon_apres_midi"), I18n.t("ui.bonsoir") ]
    assert_match(/#{greetings.map { |g| Regexp.escape(g) }.join("|")}/, find("h1").text)
    assert_text "Jardin-forêt école"
    assert_text(/#{Regexp.escape(I18n.t("ui.favoris"))}/i) # libellé de section rendu en capitales (CSS)
    assert_text "Formation sol vivant 2026"

    screenshot_responsive("home-basecamp")
  end
end
