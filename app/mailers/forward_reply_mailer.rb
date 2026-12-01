# 1100 §4.4/§4.7 — la réponse sortante d'un forward. Part à l'expéditeur
# d'ORIGINE (toujours dérivé du forward parent, jamais d'un paramètre),
# threadée sur le message_id entrant (In-Reply-To/References), et Reply-To
# pointe l'adresse d'entrée du projet : si le destinataire répond, sa réponse
# revient dans le même projet par ActionMailbox — la boucle se referme.
class ForwardReplyMailer < ApplicationMailer
  def reply
    @comment = params[:comment]
    forward_recording = @comment.parent
    @forward = forward_recording.recordable
    @body = @comment.recordable.body

    headers["In-Reply-To"] = "<#{@forward.message_id}>" if @forward.message_id.present?
    headers["References"]  = "<#{@forward.message_id}>" if @forward.message_id.present?

    inbox = forward_recording.parent&.recordable
    # #818 — NOTRE Message-ID, posé ici plutôt que laissé à `Mail` au moment de
    # la livraison. C'est ce que le correspondant citera en In-Reply-To quand il
    # répondra à CE message-ci : sans l'avoir écrit nous-mêmes, nous ne pourrions
    # pas le reconnaître, et sa réponse rouvrirait un élément de plus.
    headers["Message-ID"] = "<#{remember_message_id(forward_recording, inbox)}>"

    mail(
      to: @forward.from_email,
      subject: "Re: #{forward_recording.title.to_s.sub(/\A(re:|fwd?:)\s*/i, "")}",
      reply_to: (inbox.inbound_address if inbox.is_a?(Inbox))
    )
  end

  private

  # Un identifiant lisible et unique, rangé dans le fil avant même de partir : si
  # la livraison échoue, un identifiant orphelin en base ne coûte rien, alors que
  # l'inverse — un message parti dont on ignore l'identifiant — casse le fil.
  #
  # Le domaine est celui de l'adresse d'entrée, la seule que le correspondant
  # verra ; à défaut, l'hôte du mailer.
  def remember_message_id(forward_recording, inbox)
    domaine = (inbox.inbound_address.split("@").last if inbox.is_a?(Inbox)) ||
              ActionMailer::Base.default_url_options[:host].presence || "terranova.local"
    identifiant = "terranova-#{@comment.id}-#{SecureRandom.hex(8)}@#{domaine}"
    ForwardMessageId.remember(forward_recording, identifiant)
    identifiant
  end
end
