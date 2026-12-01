# ISC-1546 (Phase 16) — « signaler une dépense prévue » depuis la lentille
# Finances : la dépense est ATTRIBUÉE à la personne qui l'a signalée. C'est ce
# qui lui permet de la retirer tant qu'elle n'est pas passée en traitement, et
# ce qui dit aux personnes qui tiennent les comptes à qui poser la question.
#
# Nullable : toutes les dépenses saisies dans Administratif, importées de
# Billit ou du legacy n'ont pas d'auteur « demandeur », et n'en auront pas.
# `on_delete: :nullify` : une personne qui quitte le hub ne fait pas tomber
# les dépenses qu'elle avait signalées.
class AddRequestedByToExpenses < ActiveRecord::Migration[8.1]
  def change
    add_reference :expenses, :requested_by, foreign_key: { to_table: :users, on_delete: :nullify }, null: true
  end
end
