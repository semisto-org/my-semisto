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

  # ── ISC-1023 — créer Coralie sans quitter l'écran ───────────────────────────

  test "créer une personne extérieure depuis une voix la crée, l'attribue, et rend de quoi la poser" do
    connecter(@michael)
    voice = @transcript.speakers.third

    assert_difference -> { @hub.contacts.people.count }, 1 do
      post contact_schedule_entry_transcript_path(@recording),
           params: { speaker_id: voice.id, full_name: "Coralie Haddadi" }
    end

    assert_response :success
    paid = response.parsed_body
    contact = @hub.contacts.people.find_by(first_name: "Coralie")
    assert_equal "contact:#{contact.id}", paid["option"]["value"]
    assert_equal "Coralie HADDADI", paid["option"]["label"] # #1176 (ISC-1104) — une option de picker est une surface d'interface
    assert_equal "speaker_2", paid["voice"]["label"]
    assert_equal "Coralie Haddadi", paid["voice"]["name"]
    assert_equal "1 voix sur 3 attribuée", paid["counter"]
    assert_equal contact.id, voice.reload.contact_id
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
    foreign = User.create!(email_address: "barcelona@example.com", password: "password", full_name: "Jordi")
    @ailleurs.memberships.create!(user: foreign, role: "member")
    sign_in_as foreign
    post switch_hub_path(@ailleurs)

    post contact_schedule_entry_transcript_path(@recording),
         params: { speaker_id: @transcript.speakers.third.id, full_name: "Coralie Haddadi" }
    assert_response :not_found
  end

  # ── ISC-1021/1022 — la personne extérieure, une fois posée ─────────────────

  # ── ISC-1024 — le badge « reconnue » ne se pose jamais sur un contact ──────

  # ── L'API, même porte ──────────────────────────────────────────────────────

  test "l'API attribue une voix à un contact, et le sert avec son nom" do
    coralie = @hub.contacts.create!(kind: "person", first_name: "Coralie", last_name: "Haddadi")
    token = { "Authorization" => "Bearer #{ApiToken.create!(user: @michael, hub: @hub, name: "cli").raw_token}" }
    voice = @transcript.speakers.third

    patch "/api/v1/recordings/#{@recording.id}/transcript/voices",
          params: { voices: { voice.id.to_s => "contact:#{coralie.id}" } }, headers: token, as: :json

    assert_response :success
    served = response.parsed_body.dig("transcript", "speakers").last
    assert_equal coralie.id, served["contact_id"]
    assert_nil served["user_id"]
    assert_equal "Coralie Haddadi", served["display_name"]
    assert served["attributed"]
    assert_equal "Coralie Haddadi", response.parsed_body.dig("transcript", "lines").third["speaker_name"]
  end

  test "l'API refuse un contact d'un autre hub en 422 NOMMÉ" do
    intruder = @ailleurs.contacts.create!(kind: "person", first_name: "Carina")
    token = { "Authorization" => "Bearer #{ApiToken.create!(user: @michael, hub: @hub, name: "cli").raw_token}" }

    patch "/api/v1/recordings/#{@recording.id}/transcript/voices",
          params: { voices: { @transcript.speakers.third.id.to_s => "contact:#{intruder.id}" } },
          headers: token, as: :json

    assert_response :unprocessable_content
    assert_equal "not_a_participant", response.parsed_body.dig("error", "code")
    assert_nil @transcript.speakers.third.reload.contact_id
  end

  test "l'API accepte encore un user_id nu — la forme d'avant n'est pas cassée" do
    token = { "Authorization" => "Bearer #{ApiToken.create!(user: @michael, hub: @hub, name: "cli").raw_token}" }

    patch "/api/v1/recordings/#{@recording.id}/transcript/voices",
          params: { voices: { @transcript.speakers.first.id.to_s => @eric.id } }, headers: token, as: :json

    assert_response :success
    assert_equal @eric.id, @transcript.speakers.first.reload.user_id
  end
end
