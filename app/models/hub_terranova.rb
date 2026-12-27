# What the settings screen « Terranova » reads: the team linked to the hub, and
# whether its key still opens it. Never the key itself.
class HubTerranova
  def initialize(hub:)
    @link = hub.terranova_link
  end

  def as_json(*)
    return { link: nil } unless @link

    { link: { team: @link.team_name, state: state, connected_by: @link.connected_by&.display_name, connected_at: @link.updated_at.iso8601 } }
  end

  private

  def state
    @link.discussions.team
    "active"
  rescue Terranova::Error => e
    e.code == "invalid_key" ? "refused" : "unreachable"
  end
end
