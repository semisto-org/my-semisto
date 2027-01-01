# Turning a to-do list into a group of another list, and a group back into a
# list. Both gestures keep the SAME recording: only its recordable changes
# (Todolist ⇄ TodoGroup) and its parent. Its title, its to-dos (open and
# completed), their comments, the list's own comments, subscriptions and
# history all stay attached, because they hang on the recording.
#
# A group cannot hold groups: when a list becomes a group, the groups it had
# move to the destination list, right after it. Its description is lost (a
# group carries only a title), the screen says so before confirming.
module TodoRegrouping
  class Refused < StandardError; end

  module_function

  # `list` and `into` are Todolist recordings of the same To-dos tool.
  def demote!(list, into:, actor:)
    raise Refused, "only a to-do list becomes a group" unless list.recordable_type == "Todolist"
    raise Refused, "the destination must be a to-do list" unless into.recordable_type == "Todolist"
    raise Refused, "a list cannot become a group of itself" if into.id == list.id
    raise Refused, "the loose to-dos are not a list" if list.recordable.loose || into.recordable.loose
    raise Refused, "a mini-project does not become a group" if list.recordable.mini_project
    raise Refused, "only active lists" unless list.status == "active" && into.status == "active"
    raise Refused, "both lists must belong to the same To-dos tool" unless list.parent_id == into.parent_id

    former = list.recordable
    Recording.transaction do
      groups = list.children.where(recordable_type: "TodoGroup").where.not(status: "trashed").order(:position, :created_at).to_a
      list.update!(recordable: TodoGroup.new, parent: into, position: into.landing_position_for("TodoGroup"))
      groups.each { |g| g.update!(parent: into, position: into.landing_position_for("TodoGroup")) }
      Todolist.find_by(id: former.id)&.destroy!
      # The group follows the access of the list it joins, like its to-dos.
      TodolistGroupGrant.where(recording_id: list.id).delete_all
      TodolistAudience.withdraw_from_outsiders!(into) if into.bucket.is_a?(Library) && LibraryAccess.restricted_carrier(into)
      list.record_event!(actor: actor, action: "moved", details: { "to" => "group", "todolist_id" => into.id })
    end
    list
  end

  # `group` is a TodoGroup recording: it becomes a list of the same tool, at
  # the foot of the lists.
  def promote!(group, actor:)
    raise Refused, "only a group becomes a list" unless group.recordable_type == "TodoGroup"
    raise Refused, "only an active group" unless group.status == "active"

    todoset = group.ancestor_todoset
    raise Refused, "the group is not in a To-dos tool" if todoset.nil?

    former = group.recordable
    departure = group.parent_id
    source = group.parent
    Recording.transaction do
      group.update!(recordable: Todolist.new, parent: todoset, position: todoset.landing_position_for("Todolist"))
      TodoGroup.find_by(id: former.id)&.destroy!
      # Out of a restricted list, the new list stays restricted.
      TodolistAudience.copy!(source, group)
      group.record_event!(actor: actor, action: "moved", details: { "to" => "list", "from_todolist_id" => departure })
    end
    group
  end
end
