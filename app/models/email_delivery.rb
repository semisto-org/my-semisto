# Journal des emails sortants (demande de Michael, 2026-10-27).
#
# Une personne dit « je n'ai jamais reçu mon lien de connexion » : sans trace,
# impossible de savoir si l'app n'a rien envoyé, si l'envoi a échoué, ou si le
# message est parti et s'est perdu chez le destinataire. Chaque email que
# l'app remet au serveur SMTP laisse donc ici UNE ligne par destinataire :
# l'adresse, le type (mailer + action), la date, le statut.
#
# JAMAIS le contenu — ni corps, ni sujet : le sujet du code de connexion porte
# le code lui-même, et le journal ne doit rien contenir qui ouvre une session.
#
# Trois statuts :
#   sent    — le serveur SMTP a accepté le message (`ApplicationMailer#journal_delivery`)
#   failed  — il l'a refusé, ou la connexion a échoué ; l'erreur est gardée
#   skipped — une demande de connexion est arrivée pour une personne CONNUE,
#             mais l'app n'a volontairement rien envoyé (pas d'accès, plafond
#             atteint…). C'est le cas qui manquait le plus pour dépanner.
#
# Les lignes vivent RETENTION jours (purge quotidienne, EmailDeliveryPurgeJob).
class EmailDelivery < ApplicationRecord
  STATUSES = %w[sent failed skipped].freeze
  RETENTION = 180.days
  PER_PAGE = 100

  # Les emails qui ouvrent une session : le filtre « Connexion » de l'écran.
  SIGN_IN_KINDS = %w[
    MySemistoMailer#login_link
    LoginCodesMailer#sign_in
    PasswordsMailer#reset
    InvitationMailer#invite
    MemberEmailsMailer#confirmation
  ].freeze

  validates :recipient, :mailer, :action, presence: true
  validates :status, inclusion: { in: STATUSES }

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :sign_in, -> {
    where(SIGN_IN_KINDS.map { "(mailer = ? AND action = ?)" }.join(" OR "),
          *SIGN_IN_KINDS.flat_map { |k| k.split("#") })
  }

  # Ce qu'un admin de hub voit : les emails adressés aux personnes DE SON HUB —
  # membres de l'ASBL qui y adhèrent (adresse principale et secondaires
  # confirmées), comptes qui y ont accès (et leurs alias), contacts du hub.
  # Rien d'autre : un email parti vers quelqu'un d'un autre hub reste invisible
  # (isolation multi-hubs).
  scope :for_hub, ->(hub) { where("email_deliveries.recipient IN (#{hub_addresses_sql(hub)})") }

  def self.hub_addresses_sql(hub)
    id = hub.id.to_i
    <<~SQL.squish
      SELECT LOWER(members.email) FROM members
        JOIN member_enrollments ON member_enrollments.member_id = members.id AND member_enrollments.hub_id = #{id}
      UNION
      SELECT LOWER(member_emails.email) FROM member_emails
        JOIN member_enrollments ON member_enrollments.member_id = member_emails.member_id AND member_enrollments.hub_id = #{id}
        WHERE member_emails.confirmed_at IS NOT NULL
      UNION
      SELECT LOWER(users.email_address) FROM users
        JOIN memberships ON memberships.user_id = users.id AND memberships.hub_id = #{id}
      UNION
      SELECT LOWER(user_email_aliases.email_address) FROM user_email_aliases
        JOIN memberships ON memberships.user_id = user_email_aliases.user_id AND memberships.hub_id = #{id}
      UNION
      SELECT LOWER(contacts.email) FROM contacts WHERE contacts.hub_id = #{id} AND contacts.email IS NOT NULL
    SQL
  end

  def self.search(query)
    query = query.to_s.strip.downcase
    return all if query.blank?
    where("recipient LIKE ?", "%#{sanitize_sql_like(query)}%")
  end

  # Une ligne par destinataire direct (To). Les copies (Cc, et la Cci de
  # supervision) ne sont pas journalisées : la question est toujours « la
  # PERSONNE a-t-elle reçu SON email ».
  #
  # Ne lève jamais : un journal en panne ne doit pas empêcher un email de partir
  # (ni faire rejouer un envoi déjà accepté par le serveur SMTP).
  def self.record!(mailer:, action:, recipients:, status:, reason: nil, error: nil, message_id: nil)
    now = Time.current
    rows = Array(recipients).map { |r| r.to_s.strip.downcase }.reject(&:blank?).uniq.map do |recipient|
      { recipient: recipient, mailer: mailer.to_s, action: action.to_s, status: status,
        reason: reason&.to_s&.first(100), message_id: message_id&.to_s&.first(255),
        error_message: error && "#{error.class}: #{error.message}".first(500), created_at: now }
    end
    insert_all(rows) if rows.any?
  rescue StandardError => e
    Rails.logger.error("[email_deliveries] journal impossible : #{e.class}: #{e.message}")
    nil
  end

  # Une demande de lien ou de code pour une personne connue, à qui l'app n'a
  # volontairement rien envoyé. `reason` : no_portal_access | no_account | rate_limited.
  def self.record_skipped!(kind:, recipient:, reason:)
    mailer, action = kind.split("#")
    record!(mailer: mailer, action: action, recipients: [ recipient ], status: "skipped", reason: reason)
  end

  def self.purge!(now: Time.current)
    where(created_at: ...(now - RETENTION)).delete_all
  end

  def kind = "#{mailer}##{action}"

  # Libellé français du type d'email ; à défaut (un mailer ajouté sans libellé —
  # un test l'interdit), le nom technique.
  def kind_label
    I18n.t("email_deliveries.kinds.#{mailer.underscore}.#{action}", default: kind)
  end

  def sign_in? = SIGN_IN_KINDS.include?(kind)
end
