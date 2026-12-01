class CreateInboxForwards < ActiveRecord::Migration[8.1]
  def change
    create_table :inbox_forwards do |t|
      t.string :from_name
      t.string :from_email
      t.string :subject
      t.string :message_id

      t.timestamps
    end
  end
end
