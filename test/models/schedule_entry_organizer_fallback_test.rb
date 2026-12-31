require "test_helper"

# #1010 — SANS ORGANISATEUR DÉSIGNÉ, QUI FAIT AUTORITÉ ?
#
# Le défaut, mesuré en prod le 2026-09-01 : sur 1084 événements passés, 1082
# n'ont AUCUN organisateur désigné. Tous les gestes de réunion étant gardés aux
# organisateurs, personne ne pouvait rien y faire — y compris « Cette réunion a
# eu lieu », écrit exprès pour rattraper ces réunions-là. La porte d'entrée de
# toute la feature était fermée à clé, et la clé n'existait pas.
#
# La règle que ce banc fige : tant que personne n'est désigné, le CRÉATEUR de
# l'événement et les ADMINS du hub font autorité. Dès qu'un seul organisateur
# est désigné, la règle d'origine reprend SEULE — les organisateurs, et eux
# seuls, même si le créateur n'en fait pas partie. Un repli, pas un
# élargissement : il s'éteint de lui-même au premier organisateur nommé.
class ScheduleEntryOrganizerFallbackTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)      # admin du hub (fixture memberships one_wallonie)
    @creator = users(:two)   # simple membre du hub — c'est tout l'intérêt
    @third_party = User.create!(email_address: "tiers@example.com", password: "password", full_name: "Tiers")
    @hub.memberships.create!(user: @third_party, role: "member")

    # `all_access` : les trois lecteurs voient la fiche. La question posée ici
    # n'est PAS « qui a accès » — elle est « qui compte comme organisateur »
    # parmi ceux qui ont déjà accès.
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                              creator: @admin, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @admin).root_recording
  end

  # L'événement typique de prod : PASSÉ, jamais démarré, sans aucun organisateur.
  def evenement(creator: @creator, starts_at: 15.days.ago.change(hour: 18), ends_at: 15.days.ago.change(hour: 20))
    Recording.compose!(bucket: @project, creator: creator, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at),
                       title: "CA du 17 août").recordable
  end

  # ── Le repli, quand personne n'est désigné ──────────────────────────────────

  test "sans aucun organisateur désigné, le créateur de l'événement fait autorité" do
    entry = evenement

    assert_empty entry.organizer_ids, "c'est le cas de 1082 événements passés sur 1084 en prod"
    assert entry.organized_by?(@creator)
    assert entry.agenda_editable_by?(@creator), "l'ordre du jour suit la même notion, pas une seconde"

    entry.record_past_meeting!(@creator)
    assert entry.meeting_ended?, "le geste de rattrapage rattrape enfin quelque chose"
  end

  test "sans aucun organisateur désigné, les admins du hub font autorité" do
    entry = evenement

    assert entry.organized_by?(@admin)
    entry.record_past_meeting!(@admin)
    assert entry.meeting_ended?
  end

  test "sans organisateur, un tiers qui a accès mais n'est ni créateur ni admin ne peut pas" do
    entry = evenement

    assert_not entry.organized_by?(@third_party)
    assert_not entry.agenda_editable_by?(@third_party)
    assert_raises(ScheduleEntry::NotOrganizerError) { entry.record_past_meeting!(@third_party) }
    assert_nil entry.reload.meeting_started_at
  end

  test "le repli ne fait autorité de personne quand l'événement n'a pas de recording" do
    orphaned = ScheduleEntry.new(starts_at: 1.day.ago)

    assert_not orphaned.organized_by?(@creator), "sans recording on ne sait ni qui a créé ni quel hub"
  end

  test "Nova est exclue du repli, même quand son jeton a composé l'événement" do
    entry = evenement(creator: User.nova)

    assert_not entry.organized_by?(User.nova),
      "une IA ne s'engage pas et ne reçoit pas de rappel J-5 — comme pour `designatable_ids`"
  end

  # ── Dès qu'un organisateur est désigné, la règle d'origine reprend seule ────

  test "avec un organisateur désigné, le créateur qui n'organise pas ne peut plus" do
    entry = evenement
    entry.designate_organizers!([ @third_party.id ])

    assert entry.organized_by?(@third_party)
    assert_not entry.organized_by?(@creator), "le repli s'éteint au premier organisateur nommé"
    assert_not entry.agenda_editable_by?(@creator)
    assert_raises(ScheduleEntry::NotOrganizerError) { entry.record_past_meeting!(@creator) }
    assert_nil entry.reload.meeting_started_at
  end

  test "avec un organisateur désigné, un admin du hub qui n'organise pas ne peut plus" do
    entry = evenement
    entry.designate_organizers!([ @third_party.id ])

    assert_not entry.organized_by?(@admin)
    assert_raises(ScheduleEntry::NotOrganizerError) { entry.record_past_meeting!(@admin) }
  end

  test "retirer le dernier organisateur rallume le repli — et en désigner un le rééteint" do
    entry = evenement
    entry.designate_organizers!([ @third_party.id ])
    assert_not entry.organized_by?(@creator)

    entry.designate_organizers!([])
    assert entry.organized_by?(@creator), "personne n'est désigné : l'événement redevient rattrapable"

    entry.designate_organizers!([ @third_party.id ])
    assert_not entry.organized_by?(@creator)
  end

  test "personne n'est jamais organisateur par repli : la liste désignée reste vide" do
    entry = evenement
    assert entry.organized_by?(@creator)

    assert_empty entry.reload.organizer_ids,
      "le repli répond à une question, il ne désigne personne — le badge « organise » ne ment pas"
  end

  test "sans utilisateur, jamais" do
    assert_not evenement.organized_by?(nil)
  end

  # ── Les autres gestes passent par la MÊME notion (une seule, un seul endroit)

  test "le repli ouvre aussi le démarrage, l'ordre du jour et le compte rendu" do
    upcoming = evenement(starts_at: 2.days.from_now, ends_at: 2.days.from_now + 2.hours)

    upcoming.start_meeting!(@creator)
    assert upcoming.meeting_running?

    Current.user = @creator
    point = upcoming.agenda_items.create!(title: "Budget 2027")
    upcoming.move_to_agenda_item!(point, @creator)
    assert_equal point.id, upcoming.reload.current_agenda_item_id

    upcoming.end_meeting!(@creator)
    assert_nothing_raised { upcoming.request_minutes!(@creator) }
  ensure
    Current.user = nil
  end
end
