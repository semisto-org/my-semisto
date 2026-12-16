# Le résumé d'un compte rendu (`recap_summary`, ~150 mots) se lit désormais dans
# le panneau de l'Agenda, en tête de la page de l'événement et sur la page du
# type de réunion (Michael, 2026-12-16). Une personne peut le corriger à la
# main : sa retouche se signe ici, et la routine quotidienne qui écrit les
# résumés ne l'écrase plus ensuite.
class AddHandEditToRecapSummaries < ActiveRecord::Migration[8.1]
  def change
    add_reference :schedule_entries, :recap_summary_edited_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: true
    add_column :schedule_entries, :recap_summary_edited_at, :datetime
  end
end
