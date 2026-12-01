# T8 Réunions (ISC-831, #997) — les ACTIONS OUBLIÉES : ce que Nova a lu dans la
# matière de la réunion (ordre du jour, notes, actions, fil, transcript) et qui
# ressemble à un engagement pris SANS avoir été noté au relevé.
#
# Une table à part, et non une colonne « suggérée » sur `meeting_actions` : le
# relevé est ce que l'équipe a décidé de retenir, et rien ne doit s'y ajouter
# tout seul. Une suggestion vit à côté, se lit, s'accepte ou s'écarte — même
# régime que `plant_suggestions` (ISC-803), pour la même raison : l'IA propose,
# l'humain engage.
#
# `quote` porte la PREUVE — la phrase de la matière qui a fait dire à Nova que
# l'engagement a été pris. Sans elle, « On avait dit que… » est invérifiable.
# `meeting_action_id` garde le lien vers la ligne née de l'acceptation ; il
# s'efface si celle-ci est supprimée (la suggestion redevient une trace, pas un
# obstacle à la suppression).
class CreateMeetingActionSuggestions < ActiveRecord::Migration[8.1]
  def change
    create_table :meeting_action_suggestions do |t|
      t.references :schedule_entry, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.text :body, null: false
      t.text :quote
      t.string :status, null: false, default: "pending"
      t.references :meeting_action, foreign_key: { on_delete: :nullify }
      t.references :resolved_by, foreign_key: { to_table: :users }
      t.datetime :resolved_at
      t.timestamps
    end
    # L'index qui sert LA lecture de l'écran : les suggestions d'un événement,
    # celles qui attendent d'abord.
    add_index :meeting_action_suggestions, [ :schedule_entry_id, :status ]
  end
end
