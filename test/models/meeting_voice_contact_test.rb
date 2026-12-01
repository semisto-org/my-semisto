require "test_helper"

# #1110 (ISC-1021→1024) — LE CAS CORALIE : une voix pour quelqu'un qui n'a pas
# de compte.
#
# Coralie Haddadi est dans le TITRE même de la réunion du 2026-09-04 et ne pouvait
# recevoir aucune voix : `MeetingTranscriptSpeaker` ne connaissait que des
# `User`, et `attribuer!` passait par `designatable_ids`, qui n'accepte que des
# humains du hub. Sa voix restait « Voix C » pour toujours — y compris dans le
# compte rendu que Nova rédige à partir de `to_text`.
class MeetingVoiceContactTest < ActiveSupport::TestCase
  setup do
    @michael = users(:one)
    @eric = users(:two)
    @hub = hubs(:wallonie)
    @ailleurs = hubs(:catalunya)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @michael)
    [ @michael, @eric ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @michael).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @michael, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Visio avec Coralie Haddadi")
    @entry = @recording.recordable
    @entry.designate_participants!([ @michael.id, @eric.id ])
    @transcript = MeetingTranscript.deposer_json!(entry: @entry, by: @michael, contenu: [
      { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud." },
      { "speaker" => "speaker_1", "text" => "Le devis est arrivé." },
      { "speaker" => "speaker_2", "text" => "De mon côté, la pépinière suit." }
    ])
    @transcript.update!(source: "server")
    @coralie = @hub.contacts.create!(kind: "person", first_name: "Coralie", last_name: "Haddadi")
    @voix_c = @transcript.speakers.third
  end

  def empreinte = [ 1.0, 0.2, 0.1, 0.0 ]

  # ── ISC-1021 — la voix se pose sur un contact ───────────────────────────────

  test "une voix s'attribue à un contact du hub (le cas Coralie)" do
    assert_equal @coralie, @voix_c.attribuer!("contact:#{@coralie.id}")

    @voix_c.reload
    assert_equal @coralie.id, @voix_c.contact_id
    assert_nil @voix_c.user_id
    assert @voix_c.attributed?
    assert @voix_c.confirmed?
  end

  test "un contact d'un AUTRE hub est refusé nommément — l'isolation ne se délègue pas" do
    intruse = @ailleurs.contacts.create!(kind: "person", first_name: "Carina", last_name: "Estrangera")

    assert_raises(MeetingTranscriptSpeaker::NotAParticipant) { @voix_c.attribuer!("contact:#{intruse.id}") }
    assert_nil @voix_c.reload.contact_id
  end

  test "une ORGANISATION ne parle pas — elle est refusée comme un id forgé" do
    asbl = @hub.contacts.create!(kind: "organisation", organisation_name: "Semisto ASBL")

    assert_raises(MeetingTranscriptSpeaker::NotAParticipant) { @voix_c.attribuer!("contact:#{asbl.id}") }
  end

  test "un id inexistant, un zéro, une chaîne bricolée : refus NOMMÉ, jamais un détachement silencieux" do
    @voix_c.attribuer!("contact:#{@coralie.id}")

    [ "contact:0", "contact:999999", "7abc", "user:", "n'importe quoi" ].each do |forge|
      assert_raises(MeetingTranscriptSpeaker::NotAParticipant, "« #{forge} » aurait dû être refusé") do
        @voix_c.attribuer!(forge)
      end
    end
    assert_equal @coralie.id, @voix_c.reload.contact_id, "un refus ne détache pas ce qui était bon"
  end

  test "la forme d'AVANT continue de passer : un entier nu désigne un utilisateur" do
    assert_equal @eric, @voix_c.attribuer!(@eric.id)
    assert_equal @eric.id, @voix_c.reload.user_id

    assert_equal @michael, @voix_c.attribuer!("user:#{@michael.id}")
    assert_equal @michael.id, @voix_c.reload.user_id
  end

  test "attribuer un contact DÉTACHE l'utilisateur, et l'inverse — jamais les deux ensemble" do
    @voix_c.attribuer!(@eric.id)
    @voix_c.attribuer!("contact:#{@coralie.id}")

    @voix_c.reload
    assert_nil @voix_c.user_id
    assert_equal @coralie.id, @voix_c.contact_id

    @voix_c.attribuer!(@eric.id)
    assert_nil @voix_c.reload.contact_id
  end

  test "nil détache la voix, quelle que soit la sorte de personne posée" do
    @voix_c.attribuer!("contact:#{@coralie.id}")

    assert_nil @voix_c.attribuer!(nil)
    @voix_c.reload
    assert_nil @voix_c.contact_id
    assert_not @voix_c.attributed?
  end

  # ── ISC-1021 — l'invariant, en Ruby ET en base ─────────────────────────────

  test "poser les deux désignations est refusé en Ruby" do
    @voix_c.user = @eric
    @voix_c.contact = @coralie

    assert_not @voix_c.valid?
    assert_includes @voix_c.errors.attribute_names, :contact_id
  end

  test "poser les deux désignations est refusé EN BASE — une validation se saute, pas une contrainte" do
    @voix_c.update!(user: @eric)

    erreur = assert_raises(ActiveRecord::StatementInvalid) do
      MeetingTranscriptSpeaker.where(id: @voix_c.id).update_all(contact_id: @coralie.id)
    end
    assert_match "transcript_speakers_une_seule_designation", erreur.message
  end

  test "un contact d'un autre hub est refusé par la VALIDATION aussi, pas seulement par attribuer!" do
    @voix_c.contact = @ailleurs.contacts.create!(kind: "person", first_name: "Carina")

    assert_not @voix_c.valid?
  end

  # ── ISC-1022 — le nom se lit PARTOUT ───────────────────────────────────────

  test "to_text rend « Coralie Haddadi : … », pas « Voix C : … » — c'est ce que Nova lit" do
    @voix_c.attribuer!("contact:#{@coralie.id}")

    texte = @transcript.reload.to_text
    assert_includes texte, "Coralie Haddadi : De mon côté, la pépinière suit."
    assert_not_includes texte, "Voix C :"
  end

  test "resolved_lines, display_name et le compteur passent tous par la même bascule" do
    @voix_c.attribuer!("contact:#{@coralie.id}")
    @transcript.speakers.first.attribuer!(@michael.id)
    @transcript.reload

    ligne = @transcript.resolved_lines.third
    assert_equal "Coralie Haddadi", ligne["speaker_name"]
    assert_equal @coralie.id, ligne["contact_id"]
    assert_nil ligne["user_id"]

    assert_equal "Coralie Haddadi", @voix_c.reload.display_name
    assert_equal 2, @transcript.voices_attributed, "une voix de contact compte comme les autres"
    assert_not @transcript.voices_complete?
  end

  test "une voix non attribuée garde son étiquette, contact ou pas" do
    assert_equal "Voix C", @voix_c.display_name
  end

  # ── ISC-1024 — l'empreinte reste aux utilisateurs ──────────────────────────

  test "attribuer un contact n'enrôle AUCUNE empreinte, même quand la voix en porte une" do
    @voix_c.update!(embedding: empreinte)

    assert_no_difference -> { VoicePrint.count } do
      @voix_c.attribuer!("contact:#{@coralie.id}")
    end
  end

  test "une voix de contact n'est jamais « reconnue » — le badge est inatteignable" do
    @voix_c.update!(embedding: empreinte, recognized: true, similarity: 0.91)
    @voix_c.attribuer!("contact:#{@coralie.id}")

    @voix_c.reload
    assert_not @voix_c.recognized
    assert_nil @voix_c.similarity
  end

  test "l'empreinte d'un utilisateur, elle, s'enrôle toujours (D16 intacte)" do
    @voix_c.update!(embedding: empreinte)

    assert_difference -> { VoicePrint.where(hub: @hub).count }, 1 do
      @voix_c.attribuer!(@eric.id)
    end
  end

  # ── Les candidats extérieurs proposés ──────────────────────────────────────

  test "les personnes extérieures proposées sont celles qui ont DÉJÀ reçu une voix dans ce hub" do
    assert_empty @transcript.contact_candidates, "un CRM entier n'a rien à faire dans un sélecteur"

    @voix_c.attribuer!("contact:#{@coralie.id}")
    assert_equal [ @coralie.id ], @transcript.reload.contact_candidates.map(&:id),
      "Coralie reste identifiable d'une réunion à l'autre"
  end

  test "un contact d'un autre hub qui a parlé ailleurs ne fuit pas ici" do
    ailleurs = @ailleurs.contacts.create!(kind: "person", first_name: "Carina", last_name: "Estrangera")
    autre_projet = Project.create!(hub: @ailleurs, name: "Coordinació", kind: "circle", creator: @michael)
    autre_projet.project_memberships.create!(user: @michael)
    calendrier = autre_projet.install_tool!(kind: "schedule", name: "Calendari", creator: @michael).root_recording
    autre = Recording.compose!(bucket: autre_projet, creator: @michael, parent: calendrier,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Reunió")
    autre_transcript = MeetingTranscript.deposer_json!(entry: autre.recordable, by: @michael,
      contenu: [ { "speaker" => "speaker_0", "text" => "Hola." } ])
    autre_transcript.speakers.first.attribuer!("contact:#{ailleurs.id}")

    assert_not_includes @transcript.reload.contact_candidates.map(&:id), ailleurs.id
  end

  # ── La fusion des doublons (#29) ne perd pas les voix ──────────────────────

  test "fusionner deux Coralie garde sa voix — les transcripts ne se déshabitent pas" do
    doublon = @hub.contacts.create!(kind: "person", first_name: "Coralie", last_name: "Haddadi (visio)")
    @voix_c.attribuer!("contact:#{doublon.id}")

    @coralie.merge_into!(doublon, actor: @michael)

    assert_equal @coralie.id, @voix_c.reload.contact_id
    assert_equal "Coralie Haddadi", @transcript.reload.resolved_lines.third["speaker_name"]
  end
end
