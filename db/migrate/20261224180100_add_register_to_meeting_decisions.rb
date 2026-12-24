# The register of decisions (Michael, 2026-12-24): a decision has someone who
# carries it, a pole, and the one that replaced it when the team changed its
# mind. `dismissed_at` marks a line of the minutes that was no decision at all:
# it stays out of the register instead of coming back at every reading.
class AddRegisterToMeetingDecisions < ActiveRecord::Migration[8.1]
  def change
    add_reference :meeting_decisions, :owner, foreign_key: { to_table: :users, on_delete: :nullify }
    add_reference :meeting_decisions, :pole, foreign_key: { on_delete: :nullify }
    add_reference :meeting_decisions, :superseded_by, foreign_key: { to_table: :meeting_decisions, on_delete: :nullify }
    add_column :meeting_decisions, :dismissed_at, :datetime
    # The line of the minutes this decision was recorded from, as it was written:
    # rewording the decision must not bring the line back beside it.
    add_column :meeting_decisions, :minutes_line, :text
  end
end
