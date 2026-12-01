# #1325 (ISC-1372) — LE FOND UNIQUE DEVIENT LE PREMIER DE SA LISTE.
#
# Chaque scène qui portait une image reçoit un `ConceptBackground` « Fond de plan »
# qui devient son fond par défaut. L'image n'est PAS recopiée : on DÉPLACE la ligne
# `active_storage_attachments` vers le nouveau receveur, si bien que le blob, ses
# métadonnées analysées ET ses variantes déjà calculées (les `variant_records` sont
# indexés sur le BLOB, pas sur l'attachement) survivent intacts. Une ortho de 72 Mo
# ne se re-télécharge ni ne se re-convertit.
#
# En SQL, sans modèle : une migration qui dépend des classes de l'app casse à la
# première renommée — et celle-ci déplace justement des attachements dont le nom de
# classe est écrit en base.
#
# Réversible : `down` rend l'attachement à `Concept` et vide la liste. Les colonnes
# `concepts.background_rotation`, `background_tiles` et `geo->'drone'` ne sont PAS
# effacées par `up` — elles restent telles quelles, ce qui rend le retour exact
# sans avoir à les reconstruire. Elles ne sont simplement plus lues par le code.
class MigrateConceptBackgroundToList < ActiveRecord::Migration[8.1]
  # Le nom donné au fond hérité. Français, comme tout ce que lit l'utilisateur.
  DEFAULT_NAME = "Fond de plan".freeze

  def up
    self.class.migrate!
  end

  def down
    self.class.rollback!
  end

  # Le déplacement, appelable seul : c'est ce qui se teste. Idempotent — une scène
  # qui a déjà son fond dans la liste n'a plus d'attachement `background` à prendre.
  def self.migrate!(connection = ActiveRecord::Base.connection)
    connection.execute(<<~SQL.squish)
      INSERT INTO concept_backgrounds
             (concept_id, name, position, rotation, pose, tiles, drone, created_at, updated_at)
      SELECT c.id,
             #{connection.quote(DEFAULT_NAME)},
             0,
             c.background_rotation,
             '{}'::jsonb,
             c.background_tiles,
             COALESCE(c.geo -> 'drone', '{}'::jsonb),
             NOW(), NOW()
        FROM concepts c
        JOIN active_storage_attachments a
          ON a.record_type = 'Concept' AND a.record_id = c.id AND a.name = 'background'
       WHERE NOT EXISTS (SELECT 1 FROM concept_backgrounds b WHERE b.concept_id = c.id)
    SQL

    move_attachment!(connection, from: "background", to: "image")
    move_attachment!(connection, from: "background_pyramid", to: "pyramid")

    connection.execute(<<~SQL.squish)
      UPDATE concepts
         SET default_background_id = b.id
        FROM concept_backgrounds b
       WHERE b.concept_id = concepts.id
         AND concepts.default_background_id IS NULL
    SQL
  end

  def self.rollback!(connection = ActiveRecord::Base.connection)
    connection.execute("UPDATE concepts SET default_background_id = NULL")
    give_attachment_back!(connection, from: "image", to: "background")
    give_attachment_back!(connection, from: "pyramid", to: "background_pyramid")
    connection.execute("DELETE FROM concept_backgrounds")
  end

  # Une scène n'a qu'un fond à déplacer (c'est tout le défaut qu'on corrige) : la
  # jointure sur `concept_id` est donc sans ambiguïté à cet instant précis.
  def self.move_attachment!(connection, from:, to:)
    connection.execute(<<~SQL.squish)
      UPDATE active_storage_attachments a
         SET record_type = 'ConceptBackground', record_id = b.id, name = #{connection.quote(to)}
        FROM concept_backgrounds b
       WHERE a.record_type = 'Concept'
         AND a.name = #{connection.quote(from)}
         AND a.record_id = b.concept_id
    SQL
  end

  def self.give_attachment_back!(connection, from:, to:)
    connection.execute(<<~SQL.squish)
      UPDATE active_storage_attachments a
         SET record_type = 'Concept', record_id = b.concept_id, name = #{connection.quote(to)}
        FROM concept_backgrounds b
       WHERE a.record_type = 'ConceptBackground'
         AND a.name = #{connection.quote(from)}
         AND a.record_id = b.id
    SQL
  end

  private_class_method :move_attachment!, :give_attachment_back!
end
