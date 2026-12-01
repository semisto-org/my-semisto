# Semisto Experience (2026-10-12) — la coordination lit les fils relais dans
# Academio et peut répondre à un inscrit à la place du formateur. `author` dit
# QUI a écrit un message parti de Terranova vers l'inscrit ; vide pour le
# formateur et pour les messages reçus par email.
class AddAuthorToExperienceMessages < ActiveRecord::Migration[8.1]
  def change
    add_reference :experience_messages, :author, foreign_key: { to_table: :users, on_delete: :nullify }, index: true
  end
end
