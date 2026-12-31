require "test_helper"

# Weekly Academy 2026-12-16 (point 13) : le formulaire public d'inscription
# envoie ses visites au Plausible de semisto.org (même site que la page de
# l'activité), et la page de remerciement l'objectif « Inscription » de SA
# session. Hors production, rien ne part.
class PublicRegistrationPlausibleTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @activity = Project.create!(hub: @hub, name: "Focus mars", kind: "academy",
      registration_mode: "open", academy_status: "planned", creator: @user)
    @list_rec = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @token = @list_rec.recordable.ensure_registration_token!
  end

  teardown { Plausible.tracking = nil }

  test "hors production, aucun script de statistiques" do
    get public_registration_path(@token)
    assert_response :success
    assert_no_match "stats.semisto.org", response.body
  end

  test "le formulaire est suivi, sous le site semisto.org" do
    Plausible.tracking = true
    get public_registration_path(@token)
    assert_select %(script[data-domain="semisto.org"][src="https://stats.semisto.org/js/script.js"])
    assert_no_match %("Inscription"), response.body, "the goal is sent by the thank-you page only"
  end

  test "la page de remerciement envoie l'objectif Inscription de la session" do
    Plausible.tracking = true
    get public_registration_confirmation_path(@token)
    assert_response :success
    assert_match %(window.plausible("Inscription", { props: { session: "#{@token}" } })), response.body
  end
end
