class InterfaceGrantResource
  include Alba::Resource

  root_key :interface_grant, :interface_grants

  attributes :id, :user_id, :interface, :hub_id,
             :granted_by_id, :source_hub_id, :created_at
end
