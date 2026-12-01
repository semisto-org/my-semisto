# Les commentaires de la base botanique passent en texte riche : un retour de
# terrain se raconte avec une photo de la plante à trois ans, une liste de
# constats, un lien vers une source.
#
# ActionText porte déjà les pièces jointes et l'éditeur du reste de l'app — on
# réutilise la spine plutôt que d'écrire un stockage d'images parallèle.
#
# Les commentaires déjà écrits sont transportés tels quels dans le corps riche :
# ils sont peu nombreux mais ce sont des paroles de membres, on n'en perd aucune.
class MovePlantCommentsToRichText < ActiveRecord::Migration[8.1]
  def up
    return unless column_exists?(:plant_comments, :body)

    execute(<<~SQL.squish)
      INSERT INTO action_text_rich_texts (name, body, record_type, record_id, created_at, updated_at)
      SELECT 'rich_body',
             '<div>' || replace(replace(replace(body, '&', '&amp;'), '<', '&lt;'), '>', '&gt;') || '</div>',
             'Plant::Comment', id, created_at, updated_at
      FROM plant_comments
      WHERE body IS NOT NULL AND body <> ''
        AND NOT EXISTS (
          SELECT 1 FROM action_text_rich_texts r
          WHERE r.record_type = 'Plant::Comment' AND r.record_id = plant_comments.id AND r.name = 'rich_body'
        )
    SQL

    # La colonne texte reste, désormais nullable : elle garde l'original brut et
    # sert de filet si la conversion devait être rejouée.
    change_column_null :plant_comments, :body, true
  end

  def down
    change_column_null :plant_comments, :body, false
  end
end
