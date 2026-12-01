require "application_system_test_case"

# #1110 (ISC-1020/1023) — LES DEUX CAS RÉELS, dans un vrai navigateur.
#
#   ERIC — la réunion du 2026-09-04 avait deux invités et UN présent réel (un
#   seul portable ouvert sur la table). Le sélecteur ne proposait qu'un nom.
#
#   CORALIE — elle est dans le TITRE de la réunion et n'a pas de compte
#   Terranova. On la crée depuis le sélecteur, sans quitter l'écran ni le
#   recharger : le témoin posé dans la page doit SURVIVRE au geste.
#
# Sert aussi de banc de captures pour la PR.
class MeetingVoiceContactTest < ApplicationSystemTestCase
  setup do
    @michael = users(:one)
    @eric = users(:two)
    @hub = hubs(:wallonie)
    @michael.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @michael, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @michael).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @michael, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9),
                                                                  ends_at: 2.days.ago.change(hour: 11)),
                                    title: "Visio avec Coralie Haddadi")
    @entry = @recording.recordable
    @entry.designate_participants!([ @michael.id, @eric.id ])
    @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9),
                   meeting_ended_at: 2.days.ago.change(hour: 11))
    @transcript = MeetingTranscript.deposer_json!(entry: @entry, by: @michael, contenu: TRANSCRIPT)
    @transcript.update!(source: "server")
    # La configuration EXACTE du relevé de production : un seul présent réel.
    @entry.meeting_presences.create!(user: @michael, last_seen_at: Time.current, attended_at: Time.current)
  end

  TRANSCRIPT = [
    { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud — tu nous refais le point sur le devis ?" },
    { "speaker" => "speaker_1", "text" => "Le goutte-à-goutte des trois planches revient à 2 400 € posé." },
    { "speaker" => "speaker_2", "text" => "De mon côté, la pépinière a sorti les mille porte-greffes." }
  ].freeze

  def ouvrir_attribution
    sign_in_as @michael
    visit voices_schedule_entry_transcript_path(@recording)
    assert_selector "[data-testid=transcript-voice-row]", count: 3, wait: ATTENTE_SERVEUR
  end

  test "le sélecteur propose Eric alors qu'un seul portable était ouvert (le cas Eric)" do
    ouvrir_attribution

    valeurs = all("[data-testid=transcript-voice-select]").first.all("option").map(&:value)
    assert_includes valeurs, "user:#{@eric.id}", "Eric était invité et dans la pièce"
    assert_includes valeurs, "user:#{@michael.id}"
    screenshot_fullpage("reunions-1110-selecteur-candidats")
  end

  test "on crée Coralie depuis le sélecteur et la voix prend son nom, SANS rechargement" do
    ouvrir_attribution
    wait_for_stimulus("voice-contact")

    # Le témoin : s'il survit, la page n'a pas été rechargée.
    page.execute_script("window.__tnTemoin = 'vivant'")

    voix = @transcript.speakers.third
    bloc = find("[data-testid=transcript-voice-row][data-voice-label=speaker_2]")
    # `js_fill` / `js_click` et non `set` / `click` : le banc documente qu'un
    # geste headless se perd par intermittence sous charge.
    js_fill "contact_full_name_#{voix.id}", "Coralie Haddadi"
    js_click "[data-testid=transcript-voice-row][data-voice-label=speaker_2] " \
             "[data-testid=transcript-contact-submit]"

    assert_eventually(true) { @hub.contacts.people.exists?(first_name: "Coralie") }
    contact = @hub.contacts.people.find_by(first_name: "Coralie")
    assert_eventually(contact.id) { voix.reload.contact_id }

    # Le témoin : mesuré au DOM, pas au flash — s'il survit, la page n'a pas été
    # rechargée entre le geste et son effet.
    assert_equal "vivant", page.evaluate_script("window.__tnTemoin"),
      "créer un contact ne doit pas recharger l'écran d'attribution"
    assert_eventually("contact:#{contact.id}") { bloc.find("[data-testid=transcript-voice-select]").value }
    screenshot_fullpage("reunions-1110-contact-cree")

    # La voix créée est proposable aux AUTRES voix, sans redemander le nom.
    autre = find("[data-testid=transcript-voice-row][data-voice-label=speaker_0]")
    assert_includes autre.all("[data-testid=transcript-voice-select] option").map(&:value),
                    "contact:#{contact.id}"
  end
end
