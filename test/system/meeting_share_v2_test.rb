require "application_system_test_case"

# v2, partager une réunion sur la page React (`/app/meetings/:id`), d'après la
# v1 (`public_links/_control` sur un événement, `_details` et
# `_meet_presence`) :
# - le compte rendu d'une réunion terminée s'offre en lien public : on
#   l'obtient, l'adresse se lit dans un champ, s'ouvre sans compte, puis se
#   désactive (l'adresse ne mène plus au compte rendu) et se réactive ;
# - pendant le créneau d'une réunion Google Meet, « Copier le lien » et
#   « N en ligne » sont à côté de « Rejoindre ».
# Ni débordement à 1280, 390 ou 320 px. Google est DOUBLÉ (`stub_singleton`).
class MeetingShareV2Test < ApplicationSystemTestCase
  MEET = "https://meet.google.com/abc-defg-hij".freeze

  setup do
    @organizer = users(:one)
    @me = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination de la forêt comestible", kind: "circle", creator: @organizer, access: "invite_only")
    [ @organizer, @me ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @agenda = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    @type = @hub.meeting_types.create!(name: "Réunion d'équipe")
  end

  def meeting(title, start, finish, **attrs)
    rec = Recording.compose!(bucket: @project, creator: @organizer, parent: @agenda, title: title,
                             recordable: ScheduleEntry.new(starts_at: start, ends_at: finish, meeting_type: @type, **attrs))
    rec.recordable.designate_organizers!([ @organizer.id ])
    rec.recordable.designate_participants!([ @organizer.id, @me.id ])
    rec
  end

  def switched_to_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, ignore_query: true, wait: SERVER_WAIT
  end

  def overflows? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "le lien public du compte rendu : l'obtenir, le lire sans compte, le désactiver et le réactiver" do
    day = 2.days.ago
    rec = meeting("Réunion d'équipe : novembre", day.change(hour: 9), day.change(hour: 11))
    rec.recordable.update!(minutes: "<div>Décisions : on garde l'enveloppe.</div>",
                           meeting_started_at: day.change(hour: 9), meeting_ended_at: day.change(hour: 11))
    sign_in_as @me
    switched_to_hub!
    visit "/app/meetings/#{rec.id}"
    assert_selector "[data-testid=minutes-public-link]", text: "Lien public du compte rendu", wait: SERVER_WAIT
    assert_nil rec.reload.public_link, "jamais de lien sans le clic"

    js_click("[data-testid=minutes-link-create]")
    assert_selector "[data-testid=minutes-link-status]", text: "Actif", wait: SERVER_WAIT
    token = rec.reload.public_link.token
    assert_equal "#{page.evaluate_script('window.location.origin')}/public/#{token}", find("[data-testid=minutes-link-url]").value
    assert page.evaluate_script("document.activeElement?.dataset.testid === 'minutes-link-copy'"), "« Copier le lien » n'a pas pris le focus"

    js_click("[data-testid=minutes-link-toggle]", text: "Désactiver le lien")
    assert_selector "[data-testid=minutes-link-status]", text: "Désactivé", wait: SERVER_WAIT
    assert_not rec.reload.public_link.active
    assert page.evaluate_script("document.activeElement?.dataset.testid === 'minutes-link-toggle'"), "le focus n'a pas suivi le bouton"
    js_click("[data-testid=minutes-link-toggle]", text: "Réactiver le lien")
    assert_selector "[data-testid=minutes-link-status]", text: "Actif", wait: SERVER_WAIT

    [ 1280, 390, 320 ].each do |width|
      on_mobile(largeur: width, hauteur: 900) do
        visit "/app/meetings/#{rec.id}"
        assert_selector "[data-testid=minutes-link-url]", wait: SERVER_WAIT
        assert_not overflows?, "la page déborde à #{width} px"
        screenshot_fullpage "reunion-lien-public-#{width}"
      end
    end

    visit "/public/#{token}"
    assert_text "Décisions : on garde l'enveloppe.", wait: SERVER_WAIT
  end

  test "pendant le créneau : « Copier le lien » et « N en ligne » à côté de « Rejoindre »" do
    rec = meeting("Réunion d'équipe : décembre", 10.minutes.ago, 50.minutes.from_now, location: "Salle du verger · #{MEET}")
    sign_in_as @me
    switched_to_hub!
    stub_singleton(GoogleMeet::Config, :available?, -> { true }) do
      stub_singleton(GoogleMeet, :attendees, ->(url) { url == MEET ? 3 : nil }) do
        [ 1280, 390, 320 ].each do |width|
          on_mobile(largeur: width, hauteur: 900) do
            visit "/app/meetings/#{rec.id}"
            assert_selector "a[href='#{MEET}']", text: "Rejoindre", wait: SERVER_WAIT
            assert_selector "[data-testid=meeting-copy-join]", text: "Copier le lien"
            assert_selector "[data-testid=meet-presence-count]", text: "3 en ligne", wait: SERVER_WAIT
            assert_not overflows?, "la page déborde à #{width} px"
            screenshot_fullpage "reunion-en-ligne-#{width}"
          end
        end
      end
    end
  end
end
