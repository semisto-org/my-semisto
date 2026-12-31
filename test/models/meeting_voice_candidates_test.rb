require "test_helper"

# #1110 (ISC-1020) — LE CAS ERIC : QUI PEUT RECEVOIR UNE VOIX.
#
# Mesuré en production le 2026-09-04 sur la réunion « Visio avec Coralie Haddadi »
# (ScheduleEntry 2180) : deux invités (Michael, Eric), UN seul présent réel
# (Michael, dont le portable était ouvert), et un sélecteur qui ne proposait
# qu'un nom. Eric, invité et présent dans la pièce, avait disparu.
#
# La cause n'est pas la présence — `touch_presence!` fait exactement ce qu'il
# doit — c'est le REPLI : il ne se déclenchait que si PERSONNE n'était coché.
# Il protégeait du zéro, pas du un.
class MeetingVoiceCandidatesTest < ActiveSupport::TestCase
  setup do
    @michael = users(:one)
    @eric = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @michael)
    [ @michael, @eric ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @michael).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @michael, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Visio avec Coralie Haddadi")
    @entry = @recording.recordable
    @entry.designate_participants!([ @michael.id, @eric.id ])
    @transcript = MeetingTranscript.drop_json!(entry: @entry, by: @michael, content: [
      { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud." },
      { "speaker" => "speaker_1", "text" => "Le devis est arrivé." }
    ])
  end

  def present_person!(user, at_time: Time.current)
    @entry.meeting_presences.create!(user: user, last_seen_at: at_time, attended_at: at_time)
  end

  def names = @transcript.reload.candidates.map(&:id).sort

  # ── (a) LE CAS ERIC, à nu ───────────────────────────────────────────────────

  test "un seul présent réel, deux invités : les DEUX restent candidats (le cas Eric)" do
    present_person!(@michael)

    candidates = @transcript.reload.candidates
    assert_includes candidates.map(&:id), @eric.id,
      "Eric était invité et dans la pièce ; un seul portable ouvert ne doit pas l'effacer"
    assert_includes candidates.map(&:id), @michael.id
    assert_equal 2, candidates.size
  end

  test "les présents réels restent DISTINGUÉS — ils ne retirent simplement plus personne" do
    present_person!(@michael)

    assert_equal [ @michael.id ], @transcript.reload.attended_candidate_ids,
      "l'information a de la valeur : l'écran range les présents en tête"
  end

  # ── (b) aucun présent relevé ────────────────────────────────────────────────

  test "aucun présent réel : les invités, comme avant" do
    assert_equal [ @michael.id, @eric.id ].sort, names
  end

  # ── Les organisateurs ───────────────────────────────────────────────────────

  test "un ORGANISATEUR qui n'a pas été invité comme participant est candidat" do
    facilitator = User.create!(email_address: "animateur@example.com", password: "password",
                             full_name: "Anne Animatrice")
    @hub.memberships.create!(user: facilitator, role: "member")
    @entry.designate_organizers!([ facilitator.id ])

    assert_includes names, facilitator.id,
      "#746 sépare organiser et participer ; un organisateur parle quand même"
  end

  # ── (c) L'ISOLATION — invariant dur ─────────────────────────────────────────

  test "personne d'un AUTRE hub n'apparaît jamais, même invité de force" do
    foreign = User.create!(email_address: "barcelona@example.com", password: "password",
                            full_name: "Jordi Estranger")
    hubs(:catalunya).memberships.create!(user: foreign, role: "member")
    # On force le lien EN BASE, en contournant `designate_participants!` : c'est
    # exactement ce que ferait un POST forgé ou une donnée héritée.
    @entry.schedule_entry_participants.create!(user: foreign)
    present_person!(foreign)

    assert_not_includes names, foreign.id
    assert_equal [ @michael.id, @eric.id ].sort, names
  end

  # ── (d) Nova et les comptes techniques ──────────────────────────────────────

  test "Nova n'est jamais candidate — une IA ne parle pas dans la pièce" do
    nova = User.nova
    @hub.memberships.create!(user: nova, role: "member")
    @entry.schedule_entry_participants.create!(user: nova)
    @entry.meeting_presences.create!(user: nova, last_seen_at: Time.current, attended_at: Time.current)

    assert_not_includes names, nova.id
  end

  # ── La liste, propre ────────────────────────────────────────────────────────

  test "un invité AUSSI présent AUSSI organisateur n'apparaît qu'une fois, et la liste est triée" do
    present_person!(@michael)
    @entry.designate_organizers!([ @michael.id ])

    assert_equal 2, @transcript.reload.candidates.size
    assert_equal @transcript.candidates.map(&:id), @transcript.candidates.to_a.uniq.map(&:id)
  end

  test "la pré-attribution du job voit la MÊME liste — `candidates` reste une relation" do
    present_person!(@michael)

    assert_equal [ @michael.id, @eric.id ].sort, @transcript.reload.candidates.pluck(:id).sort
  end
end
