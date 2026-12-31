require "test_helper"

# T7 Réunions (ISC-824/825/D16) — UNE VOIX et la personne derrière. Ce qui se
# prouve ici : la GARDE d'attribution (au modèle, pas au contrôleur), et la
# boucle D16 — la reconnaissance PROPOSE, l'humain DISPOSE, et sa confirmation
# ENRICHIT l'empreinte du hub.
class MeetingTranscriptSpeakerTest < ActiveSupport::TestCase
  setup do
    @first_one = users(:one)
    @second_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @first_one)
    [ @first_one, @second_one ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @first_one).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @first_one, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_participants!([ @first_one.id, @second_one.id ])
    @transcript = MeetingTranscript.drop_json!(entry: @entry, by: @first_one, content: [
      { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud." },
      { "speaker" => "speaker_1", "text" => "Le devis est arrivé." }
    ])
    @transcript.update!(source: "server")
    @voice = @transcript.speakers.first
  end

  def fingerprint = [ 1.0, 0.2, 0.1, 0.0 ]
  def near_fingerprint = [ 0.98, 0.25, 0.12, 0.02 ]

  # ── La garde ────────────────────────────────────────────────────────────────

  test "on attribue une voix à un humain du hub, et le geste est confirmé" do
    assert_equal @second_one, @voice.assign!(@second_one.id)
    assert @voice.reload.confirmed?
    assert_equal @second_one.id, @voice.user_id
  end

  test "une personne hors du hub — ou Nova — est refusée nommément, quelle que soit la porte" do
    intruder = User.create!(email_address: "ailleurs@example.com", password: "password", full_name: "Ailleurs")

    assert_raises(MeetingTranscriptSpeaker::NotAParticipant) { @voice.assign!(intruder.id) }
    assert_nil @voice.reload.user_id
  end

  test "attribuer nil DÉTACHE la voix — on s'est trompé de personne" do
    @voice.assign!(@second_one.id)
    assert_nil @voice.assign!(nil)

    @voice.reload
    assert_nil @voice.user_id
    assert_not @voice.confirmed?
  end

  # ── La boucle D16 ───────────────────────────────────────────────────────────

  test "la confirmation humaine ENRÔLE l'empreinte du hub — la correction est l'enrôlement" do
    @voice.update!(embedding: fingerprint)

    assert_difference -> { VoicePrint.where(hub: @hub).count }, 1 do
      @voice.assign!(@second_one.id)
    end
    print = VoicePrint.find_by(user: @second_one, hub: @hub)
    assert_equal 1, print.samples_count
    assert VoicePrint.cosine(print.embedding, fingerprint) > 0.99
  end

  test "sans empreinte — transcript déposé à la main — l'attribution vaut quand même, elle ne nourrit rien" do
    assert_no_difference -> { VoicePrint.count } do
      @voice.assign!(@second_one.id)
    end
    assert_equal @second_one.id, @voice.reload.user_id
  end

  test "une voix connue arrive PRÉ-ATTRIBUÉE, avec son score — mais pas confirmée" do
    VoicePrint.enroll!(user: @second_one, hub: @hub, embedding: fingerprint)
    @voice.update!(embedding: near_fingerprint)

    assert_equal @second_one, @voice.pre_assign!(among: [ @first_one.id, @second_one.id ])
    @voice.reload
    assert @voice.recognized, "c'est ce booléen qui allume le badge « reconnue »"
    assert @voice.similarity > VoicePrint.threshold
    assert_not @voice.confirmed?, "la reconnaissance propose ; le geste humain reste à faire"
  end

  test "corriger une reconnaissance fausse enrichit l'empreinte de LA BONNE personne" do
    VoicePrint.enroll!(user: @first_one, hub: @hub, embedding: fingerprint)
    @voice.update!(embedding: near_fingerprint)
    @voice.pre_assign!(among: [ @first_one.id, @second_one.id ])
    assert_equal @first_one.id, @voice.reload.user_id

    @voice.assign!(@second_one.id)
    assert_equal @second_one.id, @voice.reload.user_id
    assert VoicePrint.exists?(user: @second_one, hub: @hub), "la correction humaine enrôle la bonne voix (D16)"
    assert_equal 1, VoicePrint.find_by(user: @first_one, hub: @hub).samples_count, "l'empreinte fausse n'est pas nourrie"
  end

  test "la pré-attribution ne touche JAMAIS une voix qu'un humain a déjà tranchée" do
    VoicePrint.enroll!(user: @first_one, hub: @hub, embedding: fingerprint)
    @voice.update!(embedding: near_fingerprint)
    @voice.assign!(@second_one.id)

    assert_nil @voice.pre_assign!(among: [ @first_one.id, @second_one.id ])
    assert_equal @second_one.id, @voice.reload.user_id
  end

  test "l'empreinte d'un AUTRE hub ne pré-attribue rien (D16)" do
    VoicePrint.enroll!(user: @first_one, hub: hubs(:catalunya), embedding: fingerprint)
    @voice.update!(embedding: near_fingerprint)

    assert_nil @voice.pre_assign!(among: [ @first_one.id ])
    assert_nil @voice.reload.user_id
  end

  # ── Le libellé ──────────────────────────────────────────────────────────────

  test "une voix diarisée se dit « Voix A » ; une voix déposée garde son étiquette" do
    assert_equal "Voix A", @transcript.speakers.first.voice_label
    assert_equal "Voix B", @transcript.speakers.second.voice_label

    @transcript.update!(source: "uploaded")
    assert_equal "speaker_0", @transcript.reload.speakers.first.voice_label
  end
end
