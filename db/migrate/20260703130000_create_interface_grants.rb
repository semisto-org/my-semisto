# ISC-202 — InterfaceGrant gouverne l'accès aux shells de la constellation
# (Administratio/Contacto/Conceptio/Academio/In Situ = hub requis ; Planto =
# global, hub null). Projecto n'a PAS de grant (Membership suffit — ISC-203).
class CreateInterfaceGrants < ActiveRecord::Migration[8.1]
  def change
    create_table :interface_grants do |t|
      t.references :user, null: false, foreign_key: true
      t.string :interface, null: false
      t.references :hub, null: true, foreign_key: true
      # Traçabilité réseau (décision 2026-07-02 c) : qui a attribué, depuis quel hub.
      t.references :granted_by, null: true, foreign_key: { to_table: :users }
      t.references :source_hub, null: true, foreign_key: { to_table: :hubs }
      t.timestamps
    end

    add_index :interface_grants, %i[user_id interface hub_id],
              unique: true, name: "index_interface_grants_uniqueness"

    # Invariant de scope au niveau DB (esprit ISC-204) : un grant planto ne porte
    # jamais de hub ; toute autre interface en exige un. Enforced en base pour que
    # le modèle ne soit pas le seul garde-fou.
    reversible do |dir|
      dir.up do
        execute <<~SQL.squish
          ALTER TABLE interface_grants
          ADD CONSTRAINT interface_grants_hub_presence
          CHECK (
            (interface = 'planto' AND hub_id IS NULL)
            OR (interface <> 'planto' AND hub_id IS NOT NULL)
          )
        SQL
      end
      dir.down do
        execute "ALTER TABLE interface_grants DROP CONSTRAINT interface_grants_hub_presence"
      end
    end
  end
end
