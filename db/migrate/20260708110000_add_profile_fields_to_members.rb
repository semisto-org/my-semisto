# ISC-278 (socle) — champs de profil portail portés sur Member (mapping legacy
# Contact → Member, cf. MySemistoParityPlan §6). Défauts NON NULL pour bio/city/
# phone/expertise/visible_in_directory/linkedin_url ; lat/lng nullable (non géocodé).
class AddProfileFieldsToMembers < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :bio,                  :text,    null: false, default: ""
    add_column :members, :city,                 :string,  null: false, default: ""
    add_column :members, :phone,                :string,  null: false, default: ""
    add_column :members, :expertise,            :jsonb,   null: false, default: []
    add_column :members, :latitude,             :decimal, precision: 10, scale: 6
    add_column :members, :longitude,            :decimal, precision: 10, scale: 6
    add_column :members, :visible_in_directory, :boolean, null: false, default: false
    add_column :members, :linkedin_url,         :string,  null: false, default: ""
  end
end
