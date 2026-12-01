class NovaPingReplyJob < ApplicationJob
  queue_as :default

  # Nova answers a ping. Pings are OUT of project and scoped to the hub, so she runs
  # with the hub context but NO project: she replies from the current hub's data and
  # knowledge only and never crosses the governed inter-hub bridge (project opt-in) —
  # no side-channel via her global memory (ISC-84). She can still ACT (ISC-85), with
  # the same guarantees as in chat (attributed to Nova, traced, bounded to her access).
  def perform(message_id)
    message = PingMessage.find_by(id: message_id)
    return unless message

    conversation = message.ping_conversation
    hub = conversation.hub
    context = conversation.ping_messages.includes(:creator).order(:created_at).last(12)
                          .map { |m| "#{m.creator.display_name}: #{m.body}" }.join("\n")

    Current.hub = hub
    reply = NovaBrain.respond(prompt: message.body, context: context,
                              hub: hub, project: nil, actor: User.nova,
                              files: message.files,
                              ping_conversation: conversation, # ISC-106 (source = ping)
                              triggered_by: message.creator,
                              source: source_du_ping(conversation))
    # Riche comme au salon (NovaReplyJob) : gras, listes, titres se lisent tels
    # qu'elle les a écrits ; `body` reste le miroir plat.
    conversation.ping_messages.create!(creator: User.nova, rich_body: NovaHtml.format(reply))
  ensure
    Current.hub = nil
  end

  private

  # ISC-1171 — d'où part la conversation, pour qu'une demande notée ici garde
  # son contexte de capture (même donnée que celle captée par la modale, B2).
  def source_du_ping(conversation)
    NovaTools::Source.new(
      label: "un ping", route: "pings#show",
      path: Rails.application.routes.url_helpers.ping_path(conversation))
  end
end
