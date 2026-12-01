# Semos — phase 3 de l'epic #826 (D32, P54) : l'accord à la charte.
#
# Activer son portefeuille, c'est accepter la charte (article 12) ; une nouvelle
# version de la charte demande un nouvel accord. Chaque accord garde la version
# ET le texte exact que la personne a eu sous les yeux, valeurs de la règle
# comprises (fonte, crédit, plancher) : c'est la preuve de ce qui a été accepté,
# même après que la règle ou le texte ont changé.
#
# Un accord ne se modifie pas : on en pose un nouveau.
class CreateSemosCharterAcceptances < ActiveRecord::Migration[8.1]
  def change
    create_table :semos_charter_acceptances do |t|
      t.references :member, null: false, foreign_key: true
      t.references :hub, null: false, foreign_key: true
      t.integer :version, null: false
      t.text :body, null: false
      t.string :body_digest, null: false
      t.datetime :accepted_at, null: false
      t.timestamps
    end
    add_index :semos_charter_acceptances, %i[member_id version], unique: true
  end
end
