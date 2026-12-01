require "test_helper"

# #1110 (ISC-1020→1024) — QUI PEUT RECEVOIR UNE VOIX, vu de l'ÉCRAN et de l'API.
#
# Les deux cas mesurés le 2026-09-04 sur « Visio avec Coralie Haddadi » :
#   • Eric, invité et présent dans la pièce, avait disparu du sélecteur ;
#   • Coralie, dans le titre de la réunion, n'y avait jamais été — elle n'a pas
#     de compte Terranova.
#
# Ce banc ne connaît pas la FORME de l'écran d'attribution (modale ou page,
# #1109) : il n'interroge que le sélecteur et ses options.
class TranscriptVoiceCandidatesWebTest < ActionDispatch::IntegrationTest
  setup do
    @michael = users(:one)
    @eric = users(:two)
    @hub = hubs(:wallonie)
    @ailleurs = hubs(:catalunya)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @michael)
    [ @michael, @eric ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @michael).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @michael, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11)),
      title: "Visio avec Coralie Haddadi")
    @entry = @recording.recordable
    @entry.designate_participants!([ @michael.id, @eric.id ])
    @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    @transcript = MeetingTranscript.deposer_json!(entry: @entry, by: @michael, contenu: [
      { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud." },
      { "speaker" => "speaker_1", "text" => "Le devis est arrivé." },
      { "speaker" => "speaker_2", "text" => "De mon côté, la pépinière suit." }
    ])
    @transcript.update!(source: "server")
    # La configuration EXACTE du relevé : un seul présent réel sur deux invités.
    @entry.meeting_presences.create!(user: @michael, last_seen_at: Time.current, attended_at: Time.current)
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def options_du_selecteur
    css_select("[data-testid=transcript-voice-select]").first.css("option").map { |o| o["value"] }.compact_blank
  end

  # ── ISC-1020 — le cas Eric, à l'écran ──────────────────────────────────────

  test "le sélecteur propose Michael ET Eric, alors qu'un seul portable était ouvert" do
    connecter(@michael)
    get voices_schedule_entry_transcript_path(@recording)

    assert_response :success
    valeurs = options_du_selecteur
    assert_includes valeurs, "user:#{@eric.id}", "Expected the options to include Eric"
    assert_includes valeurs, "user:#{@michael.id}"
  end

  test "les présents réels sont RANGÉS en tête, dans leur propre groupe" do
    connecter(@michael)
    get voices_schedule_entry_transcript_path(@recording)

    groupes = css_select("[data-testid=transcript-voice-select]").first.css("optgroup")
    assert_equal "Présents à la réunion", groupes.first["label"]
    assert_equal [ "user:#{@michael.id}" ], groupes.first.css("option").map { |o| o["value"] }
    assert_equal "Invités et organisateurs", groupes[1]["label"]
    assert_equal [ "user:#{@eric.id}" ], groupes[1].css("option").map { |o| o["value"] }
  end

  test "personne d'un autre hub n'entre dans le sélecteur, même invité de force" do
    etranger = User.create!(email_address: "barcelona@example.com", password: "password", full_name: "Jordi")
    @ailleurs.memberships.create!(user: etranger, role: "member")
    @entry.schedule_entry_participants.create!(user: etranger)

    connecter(@michael)
    get voices_schedule_entry_transcript_path(@recording)

    assert_not_includes options_du_selecteur, "user:#{etranger.id}"
  end

  # ── ISC-1023 — créer Coralie sans quitter l'écran ───────────────────────────

  test "créer une personne extérieure depuis une voix la crée, l'attribue, et rend de quoi la poser" do
    connecter(@michael)
    voix = @transcript.speakers.third

    assert_difference -> { @hub.contacts.people.count }, 1 do
      post contact_schedule_entry_transcript_path(@recording),
           params: { speaker_id: voix.id, full_name: "Coralie Haddadi" }
    end

    assert_response :success
    paye = response.parsed_body
    contact = @hub.contacts.people.find_by(first_name: "Coralie")
    assert_equal "contact:#{contact.id}", paye["option"]["value"]
    assert_equal "Coralie HADDADI", paye["option"]["label"] # #1176 (ISC-1104) — une option de picker est une surface d'interface
    assert_equal "speaker_2", paye["voice"]["label"]
    assert_equal "Coralie Haddadi", paye["voice"]["name"]
    assert_equal "1 voix sur 3 attribuée", paye["counter"]
    assert_equal contact.id, voix.reload.contact_id
  end

  test "sans nom, un refus rédigé — pas un contact vide" do
    connecter(@michael)

    assert_no_difference -> { Contact.count } do
      post contact_schedule_entry_transcript_path(@recording),
           params: { speaker_id: @transcript.speakers.third.id, full_name: "  " }
    end

    assert_response :unprocessable_content
    assert_equal "Il faut un nom pour ajouter une personne extérieure.", response.parsed_body["error"]
  end

  test "une voix d'un AUTRE transcript ne se fait pas attribuer un contact par cette porte" do
    connecter(@michael)

    post contact_schedule_entry_transcript_path(@recording),
         params: { speaker_id: 999_999, full_name: "Coralie Haddadi" }

    assert_response :not_found
  end

  test "un lecteur d'un autre hub ne voit ni l'écran ni la porte de création" do
    etranger = User.create!(email_address: "barcelona@example.com", password: "password", full_name: "Jordi")
    @ailleurs.memberships.create!(user: etranger, role: "member")
    sign_in_as etranger
    post switch_hub_path(@ailleurs)

    get voices_schedule_entry_transcript_path(@recording)
    assert_response :not_found

    post contact_schedule_entry_transcript_path(@recording),
         params: { speaker_id: @transcript.speakers.third.id, full_name: "Coralie Haddadi" }
    assert_response :not_found
  end

  # ── ISC-1021/1022 — la personne extérieure, une fois posée ─────────────────

  test "une fois Coralie posée, elle est proposable pour les autres voix, et son nom est là" do
    coralie = @hub.contacts.create!(kind: "person", first_name: "Coralie", last_name: "Haddadi")
    @transcript.speakers.third.attribuer!("contact:#{coralie.id}")

    connecter(@michael)
    get voices_schedule_entry_transcript_path(@recording)

    assert_includes options_du_selecteur, "contact:#{coralie.id}"
    assert_select "[data-testid=transcript-voice-select] optgroup[label=?]", "Personnes extérieures"
  end

  # ── ISC-1024 — le badge « reconnue » ne se pose jamais sur un contact ──────

  test "l'écran n'affiche pas le badge « reconnue » sur une voix attribuée à un contact" do
    coralie = @hub.contacts.create!(kind: "person", first_name: "Coralie", last_name: "Haddadi")
    voix = @transcript.speakers.third
    voix.update!(embedding: [ 1.0, 0.2 ], recognized: true, similarity: 0.93)
    voix.attribuer!("contact:#{coralie.id}")

    connecter(@michael)
    get voices_schedule_entry_transcript_path(@recording)

    assert_select "[data-testid=transcript-voice-recognized]", 0
  end

  # ── L'API, même porte ──────────────────────────────────────────────────────

  test "l'API attribue une voix à un contact, et le sert avec son nom" do
    coralie = @hub.contacts.create!(kind: "person", first_name: "Coralie", last_name: "Haddadi")
    jeton = { "Authorization" => "Bearer #{ApiToken.create!(user: @michael, hub: @hub, name: "cli").raw_token}" }
    voix = @transcript.speakers.third

    patch "/api/v1/recordings/#{@recording.id}/transcript/voices",
          params: { voices: { voix.id.to_s => "contact:#{coralie.id}" } }, headers: jeton, as: :json

    assert_response :success
    servie = response.parsed_body.dig("transcript", "speakers").last
    assert_equal coralie.id, servie["contact_id"]
    assert_nil servie["user_id"]
    assert_equal "Coralie Haddadi", servie["display_name"]
    assert servie["attributed"]
    assert_equal "Coralie Haddadi", response.parsed_body.dig("transcript", "lines").third["speaker_name"]
  end

  test "l'API refuse un contact d'un autre hub en 422 NOMMÉ" do
    intruse = @ailleurs.contacts.create!(kind: "person", first_name: "Carina")
    jeton = { "Authorization" => "Bearer #{ApiToken.create!(user: @michael, hub: @hub, name: "cli").raw_token}" }

    patch "/api/v1/recordings/#{@recording.id}/transcript/voices",
          params: { voices: { @transcript.speakers.third.id.to_s => "contact:#{intruse.id}" } },
          headers: jeton, as: :json

    assert_response :unprocessable_content
    assert_equal "not_a_participant", response.parsed_body.dig("error", "code")
    assert_nil @transcript.speakers.third.reload.contact_id
  end

  test "l'API accepte encore un user_id nu — la forme d'avant n'est pas cassée" do
    jeton = { "Authorization" => "Bearer #{ApiToken.create!(user: @michael, hub: @hub, name: "cli").raw_token}" }

    patch "/api/v1/recordings/#{@recording.id}/transcript/voices",
          params: { voices: { @transcript.speakers.first.id.to_s => @eric.id } }, headers: jeton, as: :json

    assert_response :success
    assert_equal @eric.id, @transcript.speakers.first.reload.user_id
  end
end
