# 7b.4-V1 / ISC-507 (D15) — le Concept absorbe le Plan.
#
# Le Concept est la scène cartographique du projet design : fond (l'image du
# Plan), calibration d'échelle (ISC-496, posée plus tard — les colonnes existent
# dès maintenant), et bientôt patches, composition et éléments WASPA. Chaque
# Plan existant devient une scène Concept SUR LE MÊME Recording : les marqueurs
# (enfants), commentaires, événements et abonnements suivent sans être touchés ;
# seuls l'attachement ActiveStorage et les LegacyRef sont re-pointés.
class AbsorbPlanIntoConcept < ActiveRecord::Migration[8.1]
  def up
    create_table :concepts do |t|
      # Données du calage 3 points (ISC-496) : points cliqués + distances réelles.
      t.jsonb :calibration, null: false, default: {}
      # Étendue réelle du fond une fois calé. Les deux présentes = scène calée ;
      # les coordonnées restent normalisées 0..1, la conversion en m² passe par là.
      t.decimal :width_m, precision: 10, scale: 2
      t.decimal :height_m, precision: 10, scale: 2
      t.timestamps
    end

    create_table :patches do |t|
      t.string :name, null: false
      t.string :color, null: false, default: "#5b5781"
      t.string :state, null: false, default: "sketch"
      # Sommets du polygone en coordonnées normalisées 0..1 : [[x,y], …].
      t.jsonb :vertices, null: false, default: []
      t.timestamps
    end

    create_table :patch_items do |t|
      t.bigint :palette_item_id, null: false
      # D5 — la quantité est la saisie maître ; la densité se calcule.
      t.integer :quantity, null: false, default: 0
      t.timestamps
      t.index :palette_item_id
    end
    add_foreign_key :patch_items, :palette_items

    create_table :canvas_features do |t|
      t.string :kind, null: false
      t.string :name, null: false, default: ""
      # { "points" => [[x,y], …] } normalisés — polygone (eau), polyligne (accès),
      # point unique (structure, faune).
      t.jsonb :geometry, null: false, default: {}
      t.timestamps
    end

    say_with_time "Plans → Concepts (recordings, attachements, LegacyRef)" do
      execute(<<~SQL)
        CREATE TEMP TABLE plan_concept_map AS
        SELECT p.id AS plan_id,
               nextval(pg_get_serial_sequence('concepts', 'id')) AS concept_id,
               p.created_at, p.updated_at
        FROM plans p;

        INSERT INTO concepts (id, calibration, created_at, updated_at)
        SELECT concept_id, '{}'::jsonb, created_at, updated_at FROM plan_concept_map;

        UPDATE recordings r SET recordable_type = 'Concept', recordable_id = m.concept_id
        FROM plan_concept_map m
        WHERE r.recordable_type = 'Plan' AND r.recordable_id = m.plan_id;

        UPDATE active_storage_attachments a SET record_type = 'Concept', record_id = m.concept_id
        FROM plan_concept_map m
        WHERE a.record_type = 'Plan' AND a.record_id = m.plan_id;

        UPDATE legacy_refs l SET new_type = 'Concept', new_id = m.concept_id
        FROM plan_concept_map m
        WHERE l.new_type = 'Plan' AND l.new_id = m.plan_id;

        DROP TABLE plan_concept_map;
      SQL
    end

    drop_table :plans
  end

  def down
    create_table :plans do |t|
      t.timestamps
    end

    execute(<<~SQL)
      CREATE TEMP TABLE concept_plan_map AS
      SELECT c.id AS concept_id,
             nextval(pg_get_serial_sequence('plans', 'id')) AS plan_id,
             c.created_at, c.updated_at
      FROM concepts c;

      INSERT INTO plans (id, created_at, updated_at)
      SELECT plan_id, created_at, updated_at FROM concept_plan_map;

      UPDATE recordings r SET recordable_type = 'Plan', recordable_id = m.plan_id
      FROM concept_plan_map m
      WHERE r.recordable_type = 'Concept' AND r.recordable_id = m.concept_id;

      UPDATE active_storage_attachments a SET record_type = 'Plan', record_id = m.plan_id
      FROM concept_plan_map m
      WHERE a.record_type = 'Concept' AND a.record_id = m.concept_id;

      UPDATE legacy_refs l SET new_type = 'Plan', new_id = m.plan_id
      FROM concept_plan_map m
      WHERE l.new_type = 'Concept' AND l.new_id = m.concept_id;

      DROP TABLE concept_plan_map;
    SQL

    # Les patches/compositions/éléments créés depuis la bascule n'ont pas
    # d'équivalent Plan : un rollback les abandonne, c'est assumé et documenté.
    drop_table :canvas_features
    drop_table :patch_items
    drop_table :patches
    drop_table :concepts
  end
end
