# #413 — campagne de conversion des adhésions OFFERTES : deux envois espacés (email
# de valeur, puis invitation volontaire à cotiser). Chaque horodatage est le marqueur
# d'idempotence de son envoi — une personne ne reçoit chaque email qu'une fois.
class AddConversionCampaignToMemberEnrollments < ActiveRecord::Migration[8.1]
  def change
    add_column :member_enrollments, :conversion_value_sent_at, :datetime
    add_column :member_enrollments, :conversion_invited_at, :datetime
  end
end
