class Inbox < ApplicationRecord
  include Recordable

  has_many :forwards, class_name: "InboxForward", foreign_key: :inbox_id, dependent: :nullify

  before_validation :ensure_token, on: :create

  def inbound_address(host = "in.terranova.semisto.org") = "inbox-#{token}@#{host}"

  private

  def ensure_token
    self.token ||= SecureRandom.hex(8)
  end
end
