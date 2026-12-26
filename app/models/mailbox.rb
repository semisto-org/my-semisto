# A Google Workspace mailbox (`Mailboxes::Authorization`), copied from Gmail and
# kept in sync.
#
#   shared    connected by an admin from the hub settings. The Mail lens opens ALL
#             those of its hub (Michael, 2026-12-23): no per-box right.
#   personal  connected by its `owner` from the Mail space, who is the only one to
#             see it: neither an admin, nor someone borrowing their account.
#
# `hub.mailboxes` are the shared ones; only `MailSpace` opens a personal one.
class Mailbox < ApplicationRecord
  COLORS = %w[plum lime red amber blue green].freeze

  # pending       Google said yes, an admin has yet to confirm the address
  # active        in sync
  # access_lost   Google no longer accepts the token (password changed, access withdrawn)
  # disconnected  on purpose; what was copied stays readable
  STATUSES = %w[pending active access_lost disconnected].freeze

  belongs_to :hub
  scope_regime :hub
  belongs_to :connected_by, class_name: "User", optional: true
  belongs_to :owner, class_name: "User", optional: true
  # First: they carry files, which must be erased one by one.
  has_many :deliveries, class_name: "MailDelivery", dependent: :destroy
  has_many :reviews, class_name: "MailReview", dependent: :destroy
  has_many :drafts, class_name: "MailDraft", dependent: :destroy
  has_many :invitations, class_name: "MailInvitation", dependent: :delete_all
  has_many :conversations, class_name: "MailConversation", dependent: :delete_all
  has_many :messages, class_name: "MailMessage", dependent: :delete_all
  has_many :templates, class_name: "MailTemplate", dependent: :delete_all

  normalizes :email_address, with: ->(value) { value.to_s.strip.downcase }
  normalizes :name, with: ->(value) { value.to_s.squish }

  validates :email_address, presence: true, uniqueness: true
  validates :name, presence: true, length: { maximum: 40 }
  validates :color, inclusion: { in: COLORS }
  validates :status, inclusion: { in: STATUSES }

  scope :shared, -> { where(owner_id: nil) }
  scope :personal, -> { where.not(owner_id: nil) }
  # A personal mailbox is no longer read once its owner has lost the Mail space.
  scope :in_use, -> { shared.or(where("mailboxes.owner_id IN (?)", InterfaceGrant.for_interface("mail").where("interface_grants.hub_id = mailboxes.hub_id").select(:user_id))) }
  scope :active, -> { where(status: "active") }
  # Those the Mail space shows: a mailbox waiting for its confirmation is not one yet.
  scope :confirmed, -> { where.not(status: "pending") }
  scope :ordered, -> { order(:position, :id) }

  self.filter_attributes += [ :encrypted_refresh_token ]

  STATUSES.each { |value| define_method(:"#{value}?") { status == value } }

  def personal? = owner_id.present?

  def refresh_token = Mailboxes::Vault.decrypt(encrypted_refresh_token)
  def refresh_token=(value)
    self.encrypted_refresh_token = Mailboxes::Vault.encrypt(value)
  end

  def gmail = Mailboxes::Gmail.new(self)

  # Every address one writes from here: those of the team for a shared mailbox. A
  # colleague's own address stays someone to answer to.
  def sister_addresses = @sister_addresses ||= personal? ? [ email_address ] : self.class.shared.where(hub_id: hub_id).pluck(:email_address)

  # The first colour no other mailbox of the hub wears.
  def self.next_color(hub)
    (COLORS - shared.where(hub: hub).pluck(:color)).first || COLORS.first
  end

  # What Google just handed over, for a new mailbox (left pending until an admin
  # confirms it) or for one being reconnected (back in sync at once).
  def self.connect!(grant, hub:, user:, expected: nil)
    raise Mailboxes::Authorization::Refused, "other_address" if expected && expected.email_address != grant.email_address

    mailbox = find_or_initialize_by(email_address: grant.email_address)
    raise Mailboxes::Authorization::Refused, "other_hub" if mailbox.persisted? && mailbox.hub_id != hub.id
    raise Mailboxes::Authorization::Refused, "personal" if mailbox.personal?

    mailbox.with_grant(grant, hub: hub, user: user)
    mailbox.save!
    mailbox.catch_up if mailbox.active?
    mailbox
  end

  # « Connecter ma boîte »: one per person, in sync at once. An address the team
  # shares, or a colleague's, is not one's own.
  def self.connect_personal!(grant, hub:, user:)
    mailbox = find_or_initialize_by(email_address: grant.email_address)
    known = User.find_by_any_email(grant.email_address)
    raise Mailboxes::Authorization::Refused, "shared" if mailbox.persisted? && !mailbox.personal?
    raise Mailboxes::Authorization::Refused, "someone_else" if (mailbox.persisted? && mailbox.owner_id != user.id) || (known && known != user)
    raise Mailboxes::Authorization::Refused, "other_hub" if mailbox.persisted? && mailbox.hub_id != hub.id
    raise Mailboxes::Authorization::Refused, "other_address" if mailbox.new_record? && hub.personal_mailboxes.exists?(owner: user)

    if mailbox.new_record?
      mailbox.assign_attributes(hub: hub, owner: user, name: "Ma boîte", color: COLORS.first, import_started_at: Time.current, import_touched_at: Time.current)
    end
    mailbox.assign_attributes(status: "active", refresh_token: grant.refresh_token, connected_by: user, last_error: nil,
                              history_id: mailbox.history_id || grant.history_id, import_total: mailbox.import_total || grant.threads_total)
    mailbox.save!
    mailbox.catch_up
    mailbox
  end

  def with_grant(grant, hub:, user:)
    if new_record?
      assign_attributes(hub: hub, status: "pending", name: email_address.split("@").first.tr("._-", " ").capitalize,
                        color: self.class.next_color(hub), position: self.class.where(hub: hub).maximum(:position).to_i + 1)
    elsif !pending?
      self.status = "active"
    end
    assign_attributes(refresh_token: grant.refresh_token, connected_by: user, last_error: nil,
                      history_id: history_id || grant.history_id, import_total: import_total || grant.threads_total)
  end

  # « C'est bien elle » : the import of the whole history starts.
  def confirm!(name:, color:)
    update!(name: name, color: color, status: "active", import_started_at: Time.current, import_touched_at: Time.current)
    catch_up
  end

  def catch_up
    MailboxSyncJob.perform_later(self)
    MailboxImportJob.perform_later(self) unless import_finished?
  end

  def import_finished? = import_finished_at.present?

  # Google asked to slow down: nothing is read before the time it gives. Asking
  # again every minute would keep it refusing for the whole day.
  PAUSE = 1.minute
  LONGEST_PAUSE = 1.hour

  def paused? = paused_until&.future? || false

  def pause!(error)
    time = (error.retry_at || PAUSE.from_now).clamp(PAUSE.from_now, LONGEST_PAUSE.from_now)
    update_columns(paused_until: time, last_error: error.message.truncate(200))
  end

  # We forget the token; the copied emails stay readable. Google is not asked to
  # revoke it: that could take down another access of the same account to the
  # same Google project (formations@ also sends the Academy emails).
  def disconnect!
    update!(status: "disconnected", refresh_token: nil, last_error: nil)
  end

  # Google refused the token: nothing more is tried until someone reconnects it.
  def access_lost!(reason)
    update!(status: "access_lost", last_error: reason.to_s.truncate(200)) if active?
  end
end
