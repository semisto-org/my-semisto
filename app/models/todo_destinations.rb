# Where a to-do can go when it is moved or copied: every project of the hub the
# person can write to (`Project.accessible_to`) that has a To-dos tool, with its
# active lists and their groups (« Liste › Groupe »). Archived projects and
# templates are not destinations. The system list of loose
# to-dos is never offered: moving "out of every list" is not a gesture, in v1
# as in Basecamp.
#
# Moved out of `TodosetsHelper#list_destinations` so that the v1 line menu and
# the v2 to-do page read the same list. Move leaves the current container out
# (`exclude:`); copy offers it.
class TodoDestinations
  def initialize(user, hub)
    @user = user
    @hub = hub
  end

  # [{ project: Project, entries: [[label, container_id], ...] }, ...], by project name.
  def lists(exclude: nil)
    Project.accessible_to(@user, @hub).where.not(status: %w[archived trashed]).where(is_template: false)
           .order(:name).filter_map do |project|
      set = project.tools.find_by(kind: "todoset")&.root_recording
      next unless set

      lists = set.children.where(recordable_type: "Todolist").without_loose_todolist.active.order(:position, :created_at)
      entries = lists.flat_map { |l| [ [ l.title, l.id ] ] + l.todo_groups.map { |g| [ "#{l.title} › #{g.title}", g.id ] } }
      entries = entries.reject { |(_, id)| id == exclude } if exclude
      next if entries.empty?

      { project: project, entries: entries }
    end
  end
end
