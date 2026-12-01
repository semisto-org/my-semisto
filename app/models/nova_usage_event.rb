# An accounting record of one Nova API interaction (ISC-105). Pure observability
# (cost), NOT a Recording — it carries no content and never crosses hubs. Written
# best-effort after a NovaBrain run, attributed to a source (project OR ping) and
# to the human who summoned Nova (ISC-106). Cost is precomputed at capture (ISC-107).
class NovaUsageEvent < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :project, optional: true
  belongs_to :ping_conversation, optional: true
  belongs_to :user, optional: true # triggering human (nil if unknown)

  # Hub isolation (ISC-114): every query in the view goes through here.
  scope :in_hub, ->(hub) { where(hub: hub) }

  def total_tokens
    input_tokens + output_tokens + cache_creation_input_tokens + cache_read_input_tokens
  end

  def cost_eur = NovaPricing.eur(cost_usd)
end
