# #649 — le groupe passe d'ATTRIBUT (`Todo#group_name`) à ENTITÉ (`TodoGroup`).
#
# Cette migration convertit ce qui existe : pour chaque liste, chaque valeur
# distincte de `group_name` devient un `TodoGroup` enfant de la liste, et les
# tâches concernées y sont re-parentées. Puis la colonne part — deux sources de
# vérité pour la même chose finissent toujours par diverger, et c'est justement
# ce qu'on vient de trancher.
#
# `down` reconstruit la colonne À PARTIR des groupes et remet les tâches sous
# leur liste : le voyage est réversible dans les deux sens, ce qui est la seule
# raison acceptable de laisser tomber une colonne qui portait de la donnée.
#
# Écrite en SQL sur les tables, sans les modèles : une migration doit survivre à
# la disparition d'un modèle qu'elle nomme.
class ConvertTodoGroupNamesToEntities < ActiveRecord::Migration[8.1]
  def up
    groupes = select_all(<<~SQL).to_a
      SELECT r.parent_id AS list_id, t.group_name AS name,
             MIN(r.created_at) AS first_seen, MIN(b.bucket_id) AS bucket_id, MIN(b.creator_id) AS creator_id
      FROM recordings r
      JOIN todos t ON t.id = r.recordable_id AND r.recordable_type = 'Todo'
      JOIN recordings b ON b.id = r.parent_id AND b.recordable_type = 'Todolist'
      WHERE t.group_name IS NOT NULL AND t.group_name <> ''
      GROUP BY r.parent_id, t.group_name
    SQL

    groupes.each do |g|
      groupe_id = insert_group(g)
      execute(<<~SQL)
        UPDATE recordings SET parent_id = #{groupe_id}
        WHERE recordable_type = 'Todo' AND parent_id = #{g["list_id"].to_i}
          AND recordable_id IN (SELECT id FROM todos WHERE group_name = #{quote(g["name"])})
      SQL
    end

    remove_column :todos, :group_name
  end

  def down
    add_column :todos, :group_name, :string

    select_all(<<~SQL).to_a.each do |g|
      SELECT id, parent_id, title FROM recordings WHERE recordable_type = 'TodoGroup'
    SQL
      execute(<<~SQL)
        UPDATE todos SET group_name = #{quote(g["title"])}
        WHERE id IN (SELECT recordable_id FROM recordings
                     WHERE recordable_type = 'Todo' AND parent_id = #{g["id"].to_i})
      SQL
      execute("UPDATE recordings SET parent_id = #{g['parent_id'].to_i} WHERE recordable_type = 'Todo' AND parent_id = #{g['id'].to_i}")
    end

    execute("DELETE FROM todo_groups WHERE id IN (SELECT recordable_id FROM recordings WHERE recordable_type = 'TodoGroup')")
    execute("DELETE FROM recordings WHERE recordable_type = 'TodoGroup'")
  end

  private

  # Le groupe naît avec les traits de sa liste (bucket, créateur) et la date de
  # sa PREMIÈRE tâche : il a toujours existé, on ne faisait que ne pas savoir le
  # nommer.
  def insert_group(g)
    todo_group_id = insert_returning_id("INSERT INTO todo_groups (created_at, updated_at) VALUES (NOW(), NOW()) RETURNING id")
    insert_returning_id(<<~SQL)
      INSERT INTO recordings (bucket_id, creator_id, parent_id, recordable_type, recordable_id, title, status, created_at, updated_at)
      VALUES (#{g["bucket_id"].to_i}, #{g["creator_id"].to_i}, #{g["list_id"].to_i}, 'TodoGroup', #{todo_group_id},
              #{quote(g["name"])}, 'active', #{quote(g["first_seen"])}, NOW())
      RETURNING id
    SQL
  end

  def insert_returning_id(sql) = select_value(sql).to_i
end
