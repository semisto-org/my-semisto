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
    @orga = users(:one)
    @moi = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Coordination de la forêt comestible", kind: "circle", creator: @orga, access: "invite_only")
    [ @orga, @moi ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
    @agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @type = @hub.meeting_types.create!(name: "Réunion d'équipe")
  end

  def reunion(titre, debut, fin, **attrs)
    rec = Recording.compose!(bucket: @projet, creator: @orga, parent: @agenda, title: titre,
                             recordable: ScheduleEntry.new(starts_at: debut, ends_at: fin, meeting_type: @type, **attrs))
    rec.recordable.designate_organizers!([ @orga.id ])
    rec.recordable.designate_participants!([ @orga.id, @moi.id ])
    rec
  end

  def bascule_sur_le_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "le lien public du compte rendu : l'obtenir, le lire sans compte, le désactiver et le réactiver" do
    jour = 2.days.ago
    rec = reunion("Réunion d'équipe : novembre", jour.change(hour: 9), jour.change(hour: 11))
    rec.recordable.update!(minutes: "<div>Décisions : on garde l'enveloppe.</div>",
                           meeting_started_at: jour.change(hour: 9), meeting_ended_at: jour.change(hour: 11))
    sign_in_as @moi
    bascule_sur_le_hub!
    visit "/app/meetings/#{rec.id}"
    assert_selector "[data-testid=minutes-public-link]", text: "Lien public du compte rendu", wait: ATTENTE_SERVEUR
    assert_nil rec.reload.public_link, "jamais de lien sans le clic"

    js_click("[data-testid=minutes-link-create]")
    assert_selector "[data-testid=minutes-link-status]", text: "Actif", wait: ATTENTE_SERVEUR
    jeton = rec.reload.public_link.token
    assert_equal "#{page.evaluate_script('window.location.origin')}/public/#{jeton}", find("[data-testid=minutes-link-url]").value
    assert page.evaluate_script("document.activeElement?.dataset.testid === 'minutes-link-copy'"), "« Copier le lien » n'a pas pris le focus"

    js_click("[data-testid=minutes-link-toggle]", text: "Désactiver le lien")
    assert_selector "[data-testid=minutes-link-status]", text: "Désactivé", wait: ATTENTE_SERVEUR
    assert_not rec.reload.public_link.active
    assert page.evaluate_script("document.activeElement?.dataset.testid === 'minutes-link-toggle'"), "le focus n'a pas suivi le bouton"
    js_click("[data-testid=minutes-link-toggle]", text: "Réactiver le lien")
    assert_selector "[data-testid=minutes-link-status]", text: "Actif", wait: ATTENTE_SERVEUR

    [ 1280, 390, 320 ].each do |largeur|
      en_mobile(largeur: largeur, hauteur: 900) do
        visit "/app/meetings/#{rec.id}"
        assert_selector "[data-testid=minutes-link-url]", wait: ATTENTE_SERVEUR
        assert_not deborde?, "la page déborde à #{largeur} px"
        screenshot_fullpage "reunion-lien-public-#{largeur}"
      end
    end

    visit "/public/#{jeton}"
    assert_text "Décisions : on garde l'enveloppe.", wait: ATTENTE_SERVEUR
  end

  test "pendant le créneau : « Copier le lien » et « N en ligne » à côté de « Rejoindre »" do
    rec = reunion("Réunion d'équipe : décembre", 10.minutes.ago, 50.minutes.from_now, location: "Salle du verger · #{MEET}")
    sign_in_as @moi
    bascule_sur_le_hub!
    stub_singleton(GoogleMeet::Config, :available?, -> { true }) do
      stub_singleton(GoogleMeet, :presents, ->(url) { url == MEET ? 3 : nil }) do
        [ 1280, 390, 320 ].each do |largeur|
          en_mobile(largeur: largeur, hauteur: 900) do
            visit "/app/meetings/#{rec.id}"
            assert_selector "a[href='#{MEET}']", text: "Rejoindre", wait: ATTENTE_SERVEUR
            assert_selector "[data-testid=meeting-copy-join]", text: "Copier le lien"
            assert_selector "[data-testid=meet-presence-count]", text: "3 en ligne", wait: ATTENTE_SERVEUR
            assert_not deborde?, "la page déborde à #{largeur} px"
            screenshot_fullpage "reunion-en-ligne-#{largeur}"
          end
        end
      end
    end
  end
end
