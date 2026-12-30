# 2026-10-27 (Michael) — « Notifie #pole-bureau avec Nova lorsque quelqu'un
# active sa disponibilité. »
#
# #pole-bureau est le salon Chat du Design Labs (le canal Slack importé y porte
# son nom, `Tool#name`). On le retrouve par ce nom dans le hub ; s'il a été
# renommé ou n'existe pas, on se rabat sur le premier salon allumé du projet
# « maison » du pôle design (`Pole#projet_maison`) — plutôt que de se taire.
# Sans aucun salon, rien n'est écrit : une annonce perdue vaut mieux qu'un salon
# créé dans le dos de l'équipe.
class InternshipAnnouncement
  CHANNEL_NAME = "pole-bureau".freeze

  def self.deliver!(member)
    return unless member.internship_available?

    member.internship_hubs.find_each { |hub| new(hub, member).deliver! }
  end

  def self.channel_for(hub)
    channels = Tool.joins(:project)
                 .where(kind: "campfire", enabled: true, projects: { hub_id: hub.id, status: "active" })
                 .includes(:root_recording).ordered
                 .select { |t| t.root_recording&.recordable_type == "Campfire" && t.root_recording.status == "active" }
    named = channels.find { |t| t.name.to_s.casecmp?(CHANNEL_NAME) }
    return named.root_recording.recordable if named

    home = hub.poles.find_by(canonical_key: "design_lab")&.projet_maison
    home&.salons&.find(&:enabled)&.root_recording&.recordable
  end

  def initialize(hub, member)
    @hub, @member = hub, member
  end

  def deliver!
    campfire = self.class.channel_for(@hub)
    return unless campfire

    campfire.lines.create!(creator: User.nova, rich_body: html)
  end

  private

  def html
    routes = Rails.application.routes.url_helpers
    text = I18n.t("internships.announcement.text", name: @member.display_name, city: @member.city)
    link = I18n.t("internships.announcement.link")
    "<div>#{ERB::Util.html_escape(text)} " \
      "<a href=\"#{ERB::Util.html_escape(routes.conceptio_interns_path)}\">#{ERB::Util.html_escape(link)}</a></div>"
  end
end
