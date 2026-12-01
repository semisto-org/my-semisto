# 7b.4-V1 T7d (ISC-502) — le canal temps réel de l'éditeur Conception :
# présence (join/here/leave), curseurs nommés, et signaux de mutation (les
# contrôleurs broadcastent, les clients rafraîchissent leurs calques).
# L'accès rejoue la règle de la lentille : grant conceptio ∩ accès projet.
class ConceptionChannel < ApplicationCable::Channel
  def subscribed
    design = Project.find_by(id: params[:design_id])
    return reject unless design&.design? && accessible?(design)
    @design_id = design.id
    stream_from stream_name
  end

  def unsubscribed
    return unless @design_id
    ActionCable.server.broadcast(stream_name, presence_payload("leave"))
  end

  # Le client annonce son arrivée (join) ; les présents répondent (here).
  def announce(data)
    ActionCable.server.broadcast(stream_name, presence_payload(data["event"] == "here" ? "here" : "join"))
  end

  def cursor(data)
    ActionCable.server.broadcast(stream_name, {
      "kind" => "cursor", "user" => user_payload,
      "x" => data["x"].to_f.clamp(0, 1), "y" => data["y"].to_f.clamp(0, 1)
    })
  end

  private

  def stream_name = "conception_#{@design_id}"

  def presence_payload(event)
    { "kind" => "presence", "event" => event, "user" => user_payload }
  end

  def user_payload
    { "id" => current_user.id, "name" => current_user.display_name }
  end

  def accessible?(design)
    membership = current_user.memberships.find_by(hub_id: design.hub_id)
    return false unless membership
    return false unless InterfaceGrant.exists?(user: current_user, hub_id: design.hub_id, interface: "conceptio")
    membership.admin? || design.access == "all_access" ||
      ProjectMembership.exists?(project_id: design.id, user_id: current_user.id)
  end
end
