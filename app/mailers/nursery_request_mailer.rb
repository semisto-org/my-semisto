# A member's request to the nursery, written on the « Pépinière » page (Michael,
# 2026-12-24). It goes to the address of the published list; « Répondre » writes
# to the member.
class NurseryRequestMailer < ApplicationMailer
  def plant_request(list, member, message:, plants:)
    @list = list
    @member = member
    @message_text = message
    @plants = plants

    mail(to: list.contact_email, reply_to: email_address_with_name(member.email, member.display_name),
         subject: t("nursery_requests.mailer.subject", name: member.display_name))
  end
end
