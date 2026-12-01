# Michael (2026-10-28) — la Rétrospective parle aussi de « tâches » : la liste
# créée pour ses décisions, « Actions — <titre> », devient « Tâches — <titre> ».
# Seules les listes rattachées à une rétro (`actions_list_id`) et qui portent
# encore le préfixe d'origine sont touchées — une liste renommée à la main reste.
class RenameRetrospectiveActionsLists < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE recordings SET title = 'Tâches — ' || substr(title, length('Actions — ') + 1)
      WHERE id IN (SELECT actions_list_id FROM retrospectives WHERE actions_list_id IS NOT NULL)
        AND title LIKE 'Actions — %'
    SQL
  end

  def down
    execute <<~SQL
      UPDATE recordings SET title = 'Actions — ' || substr(title, length('Tâches — ') + 1)
      WHERE id IN (SELECT actions_list_id FROM retrospectives WHERE actions_list_id IS NOT NULL)
        AND title LIKE 'Tâches — %'
    SQL
  end
end
