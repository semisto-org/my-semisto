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
end
