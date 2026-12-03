# Semisto Experience (2026-10-08) — LE RELAIS entre un formateur et un inscrit.
#
# Un courrier arrive sur experience-<jeton>@… : s'il vient de l'inscrit, il part
# chez le formateur ; s'il vient du formateur, il part chez l'inscrit. Dans les
# deux cas Terranova recompose un email neuf, qui répond au relais : aucun des
# deux ne voit l'adresse de l'autre. Tout autre expéditeur est refusé — c'est
# la protection contre le spam (décision : relais réservé aux inscrits).
#
# On garde le texte du message (le fil du formateur dans My Semisto, la trace
# en cas de litige) ; les pièces jointes sont transmises, pas stockées.
class ExperienceRelayMailbox < ApplicationMailbox
  MAX_ATTACHMENT_BYTES = 10.megabytes
  MAX_ATTACHMENTS_BYTES = 20.megabytes

  def process
    relay = ExperienceRelay.find_by_address_token(recipient_token)
    return bounced! unless relay&.open?
    # Une réponse automatique (absence, accusé de lecture) ne traverse pas :
    # deux absences face à face se répondraient sans fin.
    return if automatic?

    direction = direction_for(relay)
    return bounced! unless direction
    return bounced! if relay.busy?

    message = relay.experience_messages.create!(
      hub: relay.hub, direction: direction, subject: mail.subject.to_s,
      body: ExperienceRelayMailbox.clean_body(body_text, hide: sender_email).presence || "–",
      attachments_count: files.size
    )
    ExperienceMailer.relay(message, files).deliver_now
  end

  # Le texte utile d'un courrier : sans l'historique cité (« Le … a écrit : »,
  # lignes « > ») — qui porte souvent l'adresse de l'expéditeur — et sans son
  # adresse, au cas où il la cite lui-même dans sa signature.
  def self.clean_body(text, hide: nil)
    lines = []
    text.to_s.gsub("\r\n", "\n").each_line do |line|
      break if line.match?(/\A\s*(Le .+a écrit\s*:|On .+wrote\s*:|-{2,}\s*(Original Message|Message d'origine)|De\s*:.+@|From\s*:.+@)/i)
      next if line.start_with?(">")

      lines << line.rstrip
    end
    body = lines.join("\n").strip
    body = body.gsub(/#{Regexp.escape(hide)}/i, "…") if hide.present?
    body.first(ExperienceMessage::MAX_BODY)
  end

  private

  def recipient_token
    mail.recipients.map { |address| address.to_s[/experience-([a-z0-9]+)@/i, 1] }.compact.first
  end

  def sender_email = Array(mail.from).first.to_s.strip.downcase

  def direction_for(relay)
    return "to_trainer" if sender_email.present? && sender_email == relay.participant_email
    return "to_participant" if sender_email.present? && relay.trainer_emails.include?(sender_email)

    nil
  end

  def automatic?
    submitted = mail.header["Auto-Submitted"]&.value.to_s.strip.downcase
    precedence = mail.header["Precedence"]&.value.to_s.strip.downcase
    (submitted.present? && submitted != "no") || precedence.in?(%w[bulk junk auto_reply list]) ||
      mail.header["X-Autoreply"].present? || mail.header["X-Autorespond"].present?
  end

  def body_text
    if mail.multipart?
      text = mail.text_part&.decoded
      return text if text.present?

      ActionController::Base.helpers.strip_tags(mail.html_part&.decoded.to_s.gsub(%r{<br\s*/?>|</p>}i, "\n"))
    elsif mail.mime_type == "text/html"
      ActionController::Base.helpers.strip_tags(mail.decoded.to_s.gsub(%r{<br\s*/?>|</p>}i, "\n"))
    else
      mail.decoded.to_s
    end
  end

  # Les pièces jointes transmises : au plus 10 Mo chacune, 20 Mo en tout.
  def files
    @files ||= begin
      total = 0
      mail.attachments.reject(&:inline?).filter_map do |attachment|
        decoded = attachment.body.decoded
        next if decoded.bytesize > MAX_ATTACHMENT_BYTES || total + decoded.bytesize > MAX_ATTACHMENTS_BYTES

        total += decoded.bytesize
        { filename: attachment.filename.presence || "piece-jointe", content: decoded,
          mime_type: attachment.mime_type.presence || "application/octet-stream" }
      end
    end
  end
end
