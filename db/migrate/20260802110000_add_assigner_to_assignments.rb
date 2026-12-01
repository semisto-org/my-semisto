class AddAssignerToAssignments < ActiveRecord::Migration[8.1]
  # « Stuff I've assigned » — leur écran : « To-dos and cards that YOU ASSIGN to
  # others will show up here. » Le sujet de la phrase est celui qui confie, et
  # nos deux tables de jointure ne gardaient que celui qui reçoit.
  #
  # Rétroactivement, la meilleure vérité disponible est le créateur du recording :
  # dans le formulaire d'une tâche, on écrit et on assigne d'un même geste.
  def up
    add_reference :todo_assignments, :assigner, foreign_key: { to_table: :users }, null: true
    add_reference :card_assignments, :assigner, foreign_key: { to_table: :users }, null: true

    execute <<~SQL
      UPDATE todo_assignments SET assigner_id = recordings.creator_id
      FROM recordings
      WHERE recordings.recordable_type = 'Todo'
        AND recordings.recordable_id = todo_assignments.todo_id
    SQL

    execute <<~SQL
      UPDATE card_assignments SET assigner_id = recordings.creator_id
      FROM recordings
      WHERE recordings.recordable_type = 'Card'
        AND recordings.recordable_id = card_assignments.card_id
    SQL
  end

  def down
    remove_reference :todo_assignments, :assigner
    remove_reference :card_assignments, :assigner
  end
end
