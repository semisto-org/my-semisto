require "test_helper"

# #132 (Basecamp art. 1177) — les rappels respectent les cases dédiées des réglages :
#   - ScheduleReminderJob (événements) ne notifie que les participants ayant coché
#     « Rappels d'événements à venir ».
#   - DeadlineReminderJob (échéances) rappelle J-1 les assignés d'une to-do datée
#     ayant coché « Rappels d'échéances à venir », en réutilisant la spine calme.
class ReminderJobsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
    @assignee = users(:two)
    @project = Project.create!(hub: @hub, name: "Rappels", kind: "circle", creator: @creator)
    @project.project_memberships.create!(user: @creator)
    @project.project_memberships.create!(user: @assignee)
  end

  # ── Événements (ScheduleReminderJob) ───────────────────────────────────────
  def make_event
    schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @creator).root_recording
    entry = Recording.compose!(
      bucket: @project, creator: @creator, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: Time.current + 1.hour, all_day: false,
                                    recurrence: "none", recurrence_role: "standalone"),
      title: "Réunion"
    )
    entry.recordable.participants << @assignee
    entry
  end

  test "un rappel d'événement notifie le participant qui a la case cochée" do
    make_event
    assert_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count }, 1 do
      ScheduleReminderJob.perform_now
    end
  end

  # ISC-1262 (#1255) — UN RAPPEL N'EST PAS UNE AFFORDANCE DE RÉUNION. Une visite
  # de terrain doit prévenir ses participants comme n'importe quel événement : le
  # mode réunion gouverne l'ordre du jour et le compte rendu, jamais le fait
  # qu'on dise aux gens que ça commence demain.
  test "un rappel d'événement part AUSSI hors mode réunion" do
    entry = make_event.recordable
    entry.designate_organizers!([ @creator.id ])
    entry.set_meeting_mode!(false, @creator)

    assert_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count }, 1 do
      ScheduleReminderJob.perform_now
    end
  end

  # #995 — aucun rappel pour une séance d'activité Academy annulée.
  test "un rappel d'événement est tu quand l'activité Academy est annulée" do
    activite = Project.create!(hub: @hub, name: "Cursus", kind: "academy",
                              academy_status: "cancelled", creator: @creator)
    activite.project_memberships.create!(user: @assignee)
    schedule = activite.install_tool!(kind: "schedule", name: "Calendrier", creator: @creator).root_recording
    entry = Recording.compose!(bucket: activite, creator: @creator, parent: schedule,
                               recordable: ScheduleEntry.new(starts_at: Time.current + 1.hour, all_day: false,
                                                             recurrence: "none", recurrence_role: "standalone"),
                               title: "Séance annulée")
    entry.recordable.participants << @assignee

    assert_no_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count } do
      ScheduleReminderJob.perform_now
    end

    activite.update!(academy_status: "confirmed")
    assert_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count }, 1 do
      ScheduleReminderJob.perform_now
    end
  end

  # ISC-1042 (#1161) — le silence d'un événement ANNULÉ. À ne pas confondre avec
  # le cas #995 juste au-dessus : là c'est l'ACTIVITÉ Academy qui est annulée et
  # ses séances disparaissent ; ici c'est l'ÉVÉNEMENT lui-même, qui reste
  # visible partout — seuls les envois se taisent.
  test "un rappel d'événement est tu quand l'ÉVÉNEMENT est annulé, et repart au rétablissement" do
    entry = make_event
    entry.recordable.cancel!(@creator)

    assert_no_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count } do
      ScheduleReminderJob.perform_now
    end

    # Rien à replanifier : le job lit l'état au moment de tourner.
    entry.recordable.reinstate!(@creator)
    assert_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count }, 1 do
      ScheduleReminderJob.perform_now
    end
  end

  test "un rappel d'événement est tu pour un participant qui a décoché la case" do
    make_event
    @assignee.update!(event_reminders: false)
    assert_no_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count } do
      ScheduleReminderJob.perform_now
    end
  end

  # ── Échéances (DeadlineReminderJob) ────────────────────────────────────────
  def make_dated_todo(due_on:, completed: false)
    todoset = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @creator).root_recording
    list = Recording.compose!(bucket: @project, creator: @creator, parent: todoset,
                              recordable: Todolist.new, title: "Liste")
    todo = Recording.compose!(bucket: @project, creator: @creator, parent: list,
                              recordable: Todo.new(due_on: due_on, completed: completed), title: "Planter")
    todo.recordable.assignees << @assignee
    todo
  end

  test "un rappel d'échéance J-1 notifie l'assigné qui a la case cochée" do
    make_dated_todo(due_on: Date.current + 1)
    assert_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count }, 1 do
      DeadlineReminderJob.perform_now
    end
  end

  test "aucun rappel d'échéance pour une to-do dont l'échéance n'est pas demain" do
    make_dated_todo(due_on: Date.current + 5)
    assert_no_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count } do
      DeadlineReminderJob.perform_now
    end
  end

  test "un rappel d'échéance est tu pour un assigné qui a décoché la case" do
    make_dated_todo(due_on: Date.current + 1)
    @assignee.update!(deadline_reminders: false)
    assert_no_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count } do
      DeadlineReminderJob.perform_now
    end
  end

  test "aucun rappel d'échéance pour une to-do déjà terminée" do
    make_dated_todo(due_on: Date.current + 1, completed: true)
    assert_no_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count } do
      DeadlineReminderJob.perform_now
    end
  end

  # ── ISC-132 : les CARTES datées passent par le même rappel ──────────────────
  def make_dated_card(due_on:, done: false)
    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @creator).root_recording
    cols = table.children.where(recordable_type: "CardColumn").active.includes(:recordable).to_a
    column = done ? cols.find { |c| c.recordable.done? } : cols.find { |c| c.recordable.triage? }
    card = Recording.compose!(bucket: @project, creator: @creator, parent: column,
                              recordable: Card.new(due_on: due_on), title: "Livrer le grillage")
    card.recordable.assignees << @assignee
    card
  end

  test "une CARTE datée J-1 rappelle son assigné, par le même mécanisme (ISC-132)" do
    make_dated_card(due_on: Date.current + 1)
    assert_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count }, 1 do
      DeadlineReminderJob.perform_now
    end
  end

  test "aucun rappel pour une carte dont l'échéance n'est pas demain (ISC-132)" do
    make_dated_card(due_on: Date.current + 5)
    assert_no_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count } do
      DeadlineReminderJob.perform_now
    end
  end

  test "aucun rappel pour une carte déjà en colonne « Terminé » (ISC-132/122)" do
    make_dated_card(due_on: Date.current + 1, done: true)
    assert_no_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count } do
      DeadlineReminderJob.perform_now
    end
  end

  test "le rappel de carte respecte la case décochée de l'assigné (ISC-132)" do
    make_dated_card(due_on: Date.current + 1)
    @assignee.update!(deadline_reminders: false)
    assert_no_difference -> { Notification.where(recipient: @assignee, kind: "reminder").count } do
      DeadlineReminderJob.perform_now
    end
  end
end
