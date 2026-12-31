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
  CREDENTIALS = { "GOOGLE_MEET_CLIENT_ID" => "1234-abc.apps.googleusercontent.com",
                   "GOOGLE_MEET_CLIENT_SECRET" => "GOCSPX-secret-de-test",
                   "GOOGLE_MEET_REFRESH_TOKEN" => "1//04-jeton-de-test" }.freeze

  setup do
    @organizer = users(:one)
    @me = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination de la forêt comestible", kind: "circle", creator: @organizer, access: "all_access")
    [ @organizer, @me ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    agenda = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    @rec = Recording.compose!(bucket: @project, creator: @organizer, parent: agenda, title: "Semisto Day d'automne",
                              recordable: ScheduleEntry.new(starts_at: 2.days.from_now.change(hour: 9), ends_at: 2.days.from_now.change(hour: 11),
                                                            location: "Les 4 Sources, grande salle"))
    @rec.recordable.designate_organizers!([ @organizer.id ])
    @rec.recordable.designate_participants!([ @organizer.id, @me.id ])
  end

  teardown do
    @previous_credentials&.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  def set_credentials!
    @previous_credentials = CREDENTIALS.keys.index_with { |key| ENV[key] }
    CREDENTIALS.each { |key, value| ENV[key] = value }
  end

  def switched_to_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, ignore_query: true, wait: SERVER_WAIT
  end

  def overflows? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "une participante obtient le lien d'un clic ; « Rejoindre » prend sa place et le focus" do
    set_credentials!
    sign_in_as @me
    switched_to_hub!
    visit "/app/meetings/#{@rec.id}"
    assert_selector "[data-testid=meeting-link-create]", text: "Obtenir un lien Google Meet", wait: SERVER_WAIT
    assert_nil @rec.recordable.reload.meeting_url, "jamais de lien sans le clic"

    stub_singleton(GoogleMeet, :create_space!, -> { MEET }) do
      js_click("[data-testid=meeting-link-create]")
      assert_selector "a[href='#{MEET}']", text: "Rejoindre", wait: SERVER_WAIT
    end
    assert_equal MEET, @rec.recordable.reload.meeting_url
    assert_includes @rec.recordable.location, "Les 4 Sources, grande salle"
    assert_no_selector "[data-testid=meeting-link-create]"
    assert page.evaluate_script("document.activeElement?.getAttribute('href') === #{MEET.to_json}"), "« Rejoindre » n'a pas pris le focus"
  end

  test "sans Google branché, la raison se lit ; pas de débordement à 1280, 390 et 320 px" do
    @previous_credentials = CREDENTIALS.keys.index_with { |key| ENV[key] }
    CREDENTIALS.each_key { |key| ENV.delete(key) }
    sign_in_as @me
    switched_to_hub!
    [ 1280, 390, 320 ].each do |width|
      on_mobile(largeur: width, hauteur: 900) do
        visit "/app/meetings/#{@rec.id}"
        assert_selector "[data-testid=meeting-link-unavailable]", text: "Visio Google pas encore branchée", wait: SERVER_WAIT
        assert_no_selector "[data-testid=meeting-link-create]"
        assert_not overflows?, "la page déborde à #{width} px"
        screenshot_fullpage "reunion-visio-indisponible-#{width}"
      end
    end
  end
end
