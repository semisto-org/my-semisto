require "application_system_test_case"

# Epic #1014, Phase 2 (ISC-846) — l'analyse au navigateur, dans le shell PROJECTO.
#
# Ce que ce banc éprouve et qu'aucun test d'intégration ne dit : la page rend
# vraiment dans le shell du projet (barre permanente, fil « Projet › Conception »,
# barre du bas), et ses cinq onglets se parcourent sans changer d'Accueil. C'était
# tout le grief de l'epic — un designer qui passait de l'équipe du projet à
# l'analyse de son terrain changeait de shell.
#
# Le décor est SANS grant `conceptio` à dessein : la garde est l'appartenance au
# projet (ISC-844), et un grant laissé là masquerait une porte restée dans la
# lentille.
class ConceptionAnalysisSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.where(user: @user, hub: @hub, interface: "conceptio").destroy_all
    @design = Project.create!(hub: @hub, name: "Jardin-forêt de Bioul", kind: "design",
                              creator: @user, access: "invite_only")
    @design.project_memberships.find_or_create_by!(user: @user)
    @design.install_tool!(kind: "plan", creator: @user)

    # De quoi que les deux derniers onglets aient quelque chose à montrer : un
    # registre vide rend le même écran creux et ne dirait rien de la page.
    Recording.compose!(bucket: @design, creator: @user,
                       recordable: ObservationNote.new(body: "Sol tassé le long du chemin d'accès.",
                                                       captured_at: Time.current,
                                                       latitude: 50.3281, longitude: 4.8801),
                       title: "Sol tassé le long du chemin d'accès.")
    Recording.compose!(bucket: @design, creator: @user,
                       recordable: SoilSample.new(location_label: "Haut du pré", depth_cm: 30,
                                                  lab_status: "pending", pollutant_flag: false),
                       title: "Haut du pré · 30 cm")
  end

  test "l'analyse s'ouvre dans le shell Projecto et ses cinq onglets se parcourent" do
    sign_in_as @user
    visit project_analysis_path(@design)

    # Le shell du PROJET : la barre permanente et le fil qui remonte au projet
    # puis à la page de l'outil « Conception » (#1050, ISC-925).
    assert_selector "[data-testid=perma-toolbar]"
    assert_selector "[data-testid=perma-crumbs] a", text: "Jardin-forêt de Bioul"
    assert_selector "[data-testid=analysis-tabs]"
    assert_selector "[data-testid=analysis-section-climate]"

    screenshot_fullpage("conception-analyse-site")

    # Les cinq onglets se parcourent sans quitter le shell. Chaque étape attend
    # un repère PROPRE à l'onglet visé : `analysis-tab-x` est rendu par les cinq
    # pages, l'attendre ne prouverait rien et rendrait la capture suivante
    # identique à la précédente (mesuré — deux PNG au même octet près).
    { "methodology" => "methodology-steps",
      "interview" => "interview-notes",
      "observations" => "observation-list",
      "soil" => "soil-list" }.each do |onglet, repere|
      js_click("[data-testid=analysis-tab-#{onglet}]")
      assert_selector "[data-testid=#{repere}]"
      assert_selector "[data-testid=perma-toolbar]"
    end

    screenshot_fullpage("conception-analyse-sol")
  end
end
