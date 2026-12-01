require "test_helper"

# #746 — le rappel J-5 aux organisateurs. Ce qui est éprouvé ici est
# l'IDEMPOTENCE : le job tourne tous les matins, et sans marqueur il rappellerait
# cinq matins de suite. La fenêtre de coalescing des autres rappels ne peut pas
# tenir cinq jours — d'où `reminded_at` sur la jointure.
class OrganizerReminderJobTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @autre)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    # Michael, 2026-11-27 — le rappel est un choix du type de réunion, éteint par
    # défaut : les scénarios ci-dessous partent d'un type qui l'a ALLUMÉ.
    @type = @hub.meeting_types.create!(name: "Chantier participatif", organizer_reminder_enabled: true)
  end

  def evenement(starts_at:, titre: "Chantier participatif", role: "standalone", type: @type)
    Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, recurrence_role: role, meeting_type: type),
                       title: titre)
  end

  def rappels_pour(user, recording)
    Notification.where(recipient: user, recording: recording, kind: "reminder").count
  end

  # #865 — quatre instants simulés, choisis pour couvrir un jour de semaine et un
  # week-end, un début et une fin de journée. Ce test dépendait de l'heure RÉELLE
  # du run : il construisait l'événement à `5.days.from_now + 2.hours`, or la
  # borne haute du job est `(now + 5.days).end_of_day`. Lancée après 22 h, la
  # suite poussait l'événement au SIXIÈME jour et le rappel ne partait plus —
  # trois rouges le 2026-08-23, deux verts le lendemain, sans qu'une ligne ait
  # changé. Un test qui dépend de l'heure à laquelle on le lance ne prouve rien,
  # ni quand il passe ni quand il échoue.
  INSTANTS = {
    "un lundi à 08:00"    => "2026-03-02 08:00",
    "un dimanche à 08:00" => "2026-03-08 08:00",
    "un mercredi à 22:30" => "2026-03-11 22:30",
    "un samedi à 23:30"   => "2026-03-14 23:30"
  }.freeze

  test "J-6 : rien ; J-5 : le rappel part ; re-runs : plus rien" do
    INSTANTS.each do |libelle, litteral|
      instant = Time.zone.parse(litteral)

      # Le temps est figé UNE fois, autour de tout le scénario. Les trois autres
      # moments se disent au job par son paramètre `now:` plutôt que par des
      # `travel_to` imbriqués : un `travel_to` dans un `travel_to` ne restaure
      # pas le temps du bloc extérieur en sortant, et toute sonde écrite ainsi
      # ment.
      travel_to instant do
        # L'événement tombe au CINQUIÈME jour, en pleine journée : ce que le test
        # éprouve est la fenêtre du job, pas l'arithmétique d'un décalage de deux
        # heures qui bascule le jour selon l'heure du run.
        recording = evenement(starts_at: (instant + 5.days).change(hour: 10), titre: "Chantier #{libelle}")
        recording.recordable.organizers = [ @autre ]

        # J-6 — hors fenêtre.
        OrganizerReminderJob.perform_now(now: instant - 1.day)
        assert_equal 0, rappels_pour(@autre, recording), "#{libelle} : à six jours, il est trop tôt"

        # J-5 — le rappel part.
        OrganizerReminderJob.perform_now(now: instant)
        assert_equal 1, rappels_pour(@autre, recording), "#{libelle} : à cinq jours, le rappel part"

        # Le même jour, puis le lendemain : le marqueur tient.
        OrganizerReminderJob.perform_now(now: instant)
        OrganizerReminderJob.perform_now(now: instant + 1.day)
        assert_equal 1, rappels_pour(@autre, recording),
          "#{libelle} : le job tourne tous les matins — sans marqueur, il rappellerait cinq fois"
      end
    end
  end

  # ISC-1042 (#1161) — un événement ANNULÉ ne réclame plus d'organisation.
  test "aucun rappel d'organisation pour un événement annulé, et il repart au rétablissement" do
    instant = Time.zone.parse("2026-03-02 08:00")
    travel_to instant do
      recording = evenement(starts_at: (instant + 5.days).change(hour: 10))
      recording.recordable.organizers = [ @autre ]
      recording.recordable.cancel!(@user)

      OrganizerReminderJob.perform_now(now: instant)
      assert_equal 0, rappels_pour(@autre, recording), "un événement annulé n'a plus rien à préparer"

      recording.recordable.reinstate!(@user)
      OrganizerReminderJob.perform_now(now: instant)
      assert_equal 1, rappels_pour(@autre, recording), "rétabli, le rappel repart tout seul"
    end
  end

  test "désigné à J-3, pas de rappel : sa désignation vient de le prévenir" do
    recording = evenement(starts_at: 3.days.from_now)
    recording.recordable.designate_organizers!([ @autre.id ])
    OrganizerReminderJob.perform_now
    assert_equal 0, rappels_pour(@autre, recording)
  end

  test "Michael, 2026-11-27 — sans type, ou d'un type éteint, aucun rappel ; allumer le type rappelle encore" do
    instant = Time.zone.parse("2026-03-02 08:00")
    travel_to instant do
      eteint = @hub.meeting_types.create!(name: "Coordination Academy")
      assert_not eteint.organizer_reminder_enabled, "éteint par défaut"
      sans_type = evenement(starts_at: (instant + 5.days).change(hour: 10), titre: "Visite", type: nil)
      type_eteint = evenement(starts_at: (instant + 5.days).change(hour: 11), titre: "Coordination", type: eteint)
      [ sans_type, type_eteint ].each { |r| r.recordable.organizers = [ @autre ] }

      OrganizerReminderJob.perform_now(now: instant)
      assert_equal 0, rappels_pour(@autre, sans_type)
      assert_equal 0, rappels_pour(@autre, type_eteint)
      assert ScheduleEntryOrganizer.where(schedule_entry: type_eteint.recordable).all? { |l| l.reminded_at.nil? },
        "pas de marqueur posé : allumer le type plus tard doit encore rappeler"

      eteint.update!(organizer_reminder_enabled: true)
      OrganizerReminderJob.perform_now(now: instant + 1.day)
      assert_equal 1, rappels_pour(@autre, type_eteint)
      assert_equal 0, rappels_pour(@autre, sans_type)
    end
  end

  test "un événement DÉJÀ commencé ne rappelle plus" do
    recording = evenement(starts_at: 2.days.ago)
    recording.recordable.organizers = [ @autre ]
    OrganizerReminderJob.perform_now
    assert_equal 0, rappels_pour(@autre, recording)
  end

  test "un événement à la corbeille ne rappelle pas" do
    recording = evenement(starts_at: 4.days.from_now)
    recording.recordable.organizers = [ @autre ]
    recording.trash!
    OrganizerReminderJob.perform_now
    assert_equal 0, rappels_pour(@autre, recording)
  end

  # #995 — l'animateur d'une séance annulée ne reçoit plus son rappel J-5.
  test "une séance d'activité annulée ne rappelle pas son organisateur" do
    activite = Project.create!(hub: @hub, name: "Cursus annulé", kind: "academy",
                              academy_status: "cancelled", creator: @user)
    activite.project_memberships.find_or_create_by!(user: @autre)
    schedule = activite.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    recording = Recording.compose!(bucket: activite, creator: @user, parent: schedule,
                                   recordable: ScheduleEntry.new(starts_at: 4.days.from_now, recurrence_role: "standalone",
                                                                 meeting_type: @type),
                                   title: "Séance annulée")
    recording.recordable.organizers = [ @autre ]

    OrganizerReminderJob.perform_now
    assert_equal 0, rappels_pour(@autre, recording)

    activite.update!(academy_status: "confirmed")
    OrganizerReminderJob.perform_now
    assert_equal 1, rappels_pour(@autre, recording), "on filtre, on ne supprime pas"
  end

  test "sans organisateur, rien ne part" do
    recording = evenement(starts_at: 4.days.from_now)
    assert_no_difference -> { Notification.where(kind: "reminder").count } do
      OrganizerReminderJob.perform_now
    end
  end

  test "une SÉRIE ne rappelle pas — ses occurrences si, une seule fois chacune" do
    serie = evenement(starts_at: 3.days.from_now, titre: "Réunion hebdo", role: "series")
    serie.recordable.organizers = [ @autre ]

    # Deux occurrences dans la fenêtre, chacune avec sa jointure — donc son
    # propre marqueur. C'est ce qui donne « jamais de double rappel pour la même
    # occurrence » sans une ligne de code de plus.
    occ1 = evenement(starts_at: 2.days.from_now, titre: "Réunion hebdo", role: "instance")
    occ2 = evenement(starts_at: 4.days.from_now, titre: "Réunion hebdo", role: "instance")
    [ occ1, occ2 ].each { |r| r.recordable.organizers = [ @autre ] }

    OrganizerReminderJob.perform_now
    assert_equal 0, rappels_pour(@autre, serie), "la série ne commence jamais — seules ses occurrences"
    assert_equal 1, rappels_pour(@autre, occ1)
    assert_equal 1, rappels_pour(@autre, occ2)

    OrganizerReminderJob.perform_now
    assert_equal 1, rappels_pour(@autre, occ1), "une occurrence, un rappel"
    assert_equal 1, rappels_pour(@autre, occ2)
  end

  test "deux organisateurs du même événement reçoivent chacun le leur, une fois" do
    recording = evenement(starts_at: 4.days.from_now)
    recording.recordable.organizers = [ @user, @autre ]
    OrganizerReminderJob.perform_now
    assert_equal 1, rappels_pour(@user, recording)
    assert_equal 1, rappels_pour(@autre, recording)
    OrganizerReminderJob.perform_now
    assert_equal 1, rappels_pour(@user, recording)
  end
end
