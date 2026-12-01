require "test_helper"

# T10 Réunions (ISC-827) — L'APPEL À SUJETS, une semaine avant.
#
# Ce qui est éprouvé ici, comme pour le rappel J-5 (#746) : l'IDEMPOTENCE. Le
# job tourne tous les matins et, sans marqueur, inviterait sept matins de suite.
# Et la BORNE : seules les réunions TYPÉES appellent — inviter à proposer des
# sujets sur chaque chantier du hub noierait le signal.
#
# Le temps est FIGÉ autour de chaque scénario, et les autres moments se disent
# au job par son paramètre `now:` : un test qui dépend de l'heure à laquelle on
# le lance ne prouve rien, ni quand il passe ni quand il échoue (leçon #865).
class MeetingTopicsCallJobTest < ActiveSupport::TestCase
  setup do
    @createur = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    # Michael, 2026-11-27 — l'appel est un choix du type, éteint par défaut :
    # les scénarios ci-dessous partent d'un type qui l'a ALLUMÉ.
    @type = @hub.meeting_types.create!(name: "Semisto Day", topics_call_enabled: true)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @createur)
    @project.project_memberships.find_or_create_by!(user: @participant)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @createur).root_recording
  end

  def reunion(starts_at:, titre: "Semisto Day — hiver", type: @type, role: "standalone")
    recording = Recording.compose!(bucket: @project, creator: @createur, parent: @schedule,
                                   recordable: ScheduleEntry.new(starts_at: starts_at, meeting_type: type,
                                                                 recurrence_role: role),
                                   title: titre)
    recording.recordable.designate_participants!([ @participant.id ])
    recording
  end

  def appels(user, recording)
    Notification.where(recipient: user, recording: recording, kind: "meeting_topics").count
  end

  INSTANTS = {
    "un lundi à 08:00"    => "2026-03-02 08:00",
    "un mercredi à 22:30" => "2026-03-11 22:30"
  }.freeze

  test "J-8 : rien ; J-7 : l'appel part ; re-runs : plus rien" do
    INSTANTS.each do |libelle, litteral|
      instant = Time.zone.parse(litteral)
      travel_to instant do
        recording = reunion(starts_at: (instant + 7.days).change(hour: 10), titre: "Semisto Day #{libelle}")

        MeetingTopicsCallJob.perform_now(now: instant - 1.day)
        assert_equal 0, appels(@participant, recording), "#{libelle} : à huit jours, il est trop tôt"

        MeetingTopicsCallJob.perform_now(now: instant)
        assert_equal 1, appels(@participant, recording), "#{libelle} : à sept jours, l'appel part"
        assert_not_nil recording.recordable.reload.topics_called_at

        MeetingTopicsCallJob.perform_now(now: instant)
        MeetingTopicsCallJob.perform_now(now: instant + 1.day)
        assert_equal 1, appels(@participant, recording),
          "#{libelle} : le job tourne tous les matins — sans marqueur, il inviterait sept fois"
      end
    end
  end

  test "les organisateurs sont invités aussi — proposer un sujet n'est pas réservé aux autres" do
    instant = Time.zone.parse("2026-03-02 08:00")
    travel_to instant do
      recording = reunion(starts_at: (instant + 7.days).change(hour: 10))
      recording.recordable.designate_organizers!([ @participant.id, @createur.id ])

      MeetingTopicsCallJob.perform_now(now: instant)
      assert_equal 1, appels(@participant, recording),
        "participant ET organisateur : UNE invitation, pas deux"
      assert_equal 1, appels(@createur, recording), "organisateur sans être participant : invité aussi"
    end
  end

  # ISC-1042 (#1161) — une réunion ANNULÉE ne recueille plus de sujets, et le
  # marqueur reste vierge : rétablie, l'appel part comme si de rien n'était.
  test "une réunion annulée n'appelle personne, et l'appel repart au rétablissement" do
    instant = Time.zone.parse("2026-03-02 08:00")
    travel_to instant do
      recording = reunion(starts_at: (instant + 7.days).change(hour: 10))
      recording.recordable.cancel!(@createur)

      MeetingTopicsCallJob.perform_now(now: instant)
      assert_equal 0, appels(@participant, recording)
      assert_nil recording.recordable.reload.topics_called_at

      recording.recordable.reinstate!(@createur)
      MeetingTopicsCallJob.perform_now(now: instant)
      assert_equal 1, appels(@participant, recording)
    end
  end

  test "un événement SANS type de réunion n'appelle personne" do
    instant = Time.zone.parse("2026-03-02 08:00")
    travel_to instant do
      recording = reunion(starts_at: (instant + 7.days).change(hour: 10), titre: "Chantier", type: nil)

      MeetingTopicsCallJob.perform_now(now: instant)
      assert_equal 0, appels(@participant, recording),
        "le type est le marqueur « ceci est une réunion qui se prépare »"
      assert_nil recording.recordable.reload.topics_called_at
    end
  end

  test "Michael, 2026-11-27 — un type qui n'a pas allumé l'appel n'appelle personne, et l'allumer appelle encore" do
    instant = Time.zone.parse("2026-03-02 08:00")
    travel_to instant do
      eteint = @hub.meeting_types.create!(name: "Coordination Academy")
      assert_not eteint.topics_call_enabled, "éteint par défaut"
      recording = reunion(starts_at: (instant + 7.days).change(hour: 10), titre: "Coordination Academy", type: eteint)

      MeetingTopicsCallJob.perform_now(now: instant)
      assert_equal 0, appels(@participant, recording), "« trop de notifications » : rien sans le choix du type"
      assert_nil recording.recordable.reload.topics_called_at,
        "pas de marqueur posé : allumer le type plus tard doit encore appeler"

      eteint.update!(topics_call_enabled: true)
      MeetingTopicsCallJob.perform_now(now: instant + 1.day)
      assert_equal 1, appels(@participant, recording)
    end
  end

  test "ISC-1262 (#1255) — un événement HORS MODE RÉUNION n'appelle personne, même typé" do
    instant = Time.zone.parse("2026-03-02 08:00")
    travel_to instant do
      recording = reunion(starts_at: (instant + 7.days).change(hour: 10), titre: "Journée pépinière")
      entry = recording.recordable
      entry.designate_organizers!([ @createur.id ])
      entry.set_meeting_mode!(false, @createur)

      MeetingTopicsCallJob.perform_now(now: instant)
      assert_equal 0, appels(@participant, recording),
        "le mode réunion s'AJOUTE au type : une journée de travail ne demande pas d'ordre du jour"
      assert_nil entry.reload.topics_called_at

      # Et l'appel repart dès qu'on réactive le mode réunion.
      entry.set_meeting_mode!(true, @createur)
      MeetingTopicsCallJob.perform_now(now: instant)
      assert_equal 1, appels(@participant, recording)
    end
  end

  test "le PARENT d'une série n'appelle pas — il ne commence jamais" do
    instant = Time.zone.parse("2026-03-02 08:00")
    travel_to instant do
      recording = reunion(starts_at: (instant + 7.days).change(hour: 10), role: "series")

      MeetingTopicsCallJob.perform_now(now: instant)
      assert_equal 0, appels(@participant, recording)
    end
  end

  test "une réunion à la corbeille n'appelle personne, et son marqueur reste vierge" do
    instant = Time.zone.parse("2026-03-02 08:00")
    travel_to instant do
      recording = reunion(starts_at: (instant + 7.days).change(hour: 10))
      recording.trash!

      MeetingTopicsCallJob.perform_now(now: instant)
      assert_equal 0, appels(@participant, recording)
    end
  end

  test "sans personne à inviter, le marqueur se pose quand même" do
    instant = Time.zone.parse("2026-03-02 08:00")
    travel_to instant do
      recording = Recording.compose!(bucket: @project, creator: @createur, parent: @schedule,
                                     recordable: ScheduleEntry.new(starts_at: (instant + 7.days).change(hour: 10),
                                                                   meeting_type: @type),
                                     title: "Semisto Day — personne")
      MeetingTopicsCallJob.perform_now(now: instant)
      assert_not_nil recording.recordable.reload.topics_called_at,
        "sans marqueur, le job rechargerait la même réunion vide chaque matin"
    end
  end
end
