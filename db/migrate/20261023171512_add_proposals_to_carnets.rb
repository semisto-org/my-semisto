# 2026-10-23 — Carnets, phase 2 : un membre PROPOSE son carnet depuis My
# Semisto. La proposition est un brouillon qui porte son proposant ; les admins
# la mettent en ligne, ou la déclinent avec un mot pour lui.
class AddProposalsToCarnets < ActiveRecord::Migration[8.1]
  def change
    add_reference :carnets, :proposed_by, foreign_key: { to_table: :members }
    add_column :carnets, :declined_at, :datetime
    add_column :carnets, :decline_note, :text
  end
end
