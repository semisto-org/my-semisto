class CreateNovaSkillRepos < ActiveRecord::Migration[8.1]
  def change
    create_table :nova_skill_repos do |t|
      # hub_id NULL = a global skill repo shared by every hub; a hub_id scopes/overrides it.
      t.references :hub, null: true, foreign_key: true
      t.string :repo_url, null: false
      t.string :access_token
      t.boolean :enabled, null: false, default: true

      t.timestamps
    end
  end
end
