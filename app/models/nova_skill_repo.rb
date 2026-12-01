# Configures where Nova loads her skills (markdown defs) from: a GitHub repo.
# hub_id NULL = a global repo every hub inherits; a hub row adds/overrides for that hub.
# Configured in Adminland (ISC-34). Graceful: no rows → Nova runs with her base persona.
class NovaSkillRepo < ApplicationRecord
  belongs_to :hub, optional: true
  scope_regime :hub, optional: true # ISC-204 — hub_id NULL = repo global hérité par tous les hubs

  validates :repo_url, presence: true

  scope :enabled, -> { where(enabled: true) }

  # Global repos + the hub's own repos (hub overrides come last so they win on merge).
  scope :for_hub, ->(hub) { enabled.where(hub_id: [ nil, hub&.id ]).order(Arel.sql("hub_id NULLS FIRST")) }
end
