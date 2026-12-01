# Mémoire d'équipe de Nova — un savoir peut naître PROPOSÉ par Nova, en
# attente qu'un admin du hub le valide. `proposed_by` est la personne qui
# parlait à Nova quand elle l'a proposé (jamais Nova elle-même).
class AddProposalsToNovaSkills < ActiveRecord::Migration[8.1]
  def change
    add_column :nova_skills, :pending, :boolean, default: false, null: false
    add_reference :nova_skills, :proposed_by, foreign_key: { to_table: :users }, null: true
  end
end
