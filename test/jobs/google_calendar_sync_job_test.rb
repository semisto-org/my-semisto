require "test_helper"

# G1 Phase 14 (ISC-1084, #1172) — LE MIROIR SE TIENT, prouvé au niveau du
# DÉCLENCHEUR, pas seulement du service.
#
# Ce banc ne regarde pas le corps envoyé (c'est le travail de
# `google_calendar_test.rb`) : il regarde CE QUI PART, et QUAND. Un déclencheur
# posé au modèle est exactement ce qui garantit que l'écran, l'API et la console
# produisent la même poussée — un test au contrôleur ne le prouverait pas.
class GoogleCalendarSyncJobTest < ActiveJob::TestCase
  setup do
    @auteur = users(:one)
    @invite = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination miroir", kind: "circle",
                               creator: @auteur, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @auteur).root_recording
  end

  # ── LA BASCULE ÉTEINTE : rien n'est enfilé, jamais ──────────────────────────

  test "bascule éteinte : ni création, ni modification, ni corbeille n'enfilent quoi que ce soit" do
    assert_no_enqueued_jobs only: GoogleCalendarSyncJob do
      recording = evenement!
      entry = recording.recordable
      entry.update!(starts_at: 3.days.from_now, location: "Ailleurs")
      entry.designate_participants!([ @invite.id ])
      recording.update!(title: "Renommée")
      recording.trash!
    end
  end

  # ── CE QUI DÉCLENCHE, ET CE QUI NE DÉCLENCHE PAS ───────────────────────────

  test "la création d'un événement enfile une poussée" do
    allumer!
    assert_enqueued_jobs 1, only: GoogleCalendarSyncJob do
      evenement!
    end
  end

  test "titre, date, lieu, participants, organisateurs : chacun enfile une poussée" do
    recording = evenement!
    entry = recording.recordable
    marquer_pousse!(entry)
    allumer!

    { "titre" => -> { recording.update!(title: "Réunion Academy — octobre") },
      "date" => -> { entry.update!(starts_at: 5.days.from_now) },
      "lieu" => -> { entry.update!(location: "Les 4 Sources — grange") },
      # Les notes partent dans la `description` de l'événement Google, et elles
      # vivent dans une association ActionText — donc hors de `saved_changes`
      # de l'entrée. Sans la lecture explicite de l'association, le miroir
      # aurait raté toute modification de l'ordre du jour préparatoire.
      "notes" => -> { entry.update!(notes: "<p>Ordre du jour : la pépinière.</p>") },
      "participants" => -> { entry.designate_participants!([ @invite.id ]) },
      "organisateurs" => -> { entry.designate_organizers!([ @auteur.id ]) } }.each do |what, action|
      assert_enqueued_jobs 1, only: GoogleCalendarSyncJob, &action
      assert_equal [ "push", entry.id ], enqueued_jobs.last["arguments"].first(2), "#{what} : mauvais geste"
      clear_enqueued_jobs
    end
  end

  test "un champ qui ne change rien pour un invité n'enfile RIEN" do
    recording = evenement!
    entry = recording.recordable
    marquer_pousse!(entry)
    allumer!

    # Le statut de réunion, le point courant, le compte rendu : invisibles dans
    # l'agenda de qui que ce soit. Repousser à chaque `touch` d'une réunion en
    # cours ferait cent appels Google pour rien.
    assert_no_enqueued_jobs only: GoogleCalendarSyncJob do
      entry.update!(meeting_started_at: Time.current)
      entry.update!(topics_called_at: Time.current)
    end
  end

  test "la création du lien de visio déclenche une mise à jour — le lien doit apparaître là-bas" do
    recording = evenement!
    entry = recording.recordable
    entry.designate_organizers!([ @auteur.id ])
    marquer_pousse!(entry)
    allumer!

    assert_enqueued_jobs 1, only: GoogleCalendarSyncJob do
      stub_singleton(GoogleMeet, :creer_espace!, -> { "https://meet.google.com/abc-defg-hij" }) do
        entry.create_meeting_link!(@auteur)
      end
    end
  end

  # ── ANNULATION, CORBEILLE, SUPPRESSION ─────────────────────────────────────

  test "annuler enfile le geste d'ANNULATION, pas une poussée ordinaire" do
    recording = evenement!
    entry = recording.recordable
    marquer_pousse!(entry)
    allumer!

    assert_enqueued_jobs 1, only: GoogleCalendarSyncJob do
      entry.cancel!(@auteur, reason: "Reportée")
    end
    assert_equal [ "cancel", entry.id ], enqueued_jobs.last["arguments"].first(2)
  end

  test "la corbeille enfile une SUPPRESSION ; la restauration, une poussée" do
    recording = evenement!
    entry = recording.recordable
    marquer_pousse!(entry)
    allumer!

    assert_enqueued_jobs 1, only: GoogleCalendarSyncJob do
      recording.trash!
    end
    assert_equal [ "delete", entry.id ], enqueued_jobs.last["arguments"].first(2)

    clear_enqueued_jobs
    assert_enqueued_jobs 1, only: GoogleCalendarSyncJob do
      recording.restore!
    end
    assert_equal [ "push", entry.id ], enqueued_jobs.last["arguments"].first(2)
  end

  test "la destruction porte l'identifiant Google ET le hub : l'entrée n'existe plus" do
    recording = evenement!
    entry = recording.recordable
    marquer_pousse!(entry)
    allumer!

    assert_enqueued_jobs 1, only: GoogleCalendarSyncJob do
      recording.destroy!
    end
    args = enqueued_jobs.last["arguments"]
    assert_equal "delete", args.first
    assert_nil args.second
    options = args.last
    assert_equal @hub.id, options["hub_id"]
    assert_equal "google-event-1", options["google_event_id"]
  end

  # ── LES SÉRIES ─────────────────────────────────────────────────────────────

  test "le PARENT d'une série n'enfile jamais rien — une occurrence par instance" do
    allumer!
    recording = nil
    assert_no_enqueued_jobs only: GoogleCalendarSyncJob do
      recording = evenement!(recurrence: "weekly", recurrence_role: "series")
    end
    assert_no_enqueued_jobs only: GoogleCalendarSyncJob do
      recording.recordable.update!(location: "Ailleurs")
    end
  end

  # ── CE QUE LE JOB FAIT QUAND IL TOURNE ─────────────────────────────────────

  test "le job jette la tâche quand Google n'est pas configuré — il ne la rejoue pas en boucle" do
    recording = evenement!
    allumer!
    # Aucun identifiant Google n'est configuré dans le banc : le service lève
    # `NotConfigured`, et `discard_on` doit l'avaler sans faire rougir la file.
    assert_nothing_raised { GoogleCalendarSyncJob.perform_now("push", recording.recordable.id) }
  end

  test "le job s'efface quand l'événement a disparu entre l'enfilement et l'exécution" do
    allumer!
    assert_nothing_raised { GoogleCalendarSyncJob.perform_now("push", 0) }
  end

  test "un geste inconnu est une erreur de programmation, pas un silence" do
    assert_raises(ArgumentError) { GoogleCalendarSyncJob.perform_now("danser", 1) }
  end

  private

  def allumer! = GoogleCalendarSync.store!(@hub, true)

  # Un événement DÉJÀ poussé : sans ça, `google_event_id.blank?` rend n'importe
  # quelle écriture « pertinente », et les tests ne distingueraient plus les
  # champs du miroir du reste de la fiche.
  def marquer_pousse!(entry) = entry.update_columns(google_event_id: "google-event-1")

  def evenement!(**attrs)
    Recording.compose!(bucket: @project, creator: @auteur, parent: @schedule,
                       recordable: ScheduleEntry.new({ starts_at: 2.days.from_now }.merge(attrs)),
                       title: "Semisto Day — automne")
  end
end
