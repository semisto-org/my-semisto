# The models and mailers that carried a French name are now in English. Their
# tables keep their names; only the class names written in the data follow.
class RenameFrenchClassNamesInStoredTypes < ActiveRecord::Migration[8.1]
  TYPES = { "Carnet" => "Notebook" }.freeze
  EMAILS = {
    [ "CarnetsMailer", nil ] => [ "NotebooksMailer", nil ],
    [ "MembershipMailer", "nouvelle_du_mois" ] => [ "MembershipMailer", "monthly_news" ],
    [ "MembershipMailer", "effectif_request_confirmation" ] => [ "MembershipMailer", "full_member_request_confirmation" ],
    [ "MembershipMailer", "effectif_request_admin_alert" ] => [ "MembershipMailer", "full_member_request_admin_alert" ]
  }.freeze

  def up = rename(TYPES, EMAILS)
  def down = rename(TYPES.invert, EMAILS.invert)

  private
    def rename(types, emails)
      types.each do |from, to|
        %w[active_storage_attachments action_text_rich_texts].each do |table|
          execute "UPDATE #{table} SET record_type = #{quote(to)} WHERE record_type = #{quote(from)}"
        end
      end
      emails.each do |(mailer, action), (new_mailer, new_action)|
        set = "mailer = #{quote(new_mailer)}"
        where = "mailer = #{quote(mailer)}"
        if action
          set += ", action = #{quote(new_action)}"
          where += " AND action = #{quote(action)}"
        end
        execute "UPDATE email_deliveries SET #{set} WHERE #{where}"
      end
    end
end
