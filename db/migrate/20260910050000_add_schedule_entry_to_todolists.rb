# ISC-1054 (#1167) — LA LISTE DE RÉUNION, retrouvée par la machine.
#
# Le titre « <Nom de la réunion> — <date> » sert à l'humain ; il ne peut pas
# servir de clé : renommer la liste à la main la rendrait introuvable, et deux
# éditions du même jour se marcheraient dessus. La colonne porte le lien réel.
#
# Nullable, et de loin : l'immense majorité des listes n'est pas née d'une
# réunion. Unique LÀ OÙ ELLE EST POSÉE (index partiel) — une réunion n'a qu'une
# liste, et c'est cette contrainte qui rend `meeting_todolist!` idempotent même
# quand deux personnes créent une action à la même seconde.
class AddScheduleEntryToTodolists < ActiveRecord::Migration[8.1]
  def change
    add_reference :todolists, :schedule_entry, null: true, index: false,
                  foreign_key: { on_delete: :nullify }
    add_index :todolists, :schedule_entry_id, unique: true, where: "schedule_entry_id IS NOT NULL",
              name: "index_todolists_on_schedule_entry_id_unique"
  end
end
