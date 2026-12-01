# Academy (2026-10-09) — LA QUESTION LIBRE DU FORMULAIRE D'INSCRIPTION.
#
# Certaines activités veulent poser une question ouverte à l'inscription (ex.
# formation pour les pros : « Quel est ton profil professionnel, en 2 phrases ? »).
# La question se règle sur le TYPE d'activité (le catalogue), et toutes ses
# sessions en héritent. L'inscription garde la question TELLE QU'ELLE A ÉTÉ POSÉE
# à côté de la réponse : reformuler la question demain ne réécrit pas ce à quoi
# la personne a répondu.
class AddRegistrationQuestion < ActiveRecord::Migration[8.1]
  def change
    add_column :training_types, :registration_question, :string, default: "", null: false
    add_column :training_types, :registration_question_required, :boolean, default: false, null: false
    add_column :participants, :registration_question, :string, default: "", null: false
    add_column :participants, :registration_answer, :text, default: "", null: false
  end
end
