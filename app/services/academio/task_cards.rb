module Academio
  # THE ACADEMY ACTIVITIES IN « TÂCHES » (Michael, 2027-01-01): each activity has one
  # list of tasks, shown in its own page and here. This reads what a card says of it:
  # how far it is, the two next tasks, what is late, who carries them. The tasks
  # themselves open on the page of the activity; nothing is copied.
  #
  # Which activities: those the person may open (`Project.openable_by`, the door of
  # the page itself) with the tasks tool on, not cancelled, to come or under way;
  # a finished one stays while it has open tasks, for two months.
  class TaskCards
    PREVIEW = 2
    AFTERWARDS = 60.days

    def initialize(user, hub, today: Date.current)
      @user = user
      @hub = hub
      @today = today
    end

    def as_json(*)
      return [] unless Tool.hub_offers?("todoset", @hub) && Tool.hub_offers?("participant_list", @hub)

      sessions = with_page(self.class.current(openable, today: @today, afterwards: AFTERWARDS))
      tasks = tasks_of(sessions)
      cards = sessions.filter_map { |session| card(session, tasks[session.id]) if tasks.key?(session.id) }
      cards.reject { |c| c.delete(:past) && c[:open].zero? }
    end

    # Sessions to come or under way, by first day (undated last), then those that
    # ended less than `afterwards` ago.
    def self.current(sessions, today: Date.current, afterwards: 0.days)
      sessions = sessions.to_a
      Project.preload_academy_session_bounds(sessions)
      live = sessions.reject(&:academy_cancelled?).select { |s| (last = s.academy_last_day).nil? || last >= today - afterwards }
      past, coming = live.partition { |s| past?(s, today) }
      far = Date.new(9999)
      sorted = ->(list) { list.sort_by { |s| [ s.academy_first_day || far, s.name ] } }
      sorted.call(coming) + sorted.call(past)
    end

    def self.past?(session, today) = (last = session.academy_last_day).present? && last < today

    private

    def openable
      Project.openable_by(@user, @hub).active.where(kind: "academy", is_template: false).includes(tools: :root_recording)
    end

    # Without its registrations tool an activity has no page to open.
    def with_page(sessions) = sessions.select { |s| s.training_root&.status == "active" }

    # { project_id => its to-dos }, only for the sessions whose tasks tool is on.
    def tasks_of(sessions)
      roots = sessions.to_h { |s| [ s.id, s.tools.select { |t| t.kind == "todoset" && t.enabled? }.min_by(&:id)&.root_recording ] }
                      .select { |_, root| root&.status == "active" }
      lists = Recording.active.where(recordable_type: "Todolist", parent_id: roots.values.map(&:id)).select(:id)
      groups = Recording.active.where(recordable_type: "TodoGroup", parent_id: lists).select(:id)
      todos = Recording.active.where(recordable_type: "Todo").merge(Recording.where(parent_id: lists).or(Recording.where(parent_id: groups)))
                       .order(:position, :created_at).includes(recordable: :assignees).group_by(&:bucket_id)
      roots.to_h { |project_id, _| [ project_id, todos.fetch(project_id, []) ] }
    end

    def card(session, todos)
      done, open = todos.partition { |t| t.recordable.completed? }
      people = open.flat_map { |t| t.recordable.assignees.to_a }.uniq
      dated = open.select { |t| t.recordable.due_on }.sort_by { |t| t.recordable.due_on }
      {
        id: session.training_root.id,
        project_id: session.id,
        name: session.name,
        from: session.academy_first_day&.iso8601,
        until: session.academy_last_day&.iso8601,
        past: self.class.past?(session, @today),
        open: open.size,
        done: done.size,
        overdue: dated.count { |t| t.recordable.due_on < @today },
        dated: dated.any?,
        mine: people.any? { |p| p.id == @user.id },
        preview: (dated + (open - dated)).first(PREVIEW).map { |t| { id: t.id, title: t.title, due_on: t.recordable.due_on&.iso8601 } },
        people: people.map { |p| { id: p.id, name: p.display_name } }
      }
    end
  end
end
