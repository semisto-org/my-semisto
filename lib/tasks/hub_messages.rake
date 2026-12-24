# 2026-12-15 : déplacer les « Nouvelles du mois » du projet Semisto HQ vers la
# section Discussions du collectif (voir MySemisto::DemenagementDesNouvelles).
#
#   bin/rails hub_messages:move_monthly_news                          # lecture seule
#   CONFIRM=oui-deplacer bin/rails hub_messages:move_monthly_news     # déplace
#
# ACTEUR=<e-mail> choisit l'admin du hub au nom de qui le geste est tracé
# (par défaut, le premier admin du hub). HUB_ID=<id> vise un seul hub.
namespace :hub_messages do
  desc "Déplace les Nouvelles du mois du Semisto HQ vers la section Discussions (CONFIRM=oui-deplacer)"
  task move_monthly_news: :environment do
    deplacer = ENV["CONFIRM"] == "oui-deplacer"
    puts(deplacer ? "[nouvelles] DÉPLACEMENT" : "[nouvelles] lecture seule (CONFIRM=oui-deplacer pour déplacer)")

    hubs = ENV["HUB_ID"].present? ? Hub.where(id: ENV["HUB_ID"]) : Hub.where(id: Project.where(kind: "hq").select(:hub_id))
    hubs.find_each do |hub|
      # L'acteur écrit dans la section : un admin du hub qui en est membre actif.
      admins = User.where(id: hub.memberships.where(role: "admin").select(:user_id)).order(:id)
      admins = admins.where(email_address: ENV["ACTEUR"]) if ENV["ACTEUR"].present?
      actor = admins.find { |u| Bibliotheque.membre_actif?(u, hub) }
      if actor.nil?
        puts "[nouvelles] hub #{hub.id} : aucun admin membre actif trouvé, rien à faire"
        next
      end

      demenagement = MySemisto::DemenagementDesNouvelles.new(hub, actor: actor)
      liste = demenagement.a_deplacer.to_a
      puts "[nouvelles] hub #{hub.id} : #{liste.size} nouvelle(s) à déplacer (acteur ##{actor.id})"
      liste.each { |r| puts "  ##{r.id} #{r.created_at.to_date} #{r.recordable.title}" }
      next unless deplacer && liste.any?

      demenagement.deplacer!
      puts "[nouvelles] hub #{hub.id} : #{liste.size} déplacée(s)"
    end
  end
end
