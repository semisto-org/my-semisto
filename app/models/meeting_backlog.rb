# Tasks across editions (Michael, 2026-12-24). « La dernière fois » only showed
# what the PREVIOUS edition had left open: whatever nobody carried forward from
# the one before had silently left the meeting's sight. Here: every task still
# open from every earlier edition of the same type, with the meeting it was
# first noted in, so that opening the meeting starts with sorting them.
#
# A task carried forward counts once, where it lives now; the meeting it started
# from still gives its age. Bounded to the editions THIS viewer sees.
class MeetingBacklog
  # `since`: the edition the task was first noted in. `kept`: already carried
  # into this very meeting.
  Task = Data.define(:action, :since, :kept)

  attr_reader :entry, :viewer

  def self.for(entry:, viewer:) = new(entry: entry, viewer: viewer)

  def initialize(entry:, viewer:)
    @entry = entry
    @viewer = viewer
  end

  # The viewer's own tasks first, then person by person, tasks nobody carries
  # last; oldest first within a person.
  def tasks
    @tasks ||= build.sort_by do |t|
      owner = t.action.owner
      [ owner.nil? ? 2 : (owner.id == viewer&.id ? 0 : 1), owner&.display_name.to_s.downcase, t.since.starts_at, t.action.position, t.action.id ]
    end
  end

  def to_sort = tasks.reject(&:kept)

  def find(action_id) = tasks.find { |t| t.action.id == action_id.to_i }&.action

  # « Tout garder » : what is left to sort all joins this meeting's tasks.
  def keep_all!(by:) = to_sort.map { |t| t.action.carry_forward!(to: entry, by: by) }

  # The ones a person still carries, for the reminder a few days before.
  def tasks_of(user) = to_sort.select { |t| t.action.assignee_ids.include?(user.id) }

  private

  def build
    editions = entry.earlier_meetings(viewer).includes(:recording).index_by(&:id)
    return [] if editions.empty?

    open_actions = MeetingAction.outstanding.where(schedule_entry_id: editions.keys)
                                .includes(:owner, todo_recording: { recordable: :assignees }).to_a
    return [] if open_actions.empty?

    # Every link « carried from » between the editions this viewer sees.
    links = MeetingAction.where(schedule_entry_id: entry.meeting_siblings(viewer).select(:id))
                         .or(MeetingAction.where(schedule_entry_id: entry.id))
                         .where.not(carried_from_id: nil).pluck(:id, :carried_from_id, :schedule_entry_id)
    kept = links.filter_map { |_, from, edition| from if edition == entry.id }.to_set
    moved_on = links.filter_map { |_, from, edition| from unless edition == entry.id }.to_set
    origin = links.to_h { |id, from, _| [ id, from ] }
    edition_of = MeetingAction.where(id: origin.values).pluck(:id, :schedule_entry_id).to_h

    open_actions.reject { |a| moved_on.include?(a.id) }.map do |action|
      Task.new(action: action, since: first_edition(action, origin, edition_of, editions), kept: kept.include?(action.id))
    end
  end

  # Back along the chain, as far as the editions this viewer sees.
  def first_edition(action, origin, edition_of, editions)
    found = editions.fetch(action.schedule_entry_id)
    id = action.id
    seen = Set[id]
    while (id = origin[id]) && seen.add?(id)
      found = editions[edition_of[id]] || found
    end
    found
  end
end
