# Les adresses SECONDAIRES d'une personne (2026-10-21, demande de Michael) :
# un designer freelance a sa Gmail ET son adresse @semisto.org. Une seule
# personne (un Member, un User), une adresse PRINCIPALE où partent les
# notifications, et des secondaires qui ouvrent la même porte (connexion) et
# retrouvent la même personne (adhésion, contact) au lieu d'en créer une autre.
class CreateMemberEmails < ActiveRecord::Migration[8.1]
  def change
    create_table :member_emails do |t|
      t.references :member, null: false, foreign_key: true
      t.string :email, null: false
      # Une adresse n'ouvre la porte qu'une fois prouvée : le lien de
      # confirmation part À cette adresse (une faute de frappe ne donne jamais
      # l'accès à un inconnu).
      t.datetime :confirmed_at
      t.timestamps
    end
    add_index :member_emails, :email, unique: true
  end
end
