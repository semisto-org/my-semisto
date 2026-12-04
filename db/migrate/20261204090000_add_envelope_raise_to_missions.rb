# Who last enlarged a mission's hours envelope, and what it was before.
# Nobody reviews their own Semos hours: an envelope a person enlarges must not
# cover that person's own hours (security review of #206). The nightly control
# measures the raiser's own lines against the envelope before the raise.
class AddEnvelopeRaiseToMissions < ActiveRecord::Migration[8.1]
  def change
    add_reference :missions, :envelope_raised_by, foreign_key: { to_table: :users, on_delete: :nullify }, null: true
    add_column :missions, :envelope_before_raise, :decimal, precision: 7, scale: 2
  end
end
