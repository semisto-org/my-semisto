class AddRegistrationFormFieldsToParticipants < ActiveRecord::Migration[8.1]
  def change
    add_column :participants, :remarks, :text, default: "", null: false
    add_column :participants, :membership_opt_in, :boolean, default: false, null: false
    add_column :participants, :newsletter_opt_in, :boolean, default: false, null: false
    add_column :participants, :terms_accepted_at, :datetime
  end
end
