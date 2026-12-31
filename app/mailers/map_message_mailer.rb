# Someone calls a member on a map of Semisto Terranova, and none of their devices can ring.
class MapMessageMailer < ApplicationMailer
  def mentioned(user, hub, map, message, side = "team")
    @user = user
    @map = map
    @intro = side == "client" ? "intro_client" : "intro"
    @message = message
    @url = "#{root_url.chomp("/")}#{MessagingHub::Links.map(map["id"], side: side, message: message["id"], thread: message["parent_id"], hub: hub.id)}"
    mail(to: user.email_address, subject: t("mailers.map_message.subject", author: message["author"], map: map["name"]))
  end
end
