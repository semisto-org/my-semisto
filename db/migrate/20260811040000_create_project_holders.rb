class CreateProjectHolders < ActiveRecord::Migration[8.1]
  def change
    # 7b.4-V1.x T4 (ISC-518/519, D8) — le PORTEUR d'un projet design. Parité
    # legacy `design_project_clients` (contact + principal + ordre), sans jamais
    # créer de « compte client » dans Terranova : le porteur est un Contact du
    # CRM ; s'il est aussi Member (`contacts.member_id`), il voit son projet
    # dans My Semisto. Un lien, pas un recordable — comme ProjectMembership.
    create_table :project_holders do |t|
      t.references :project, null: false, foreign_key: true
      t.references :contact, null: false, foreign_key: true
      t.boolean :primary, null: false, default: false
      t.integer :position, null: false, default: 0
      t.timestamps
      t.index [ :project_id, :contact_id ], unique: true
    end
  end
end
