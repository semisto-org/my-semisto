require "application_system_test_case"

# v2, « Obtenir un lien Google Meet » sur la page React d'une réunion
# (`/app/meetings/:id`), d'après la v1 (ISC-821, `meeting_link_test.rb`) : le
# bouton est offert à quiconque voit l'événement, ici une participante qui
# n'organise pas ; le lien n'est jamais créé tout seul ; une fois Google passé,
# l'adresse rejoint le Lieu, « Rejoindre » prend la place du bouton et le focus.
# Sans Google branché, la raison se lit en toutes lettres. Ni débordement à
# 1280, 390 ou 320 px.
#
# Google est DOUBLÉ (`stub_singleton`), et les identifiants sont des valeurs
# jouets, comme au banc v1.
class MeetingLinkV2Test < ApplicationSystemTestCase
  MEET = "https://meet.google.com/abc-defg-hij".freeze
  IDENTIFIANTS = { "GOOGLE_MEET_CLIENT_ID" => "1234-abc.apps.googleusercontent.com",
                   "GOOGLE_MEET_CLIENT_SECRET" => "GOCSPX-secret-de-test",
                   "GOOGLE_MEET_REFRESH_TOKEN" => "1//04-jeton-de-test" }.freeze

  setup do
    @orga = users(:one)
    @moi = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Coordination de la forêt comestible", kind: "circle", creator: @orga, access: "all_access")
    [ @orga, @moi ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
    agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @rec = Recording.compose!(bucket: @projet, creator: @orga, parent: agenda, title: "Semisto Day d'automne",
                              recordable: ScheduleEntry.new(starts_at: 2.days.from_now.change(hour: 9), ends_at: 2.days.from_now.change(hour: 11),
                                                            location: "Les 4 Sources, grande salle"))
    @rec.recordable.designate_organizers!([ @orga.id ])
    @rec.recordable.designate_participants!([ @orga.id, @moi.id ])
  end

  teardown do
    @identifiants_avant&.each { |cle, valeur| valeur.nil? ? ENV.delete(cle) : ENV[cle] = valeur }
  end

  def poser_les_identifiants!
    @identifiants_avant = IDENTIFIANTS.keys.index_with { |cle| ENV[cle] }
    IDENTIFIANTS.each { |cle, valeur| ENV[cle] = valeur }
  end

  def bascule_sur_le_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "une participante obtient le lien d'un clic ; « Rejoindre » prend sa place et le focus" do
    poser_les_identifiants!
    sign_in_as @moi
    bascule_sur_le_hub!
    visit "/app/meetings/#{@rec.id}"
    assert_selector "[data-testid=meeting-link-create]", text: "Obtenir un lien Google Meet", wait: ATTENTE_SERVEUR
    assert_nil @rec.recordable.reload.meeting_url, "jamais de lien sans le clic"

    stub_singleton(GoogleMeet, :creer_espace!, -> { MEET }) do
      js_click("[data-testid=meeting-link-create]")
      assert_selector "a[href='#{MEET}']", text: "Rejoindre", wait: ATTENTE_SERVEUR
    end
    assert_equal MEET, @rec.recordable.reload.meeting_url
    assert_includes @rec.recordable.location, "Les 4 Sources, grande salle"
    assert_no_selector "[data-testid=meeting-link-create]"
    assert page.evaluate_script("document.activeElement?.getAttribute('href') === #{MEET.to_json}"), "« Rejoindre » n'a pas pris le focus"
  end

  test "sans Google branché, la raison se lit ; pas de débordement à 1280, 390 et 320 px" do
    @identifiants_avant = IDENTIFIANTS.keys.index_with { |cle| ENV[cle] }
    IDENTIFIANTS.each_key { |cle| ENV.delete(cle) }
    sign_in_as @moi
    bascule_sur_le_hub!
    [ 1280, 390, 320 ].each do |largeur|
      en_mobile(largeur: largeur, hauteur: 900) do
        visit "/app/meetings/#{@rec.id}"
        assert_selector "[data-testid=meeting-link-unavailable]", text: "Visio Google pas encore branchée", wait: ATTENTE_SERVEUR
        assert_no_selector "[data-testid=meeting-link-create]"
        assert_not deborde?, "la page déborde à #{largeur} px"
        screenshot_fullpage "reunion-visio-indisponible-#{largeur}"
      end
    end
  end
end
