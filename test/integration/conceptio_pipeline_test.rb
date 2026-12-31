require "test_helper"

# Scission Demandes / Projets de la lentille Conceptio. Ce que ce banc prouve :
# la coupure passe par la phase (Réception/Offre = demande, le reste = projet),
# une phase vide compte comme Réception, l'âge se lit de `design_received_on`
# quand la saisie existe (created_at ment pour les imports), la pastille devis
# reflète le DERNIER devis, et les gestes de triage (prochaine étape, passage
# de phase) reviennent à la liste des demandes — pas à la fiche.
class ConceptioPipelineTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @pending_request = Project.create!(hub: @hub, name: "Demande Genappe", kind: "design", creator: @user, access: "all_access")
    @offer = Project.create!(hub: @hub, name: "Offre Chiny", kind: "design", creator: @user, access: "all_access",
                             design_phase: "offer")
    @project = Project.create!(hub: @hub, name: "Chantier Barsy", kind: "design", creator: @user, access: "all_access",
                               design_phase: "pre_design")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "les demandes et les projets vivent sur deux écrans, coupés par la phase" do
    get conceptio_requests_path
    assert_response :success
    assert_select "[data-testid=request-name]", text: "Demande Genappe"
    assert_select "[data-testid=request-name]", text: "Offre Chiny"
    assert_select "[data-testid=request-name]", text: "Chantier Barsy", count: 0
    # Les deux sections du triage, et le commutateur avec ses compteurs.
    assert_select "[data-testid=requests-section-reception] [data-testid=request-row]", count: 1
    assert_select "[data-testid=requests-section-offer] [data-testid=request-row]", count: 1
    assert_select "[data-testid=conceptio-tab-requests] span", text: "2"
    assert_select "[data-testid=conceptio-tab-projects] span", text: "1"

    get conceptio_designs_path
    assert_response :success
    assert_select "[data-testid=design-row-link]", text: "Chantier Barsy"
    assert_select "[data-testid=design-row-link]", text: "Demande Genappe", count: 0
    assert_select "[data-testid=phase-rail]", count: 1
  end

  test "une phase vide compte comme Réception — les imports legacy en portent" do
    @pending_request.update_column(:design_phase, nil)
    get conceptio_requests_path
    assert_select "[data-testid=requests-section-reception] [data-testid=request-row]", count: 1
  end

  test "l'âge se lit de design_received_on quand la saisie existe" do
    @pending_request.update!(design_received_on: 100.days.ago.to_date)
    get conceptio_requests_path
    assert_select "[data-testid=request-age]", text: /100 j/
  end

  test "la pastille devis dit le statut du dernier devis" do
    recording = Recording.compose!(bucket: @offer, creator: @user, recordable: Quote.new(vat_rate: "21"), title: "Devis Chiny")
    recording.recordable.send!(on: Date.new(2026, 8, 10))
    get conceptio_requests_path
    assert_select "[data-testid=request-quote]", text: /Devis envoyé le/
    assert_select "[data-testid=request-quote]", text: /Aucun devis/ # la demande sans devis
  end

  test "la prochaine étape s'écrit depuis le triage et y revient" do
    patch project_design_path(@pending_request, return_to: "requests"),
          params: { project: { design_next_step: "Julie rappelle pour caler la visite" } }
    assert_redirected_to conceptio_requests_path
    assert_equal "Julie rappelle pour caler la visite", @pending_request.reload.design_next_step

    follow_redirect!
    assert_select "[data-testid=next-step-input][value=?]", "Julie rappelle pour caler la visite"
  end

  test "le passage de phase depuis le triage revient au triage" do
    assert_difference -> { PhaseTransition.count }, 1 do
      post project_phase_transitions_path(@pending_request, return_to: "requests"),
           params: { phase_transition: { to_phase: "offer" } }
    end
    assert_redirected_to conceptio_requests_path
    assert_equal "offer", @pending_request.reload.design_phase
  end

  test "un return_to inconnu retombe sur la page de l'outil — jamais une URL libre" do
    patch project_design_path(@pending_request, return_to: "https://evil.example"),
          params: { project: { design_next_step: "x" } }
    assert_redirected_to project_conception_path(@pending_request)
  end

  test "l'écran Projets porte les stats de palette et la prochaine étape" do
    @project.update!(design_next_step: "Valider la palette avec Wendy")
    get conceptio_designs_path
    assert_select "[data-testid=row-plants]", text: "0"
    assert_select "[data-testid=next-step-input][value=?]", "Valider la palette avec Wendy"
    # Rien de prévu : la ligne se tait plutôt que d'afficher « 0 prévu ».
    assert_select "[data-testid=row-planned]", count: 0
  end

  # Issue #1058 — sur Beauvechain la ligne lisait « Plants au total : 0 » avec
  # 479 plants commandés dans la palette. Les deux nombres se lisent désormais
  # l'un sous l'autre : l'intention (saisie) et la composition (dérivée du plan).
  test "la ligne annonce le prévu de la palette sous les plants composés" do
    [ 3, 5 ].each_with_index do |planned, i|
      Recording.compose!(bucket: @project, creator: @user, title: "Specimen #{i}",
                         recordable: PaletteItem.new(name: "Ribes nigrum #{i}", strata: "shrub", quantity: planned))
    end

    get conceptio_designs_path
    # Deux testids, deux notions : le composé reste à 0 (rien n'est posé sur un
    # plan), le prévu vaut 3 + 5. Un seul nombre ne prouverait rien.
    assert_select "[data-testid=row-plants]", text: "0"
    assert_select "[data-testid=row-planned]", text: "8 prévus"
  end
end
