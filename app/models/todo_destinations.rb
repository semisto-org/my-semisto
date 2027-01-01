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

  # The JSON of `lists` for the v2 to-do page: the group of the hub's « Tâches »
  # section carries `collective: true` (its id is the Library's, not a project's).
  def self.serialize(groups)
    groups.map do |g|
      collective = g[:project].is_a?(Library)
      { project: { id: g[:project].id, name: collective ? g[:label] : g[:project].name, collective: collective },
        entries: g[:entries].map { |(label, id)| { id: id, label: label } } }
    end
  end

  # [{ project: Project | Library, entries: [[label, container_id], ...] }, ...]: the
  # hub's « Tâches » section first (for its active members), then projects by name.
  def lists(exclude: nil)
    [ hub_tasks(exclude) ].compact + project_lists(exclude)
  end

  private

  def entries_of(set, exclude)
    lists = set.children.where(recordable_type: "Todolist").without_loose_todolist.active.order(:position, :created_at)
    lists = LibraryAccess.without_closed(lists, @user) if set.bucket.is_a?(Library)
    entries = lists.flat_map { |l| [ [ l.title, l.id ] ] + l.todo_groups.map { |g| [ "#{l.title} › #{g.title}", g.id ] } }
    exclude ? entries.reject { |(_, id)| id == exclude } : entries
  end

  def hub_tasks(exclude)
    return nil unless LibraryAccess.active_member?(@user, @hub)

    set = Library.find_by(hub_id: @hub.id)&.todoset_recording
    return nil unless set&.status == "active"

    entries = entries_of(set, exclude)
    return nil if entries.empty?

    { project: set.bucket, label: set.title, entries: entries }
  end

  def project_lists(exclude)
    Project.accessible_to(@user, @hub).where.not(status: %w[archived trashed]).where(is_template: false)
           .order(:name).filter_map do |project|
      set = project.tools.find_by(kind: "todoset")&.root_recording
      next unless set

      entries = entries_of(set, exclude)
      next if entries.empty?

      { project: project, entries: entries }
    end
  end
end
