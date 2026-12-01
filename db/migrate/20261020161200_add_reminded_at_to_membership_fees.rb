# Rappel de cotisation à la demande (Administratio › Membres) : un admin relance
# un membre précis dont la cotisation reste à régler. `reminded_at` date le
# DERNIER rappel envoyé, pour que la liste dise « rappel envoyé le X » et qu'on
# ne relance pas deux fois le même jour sans le savoir.
class AddRemindedAtToMembershipFees < ActiveRecord::Migration[8.1]
  def change
    add_column :membership_fees, :reminded_at, :datetime
  end
end
