# Where a task made from somewhere else may go (an email, a contact's card): to
# oneself, to the tasks of the collective, or to a project one may write in.
# Shared by « Créer une tâche » in Mail and the next action of a contact.
class TaskPlaces
  MINE = "mine"

  class Refused < StandardError; end

  def initialize(user, hub)
    @user = user
    @hub = hub
  end

  def places
    lists = MeetingAction.hub_task_lists(@user, @hub).map { |list, _| { value: "list:#{list.id}", name: list.title, kind: "collective" } }
    projects = Project.task_targets_for(@user, @hub).map { |p| { value: "project:#{p.id}", name: p.name, kind: "project" } }
    [ { value: MINE, name: nil, kind: "mine" }, *lists, *projects ]
  end

  # Who may be given a task there; nobody else than oneself for a reminder.
  def people(place)
    place == MINE ? [] : list_at(place) { |bucket| bucket }.assignable_users.map { |u| { id: u.id, name: u.full_name } }
  end

  # The task, as { recording: } or { personal_reminder: }.
  def make!(title:, place:, notes:, due_on: nil, assignee_id: nil)
    attributes = { title: title.to_s.squish.truncate(PersonalReminder::TITLE_MAX), due_on: due_on.presence, notes: notes }
    return { personal_reminder: PersonalReminder.create!(user: @user, hub: @hub, **attributes) } if place == MINE

    list = list_at(place) { |bucket, target| target || bucket.tools.enabled.find_by!(kind: "todoset").root_recording.loose_todolist!(creator: @user) }
    { recording: TodoComposer.add!(list, creator: @user, attrs: attributes.merge(assignee_ids: [ assignee_id ])) }
  end

  private

  # The bucket, and the list when the place names one. Read again in what is
  # offered: an id made up leads nowhere.
  def list_at(place)
    kind, id = place.to_s.split(":", 2)
    case kind
    when "project"
      project = Project.task_targets_for(@user, @hub).find_by(id: id) or raise Refused
      yield project, nil
    when "list"
      list = MeetingAction.hub_task_lists(@user, @hub).map(&:first).find { |l| l.id == id.to_i } or raise Refused
      yield list.bucket, list
    else raise Refused
    end
  end
end
