class AddLastAskedAtToQuestions < ActiveRecord::Migration[8.1]
  def change
    add_column :questions, :last_asked_at, :datetime
  end
end
