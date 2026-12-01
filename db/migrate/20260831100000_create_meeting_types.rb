# Phase 12 T1 (ISC-810) — le TYPE de réunion, par hub : « Semisto Day »,
# « Réunion d'équipe »… C'est lui qui relie les éditions entre elles (liens
# précédent/suivant, et plus tard « La dernière fois »). Référentiel de hub,
# pas un recordable : un type n'a ni auteur, ni fil, ni corbeille — il nomme.
class CreateMeetingTypes < ActiveRecord::Migration[8.1]
  def change
    create_table :meeting_types do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.timestamps
    end
    # Un nom par hub : deux « Semisto Day » dans le même hub seraient le même
    # type écrit deux fois, et les liens entre éditions se perdraient entre eux.
    add_index :meeting_types, [ :hub_id, :name ], unique: true

    # D1 — le type est OPTIONNEL : tout événement reste un événement ordinaire
    # tant qu'on ne lui en pose pas un.
    add_reference :schedule_entries, :meeting_type, foreign_key: true
  end
end
