class MemberResource
  include Alba::Resource

  root_key :member, :members

  attributes :id, :email, :name, :locale, :created_at

  # 2026-10-21 — ses adresses secondaires (voir `MemberEmail`). `email` reste la
  # principale, celle où partent les notifications.
  attribute :secondary_emails do |member|
    member.secondary_emails.map { |me| { id: me.id, email: me.email, confirmed: me.confirmed? } }
  end
end
