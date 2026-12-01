class CreateNovaSharingRules < ActiveRecord::Migration[8.1]
  def change
    create_table :nova_sharing_rules do |t|
      # A row = this project opts in to expose its data to the cross-hub Nova network.
      t.references :project, null: false, foreign_key: true, index: { unique: true }
      t.references :shared_by, null: true, foreign_key: { to_table: :users }

      t.timestamps
    end
  end
end
