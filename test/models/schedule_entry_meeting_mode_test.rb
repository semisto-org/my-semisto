require "test_helper"

# Phase 12 T3 — le MODE RÉUNION au modèle (règle spine) : point courant avancé
# à la main par un organisateur, pendant la réunion seulement (ISC-828/D9), et
# présence en direct + présents réels (ISC-819/820).
class ScheduleEntryMeetingModeTest < ActiveSupport::TestCase
  setup do
    @organizer = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @organizer, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    @entry = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                                recordable: ScheduleEntry.new(starts_at: 2.hours.from_now),
                                title: "Semisto Day — automne").recordable
    @entry.designate_organizers!([ @organizer.id ])
    Current.user = @organizer
    @weather = @entry.agenda_items.create!(kind: "point", title: "Météo", duration_minutes: 15, position: 0)
    @pause = @entry.agenda_items.create!(kind: "pause", duration_minutes: 45, position: 1)
    @summary = @entry.agenda_items.create!(kind: "point", title: "Bilan du cursus", duration_minutes: 30, position: 2)
    Current.user = nil
  end

  teardown { Current.user = nil }

  # ── Point courant (ISC-828/D9) ───────────────────────────────────────────────

  test "passer à un point : organisateur + réunion en cours, horodatage posé" do
    assert_raises(ScheduleEntry::MeetingStateError, "hors réunion, pas d'avancement") do
      @entry.move_to_agenda_item!(@weather, @organizer)
    end

    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(@weather, @organizer)
    assert_equal @weather, @entry.reload.current_agenda_item
    assert_not_nil @entry.current_agenda_item_since
  end

  test "seul un organisateur avance — le participant est refusé, rien ne bouge" do
    @entry.start_meeting!(@organizer)
    assert_raises(ScheduleEntry::NotOrganizerError) { @entry.move_to_agenda_item!(@weather, @participant) }
    assert_raises(ScheduleEntry::NotOrganizerError) { @entry.move_to_agenda_item!(@weather, nil) }
    assert_nil @entry.reload.current_agenda_item_id
  end

  test "un point d'un AUTRE événement est refusé" do
    other = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                               recordable: ScheduleEntry.new(starts_at: 3.days.from_now),
                               title: "Autre réunion").recordable
    other.designate_organizers!([ @organizer.id ])
    Current.user = @organizer
    intruder = other.agenda_items.create!(kind: "point", title: "Point intrus", position: 0)
    Current.user = nil

    @entry.start_meeting!(@organizer)
    assert_raises(ScheduleEntry::MeetingStateError) { @entry.move_to_agenda_item!(intruder, @organizer) }
    assert_nil @entry.reload.current_agenda_item_id
  end

  test "« Pause terminée » confirme la pause : elle rejoint les terminés et n'est plus candidate" do
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(@pause, @organizer)

    @entry.finish_current_agenda_item!(@organizer)
    assert @pause.reload.covered_at.present?, "la pause confirmée est terminée"
    assert_equal @organizer, @pause.covered_by
    assert_equal @summary, @entry.reload.current_agenda_item

    # Revenir en arrière ne repasse pas par la pause confirmée.
    @entry.move_to_agenda_item!(@weather, @organizer)
    @entry.finish_current_agenda_item!(@organizer)
    assert_equal @summary, @entry.reload.current_agenda_item
    assert_raises(ArgumentError) { @weather.reload.confirm_pause!(@organizer) }
  end

  test "terminer ce point avance au SUIVANT de l'ODJ (pause comprise), puis libère au bout" do
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(@weather, @organizer)

    @entry.finish_current_agenda_item!(@organizer)
    assert_equal @pause, @entry.reload.current_agenda_item, "le suivant par position — la pause aussi se vit"

    @entry.finish_current_agenda_item!(@organizer)
    assert_equal @summary, @entry.reload.current_agenda_item

    @entry.finish_current_agenda_item!(@organizer)
    assert_nil @entry.reload.current_agenda_item_id, "au bout de l'ODJ, plus de point courant"
    assert_nil @entry.current_agenda_item_since

    assert_raises(ScheduleEntry::MeetingStateError, "sans point courant, rien à terminer") do
      @entry.finish_current_agenda_item!(@organizer)
    end
  end

  test "terminer la réunion libère le point courant" do
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(@summary, @organizer)

    @entry.end_meeting!(@organizer)
    assert_nil @entry.reload.current_agenda_item_id
    assert_nil @entry.current_agenda_item_since
  end

  test "supprimer le point courant nettoie la fiche (id ET depuis-quand)" do
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(@weather, @organizer)

    Current.user = @organizer
    @weather.destroy!
    Current.user = nil

    @entry.reload
    assert_nil @entry.current_agenda_item_id
    assert_nil @entry.current_agenda_item_since
  end

  # ── Présence + présents réels (ISC-819/820) ─────────────────────────────────

  test "un battement rend présent ; la fraîcheur expire après le délai de grâce" do
    assert_equal [], @entry.present_user_ids

    assert @entry.touch_presence!(@participant), "première apparition = affichage changé"
    assert_equal [ @participant.id ], @entry.present_user_ids

    assert_not @entry.touch_presence!(@participant), "battement de croisière = rien à rediffuser"

    travel (ScheduleEntry::PRESENCE_GRACE + 5.seconds) do
      assert_equal [], @entry.present_user_ids, "battement périmé = absent (délai de grâce écoulé)"
      assert @entry.touch_presence!(@participant), "le retour rallume le rond"
    end
  end

  test "présent réel = vu PENDANT la réunion — avant ne compte pas, et la trace survit" do
    @entry.touch_presence!(@participant)
    assert_equal [], @entry.attended_users.pluck(:id), "présent avant la réunion ≠ présent réel"

    # Sa page est ouverte quand la réunion démarre : présent réel dès le démarrage.
    @entry.start_meeting!(@organizer)
    assert_equal [ @participant.id ], @entry.attended_users.pluck(:id)
    assert_not @entry.touch_presence!(@participant), "le battement suivant n'a plus rien à allumer"

    @entry.end_meeting!(@organizer)
    travel (ScheduleEntry::PRESENCE_GRACE + 5.seconds) do
      assert_equal [], @entry.present_user_ids, "le rond s'éteint"
      assert_equal [ @participant.id ], @entry.attended_users.pluck(:id), "la trace, elle, reste"
    end
  end

  test "un battement sans utilisateur ne fait rien" do
    assert_not @entry.touch_presence!(nil)
    assert_equal 0, @entry.meeting_presences.count
  end
end
