# 2026-12-15 : calendrier unique. Réunit dans l'Agenda du hub (QG) les événements
# de tous les projets, sauf les séances Academy (voir Calendar::CalendrierUnique).
#
#   bin/rails calendar:merge_into_hub_calendar                          # lecture seule
#   CONFIRM=oui-reunir bin/rails calendar:merge_into_hub_calendar       # déplace
#
# ACTEUR=<e-mail> choisit l'admin du hub au nom de qui le geste est tracé
# (par défaut, le premier admin du hub). HUB_ID=<id> vise un seul hub.
namespace :calendar do
  desc "Réunit les événements de tous les projets dans l'Agenda du hub (CONFIRM=oui-reunir)"
  task merge_into_hub_calendar: :environment do
    gather = ENV["CONFIRM"] == "oui-reunir"
    puts(gather ? "[calendrier] DÉPLACEMENT" : "[calendrier] lecture seule (CONFIRM=oui-reunir pour déplacer)")

    hubs = ENV["HUB_ID"].present? ? Hub.where(id: ENV["HUB_ID"]) : Hub.all
    hubs.find_each do |hub|
      admins = User.where(id: hub.memberships.where(role: "admin").select(:user_id)).order(:id)
      admins = admins.where(email_address: ENV["ACTEUR"]) if ENV["ACTEUR"].present?
      actor = admins.first
      if actor.nil?
        puts "[calendrier] hub #{hub.id} : aucun admin trouvé, rien à faire"
        next
      end

      service = Calendar::CalendrierUnique.new(hub: hub, actor: actor)
      preview = service.apercu
      total = preview.sum(&:last)
      puts "[calendrier] hub #{hub.id} (#{hub.name}) : #{total} événement(s) dans #{preview.size} projet(s) (acteur ##{actor.id})"
      preview.each { |project, n| puts "  #{n.to_s.rjust(5)}  ##{project.id} #{project.name}#{" (archivé)" if project.archived?}" }
      next unless gather && total.positive?

      r = service.deplacer!
      puts "[calendrier] hub #{hub.id} : #{r.deplaces} déplacé(s) seuls, QG #{r.avant_qg} → #{r.apres_qg} événements"
    end
  end
end
