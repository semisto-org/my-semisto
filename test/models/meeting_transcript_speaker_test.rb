require "test_helper"

# T7 Réunions (ISC-824/825/D16) — UNE VOIX et la personne derrière. Ce qui se
# prouve ici : la GARDE d'attribution (au modèle, pas au contrôleur), et la
# boucle D16 — la reconnaissance PROPOSE, l'humain DISPOSE, et sa confirmation
# ENRICHIT l'empreinte du hub.
class MeetingTranscriptSpeakerTest < ActiveSupport::TestCase
  setup do
    @un = users(:one)
    @deux = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @un)
    [ @un, @deux ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @un).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @un, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_participants!([ @un.id, @deux.id ])
    @transcript = MeetingTranscript.deposer_json!(entry: @entry, by: @un, contenu: [
      { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud." },
      { "speaker" => "speaker_1", "text" => "Le devis est arrivé." }
    ])
    @transcript.update!(source: "server")
    @voix = @transcript.speakers.first
  end

  def empreinte = [ 1.0, 0.2, 0.1, 0.0 ]
  def empreinte_proche = [ 0.98, 0.25, 0.12, 0.02 ]

  # ── La garde ────────────────────────────────────────────────────────────────

  test "on attribue une voix à un humain du hub, et le geste est confirmé" do
    assert_equal @deux, @voix.attribuer!(@deux.id)
    assert @voix.reload.confirmed?
    assert_equal @deux.id, @voix.user_id
  end

  test "une personne hors du hub — ou Nova — est refusée nommément, quelle que soit la porte" do
    intruder = User.create!(email_address: "ailleurs@example.com", password: "password", full_name: "Ailleurs")

    assert_raises(MeetingTranscriptSpeaker::NotAParticipant) { @voix.attribuer!(intruder.id) }
    assert_nil @voix.reload.user_id
  end

  test "attribuer nil DÉTACHE la voix — on s'est trompé de personne" do
    @voix.attribuer!(@deux.id)
    assert_nil @voix.attribuer!(nil)

    @voix.reload
    assert_nil @voix.user_id
    assert_not @voix.confirmed?
  end

  # ── La boucle D16 ───────────────────────────────────────────────────────────

  test "la confirmation humaine ENRÔLE l'empreinte du hub — la correction est l'enrôlement" do
    @voix.update!(embedding: empreinte)

    assert_difference -> { VoicePrint.where(hub: @hub).count }, 1 do
      @voix.attribuer!(@deux.id)
    end
    print = VoicePrint.find_by(user: @deux, hub: @hub)
    assert_equal 1, print.samples_count
    assert VoicePrint.cosine(print.embedding, empreinte) > 0.99
  end

  test "sans empreinte — transcript déposé à la main — l'attribution vaut quand même, elle ne nourrit rien" do
    assert_no_difference -> { VoicePrint.count } do
      @voix.attribuer!(@deux.id)
    end
    assert_equal @deux.id, @voix.reload.user_id
  end

  test "une voix connue arrive PRÉ-ATTRIBUÉE, avec son score — mais pas confirmée" do
    VoicePrint.enroll!(user: @deux, hub: @hub, embedding: empreinte)
    @voix.update!(embedding: empreinte_proche)

    assert_equal @deux, @voix.pre_attribuer!(among: [ @un.id, @deux.id ])
    @voix.reload
    assert @voix.recognized, "c'est ce booléen qui allume le badge « reconnue »"
    assert @voix.similarity > VoicePrint.threshold
    assert_not @voix.confirmed?, "la reconnaissance propose ; le geste humain reste à faire"
  end

  test "corriger une reconnaissance fausse enrichit l'empreinte de LA BONNE personne" do
    VoicePrint.enroll!(user: @un, hub: @hub, embedding: empreinte)
    @voix.update!(embedding: empreinte_proche)
    @voix.pre_attribuer!(among: [ @un.id, @deux.id ])
    assert_equal @un.id, @voix.reload.user_id

    @voix.attribuer!(@deux.id)
    assert_equal @deux.id, @voix.reload.user_id
    assert VoicePrint.exists?(user: @deux, hub: @hub), "la correction humaine enrôle la bonne voix (D16)"
    assert_equal 1, VoicePrint.find_by(user: @un, hub: @hub).samples_count, "l'empreinte fausse n'est pas nourrie"
  end

  test "la pré-attribution ne touche JAMAIS une voix qu'un humain a déjà tranchée" do
    VoicePrint.enroll!(user: @un, hub: @hub, embedding: empreinte)
    @voix.update!(embedding: empreinte_proche)
    @voix.attribuer!(@deux.id)

    assert_nil @voix.pre_attribuer!(among: [ @un.id, @deux.id ])
    assert_equal @deux.id, @voix.reload.user_id
  end

  test "l'empreinte d'un AUTRE hub ne pré-attribue rien (D16)" do
    VoicePrint.enroll!(user: @un, hub: hubs(:catalunya), embedding: empreinte)
    @voix.update!(embedding: empreinte_proche)

    assert_nil @voix.pre_attribuer!(among: [ @un.id ])
    assert_nil @voix.reload.user_id
  end

  # ── Le libellé ──────────────────────────────────────────────────────────────

  test "une voix diarisée se dit « Voix A » ; une voix déposée garde son étiquette" do
    assert_equal "Voix A", @transcript.speakers.first.voice_label
    assert_equal "Voix B", @transcript.speakers.second.voice_label

    @transcript.update!(source: "uploaded")
    assert_equal "speaker_0", @transcript.reload.speakers.first.voice_label
  end
end
