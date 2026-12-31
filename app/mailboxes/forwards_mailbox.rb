class ForwardsMailbox < ApplicationMailbox
  # Max attachment size carried over to the forward (ISC-21 — 25 MB cap, so a
  # rogue forward can't blow up storage). Anything heavier is dropped silently.
  MAX_ATTACHMENT_BYTES = 25.megabytes

  def process
    inbox = Inbox.find_by(token: recipient_token)
    return bounced! unless inbox

    root = inbox.recording

    # Creator resolution (ISC-21): if the sender's address matches a User of THIS
    # inbox's hub, they own the forward; otherwise it's attributed to the system
    # actor (Nova). Isolation is structural — the forward hangs off root.bucket,
    # so it can never land in another hub regardless of who sent it.
    creator = resolve_sender(root.bucket.hub) || User.nova

    # #818 — « Comments and replies stay attached to the forwarded email ». Si ce
    # courrier répond à un fil que NOUS avons ouvert, il rejoint ce fil ; sinon
    # seulement, il ouvre un élément. L'ordre compte : c'est la réponse qui est
    # le cas particulier, et elle doit être reconnue AVANT qu'un troisième
    # élément n'apparaisse dans la boîte.
    return thread_reply(root, creator) if existing_thread(root)

    forward = Recording.compose!(
      bucket: root.bucket,
      creator: creator,
      parent: root,
      recordable: InboxForward.new(
        from_name: mail.from_address&.display_name,
        from_email: Array(mail.from).first,
        subject: mail.subject,
        message_id: mail.message_id
      ),
      title: clean_subject
    )

    forward.recordable.update!(body: body_html)
    attach_files(forward.recordable)

    # ISC-21 — ingestion is calm: log the activity event, but DO NOT fan out a
    # notification. A forward never alerts the whole project on arrival.
    root.record_event!(actor: creator, action: "forwarded", details: { forward_id: forward.id })

    # #818 — le fil naissant se souvient de SON identifiant : c'est lui que
    # portera le In-Reply-To d'une réponse directe au transfert d'origine.
    ForwardMessageId.remember(forward, mail.message_id)
  end

  private

  # Le fil désigné par les en-têtes de threading de ce courrier — et seulement
  # s'il vit dans CETTE boîte. La contrainte n'est pas décorative : nos
  # Message-ID sont uniques et globaux, si bien qu'un identifiant appartenant au
  # fil d'un autre projet (donc, potentiellement, d'un autre hub) se résoudrait
  # sans elle. L'isolation reste structurelle — on ne rattache jamais qu'à un
  # enfant de la racine qui vient de recevoir le courrier.
  def existing_thread(root)
    return @existing_thread if defined?(@existing_thread)

    thread = ForwardMessageId.thread_for(threading_references) || legacy_thread
    @existing_thread = (thread if thread&.parent_id == root.id)
  end

  # Les transferts d'AVANT la table : leur identifiant d'origine vit sur
  # `inbox_forwards.message_id` et nulle part ailleurs. Les lire évite une
  # migration de données dont le seul effet serait de recopier ce qui est déjà
  # écrit — et sans ça, une réponse à un transfert reçu la semaine dernière
  # rouvrirait un élément.
  def legacy_thread
    ids = threading_references.filter_map { |raw| ForwardMessageId.normalize(raw) }
    return nil if ids.empty?

    InboxForward.where(message_id: ids).first&.recording
  end

  # In-Reply-To d'abord — c'est le message auquel on répond —, puis References,
  # que certains clients seuls renseignent. `Mail` rend l'un ou l'autre en chaîne
  # ou en tableau selon l'en-tête reçu : on aplatit sans supposer.
  def threading_references
    Array(mail.in_reply_to) + Array(mail.references)
  end

  # La réponse rejoint le fil comme un commentaire ENTRANT. Composée par la
  # spine, pas par `comment!` : l'ingestion reste CALME (ISC-21) — on journalise,
  # on ne réveille personne. Les abonnés du forward sont une issue à part
  # (périmètre « Out » de #818).
  def thread_reply(root, creator)
    thread = existing_thread(root)
    comment = Recording.compose!(
      bucket: thread.bucket, creator: creator, parent: thread,
      recordable: Comment.new(kind: "inbound", from_email: Array(mail.from).first)
    )
    comment.recordable.update!(body: body_html)
    attach_files(comment.recordable)

    thread.record_event!(actor: creator, action: "commented", details: { comment_id: comment.id })
    # L'identifiant du courrier ENTRANT rejoint le fil lui aussi : le
    # correspondant qui répondra à sa propre réponse citera celui-là.
    ForwardMessageId.remember(thread, mail.message_id)
    comment
  end

  # Pull the inbox token out of any recipient address (To/Cc/Bcc), e.g.
  # inbox-ab12cd34@in.terranova.semisto.org → "ab12cd34".
  def recipient_token
    mail.recipients.map { |address| address.to_s[/inbox-([a-z0-9]+)@/i, 1] }.compact.first
  end

  # #549 — un email de compte absorbé par une fusion reste un alias du
  # survivant : les transferts envoyés depuis l'ancienne adresse arrivent encore.
  def resolve_sender(hub)
    email = Array(mail.from).first
    return nil if email.blank?
    address = email.to_s.strip.downcase
    hub.users.find_by(email_address: address) ||
      hub.users.find_by(id: User.find_by_any_email(address)&.id) || # 2026-10-21 — adresse secondaire
      hub.users.joins(:email_aliases).find_by(user_email_aliases: { email_address: address })
  end

  # Subject without the leading "Fwd:" / "Fw:" / "Tr:" noise, falling back to a
  # label so the recording always has a human title.
  def clean_subject
    mail.subject.to_s.sub(/\A\s*(?:fwd?|tr|wg)\s*:\s*/i, "").strip.presence ||
      I18n.t("mailboxes.forwards.no_subject")
  end

  # Prefer the HTML part (rendered into ActionText) so formatting survives;
  # fall back to the text part / raw body otherwise.
  def body_html
    if mail.multipart?
      html = mail.html_part&.body&.decoded
      return html if html.present?
      (mail.text_part&.body&.decoded).to_s
    else
      mail.body.decoded.to_s
    end
  end

  # Attach the email's binary attachments (≤ MAX_ATTACHMENT_BYTES each) to the
  # recordable via ActiveStorage. Inline parts (e.g. embedded images) are skipped.
  # #818 — le porteur est un `InboxForward` ou un `Comment` entrant : les deux
  # ont `attachments`, et une réponse threadée ne doit pas perdre ses fichiers.
  def attach_files(bearer)
    mail.attachments.each do |attachment|
      next if attachment.inline?
      decoded = attachment.body.decoded
      next if decoded.bytesize > MAX_ATTACHMENT_BYTES
      bearer.attachments.attach(
        io: StringIO.new(decoded),
        filename: attachment.filename.presence || "piece-jointe",
        content_type: attachment.content_type.to_s.split(";").first.presence || "application/octet-stream"
      )
    end
  end
end
