class SavedMessageResource
  include Alba::Resource

  root_key :saved_message, :saved_messages

  attributes :id, :message_id, :personal_reminder_id, :completed_at, :created_at, :updated_at
  attribute(:kind) { |s| s.message_type == "PingMessage" ? "ping" : "campfire" }
  # Le canal : le recording du salon (campfire) ou la conversation (ping).
  attribute(:channel_id) { |s| s.message.is_a?(PingMessage) ? s.message.ping_conversation_id : s.message&.campfire&.recording&.id }
  attribute(:completed) { |s| s.completed? }
  attribute(:excerpt) { |s| s.excerpt }
  attribute(:author) { |s| s.message&.creator&.display_name }
  attribute(:message_created_at) { |s| s.message&.created_at }
  # Le nom du canal (« Projet · Chat » quand le projet en a plusieurs) ou de
  # la conversation, pour le lecteur ; et la racine du fil quand le message y
  # est resté (« Voir le message » ouvre alors le fil).
  attribute(:channel_name) do |s|
    m = s.message
    if m.is_a?(PingMessage)
      m.ping_conversation.title_for(s.user)
    elsif (channel = m&.campfire&.recording)
      project = channel.bucket
      several = Recording.where(recordable_type: "Campfire", bucket_id: project.id, status: "active").count > 1
      several ? "#{project.name} · #{channel.title}" : project.name
    end
  end
  attribute(:thread_root_id) { |s| s.message && !s.message.dans_le_flux? ? s.message.thread_parent_id : nil }
end
