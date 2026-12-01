class NovaReplyJob < ApplicationJob
  queue_as :default

  def perform(line_id)
    line = CampfireLine.find_by(id: line_id)
    return unless line

    campfire = line.campfire
    project = campfire.recording&.bucket
    hub = project&.hub
    context = campfire.lines.includes(:creator).order(:created_at).last(12)
                      .map { |l| "#{l.creator.display_name}: #{l.body}" }.join("\n")

    # Scope Nova's tools to the hub/project where she was summoned (isolation).
    Current.hub = hub if hub
    reply = NovaBrain.respond(prompt: line.body, context: context,
                              hub: hub, project: project, actor: User.nova,
                              triggered_by: line.creator, # ISC-106 (source = projet)
                              source: source_du_chat(campfire, project))
    # Nova écrit en markdown léger ; la ligne se rend en RICHE (NovaHtml, la même
    # grammaire que ses commentaires) plutôt qu'en texte où « **gras** » restait
    # littéral dans les pings. Le miroir `body` garde le texte plat pour ceux qui
    # le lisent (contexte des douze dernières lignes, recherche, API).
    campfire.lines.create!(creator: User.nova, rich_body: NovaHtml.format(reply))
  ensure
    Current.hub = nil
  end

  private

  # ISC-1171 — d'où part la conversation, pour qu'une demande notée ici garde
  # son contexte de capture (même donnée que celle captée par la modale, B2).
  def source_du_chat(campfire, project)
    recording = campfire.recording or return nil

    NovaTools::Source.new(
      label: "le chat du projet « #{project&.name} »", route: "campfires#show",
      path: Rails.application.routes.url_helpers.campfire_path(recording))
  end
end
