# Where tasks come from, in one read: { todo_recording_id => { kind:, on: } }.
#   · "workflow": an automatic step of the activity's workflow added it;
#   · "meeting": it was decided in a meeting, `on` is that day (the first one, when
#     the task was carried from meeting to meeting). Only the day is told: the
#     meeting itself may be closed to the reader.
module TodoOrigins
  module_function

  def for(ids)
    return {} if ids.empty?

    decided = MeetingAction.where(todo_recording_id: ids).joins(:schedule_entry).group(:todo_recording_id).minimum("schedule_entries.starts_at")
    origins = decided.transform_values { |at| { kind: "meeting", on: at&.in_time_zone&.to_date&.iso8601 } }
    WorkflowRun.where(todo_recording_id: ids).pluck(:todo_recording_id).each { |id| origins[id] = { kind: "workflow", on: nil } }
    origins
  end
end
