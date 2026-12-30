# 2026-12-30 (Michael): Academy « Lieux » helps a coordinator decide where an
# activity takes place. What a venue offers has three states: yes, no, and
# « nobody wrote it down yet » (null), so a missing answer never excludes a
# venue. `has_accommodation` was a tick box whose « false » only meant « not
# ticked »: those become unknown.
class AddVenueFactsAndPhotos < ActiveRecord::Migration[8.1]
  def up
    change_table :training_locations, bulk: true do |t|
      t.boolean :has_room
      t.boolean :has_forest_garden
      t.boolean :has_kitchen
      t.boolean :has_public_transport
      t.string :room_details, default: "", null: false
      t.string :forest_garden_details, default: "", null: false
      t.string :accommodation_details, default: "", null: false
      t.string :kitchen_details, default: "", null: false
      t.string :public_transport_details, default: "", null: false
      t.text :pricing, default: "", null: false
      t.string :booking_contact, default: "", null: false
    end
    change_column_default :training_locations, :has_accommodation, from: false, to: nil
    change_column_null :training_locations, :has_accommodation, true
    execute "UPDATE training_locations SET has_accommodation = NULL WHERE has_accommodation = FALSE"

    create_table :training_location_photos do |t|
      t.references :training_location, null: false, foreign_key: true
      t.string :caption, default: "", null: false
      t.integer :position, default: 0, null: false
      t.timestamps
    end
  end

  def down
    drop_table :training_location_photos
    execute "UPDATE training_locations SET has_accommodation = FALSE WHERE has_accommodation IS NULL"
    change_column_null :training_locations, :has_accommodation, false
    change_column_default :training_locations, :has_accommodation, from: nil, to: false
    remove_columns :training_locations, :has_room, :has_forest_garden, :has_kitchen, :has_public_transport,
                   :room_details, :forest_garden_details, :accommodation_details, :kitchen_details,
                   :public_transport_details, :pricing, :booking_contact
  end
end
