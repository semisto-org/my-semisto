# Who may follow a relationship: the people of the hub who open the Contacts lens.
module ContactRelationshipPeople
  def self.of(hub)
    User.where(id: InterfaceGrant.for_interface("contacto").where(hub: hub).select(:user_id))
        .where(id: hub.memberships.select(:user_id)).where.not(kind: "ai").par_nom
  end
end
