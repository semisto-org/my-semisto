# #880 — remettre les événements d'un calendrier orphelin dans le QG du hub,
# puis mettre le projet source à la corbeille.
#
# Michael, 2026-08-24 : « les événements de "Calendrier Semisto" devraient
# maintenant se trouver dans le projet HQ ». Ce projet n'a aucun membre, donc
# aucun candidat organisateur : les événements y sont sans public.
#
# La tâche est IDEMPOTENTE. Rejouée, elle ne trouve plus rien à déplacer et ne
# crée rien. Elle refuse son propre résultat si le décompte ne tombe pas juste —
# une exception vaut mieux qu'un calendrier amputé découvert trois semaines plus
# tard.
#
#   # DEV / recette :
#   bin/rails calendar:move_to_hq
#
#   # PROD — À LANCER PAR MICHAEL, jamais par un agent, et jamais en collant du
#   # code dans une console. Depuis le conteneur :
#   RAILS_ENV=production bin/rails calendar:move_to_hq
#
#   # Variantes :
#   HUB_SLUG=semisto-wallonie bin/rails calendar:move_to_hq   # hub explicite
#   SOURCE="Calendrier Semisto" bin/rails calendar:move_to_hq # autre source
#   TRASH=0 bin/rails calendar:move_to_hq                     # déplacer sans jeter
#   DRY_RUN=1 bin/rails calendar:move_to_hq                   # compter, ne rien toucher
namespace :calendar do
  desc "Déplace les événements de « Calendrier Semisto » vers le QG du hub, puis met la source à la corbeille."
  task move_to_hq: :environment do
    hub =
      if ENV["HUB_SLUG"].present?
        Hub.find_by!(slug: ENV["HUB_SLUG"])
      else
        Hub.where("name ILIKE ? OR slug ILIKE ?", "%semisto%", "%semisto%").first ||
          (Hub.count == 1 ? Hub.first : abort("[calendar:move_to_hq] plusieurs hubs — préciser HUB_SLUG="))
      end
    source_name = ENV.fetch("SOURCE", "Calendrier Semisto")
    Current.hub = hub if defined?(Current) && Current.respond_to?(:hub=)

    source = hub.projects.find_by(name: source_name)
    if source.nil?
      puts "[calendar:move_to_hq] aucun projet « #{source_name} » dans #{hub.slug} — rien à faire."
      next
    end

    cible = hub.hq_project
    entrees = ->(p) { p ? p.recordings.where(recordable_type: "ScheduleEntry").count : 0 }
    puts "[calendar:move_to_hq] hub=#{hub.slug} source=« #{source.name} » (#{entrees.call(source)} événements) " \
         "cible=« #{cible&.name || "QG (à créer)"} » (#{entrees.call(cible)} événements)"

    if ENV["DRY_RUN"].present?
      puts "[calendar:move_to_hq] DRY_RUN — rien n'a été touché."
      next
    end

    resultat = Calendar::HqConsolidation.new(hub: hub, source_name: source_name,
                                             trash_source: ENV["TRASH"] != "0").call
    if resultat.nil?
      puts "[calendar:move_to_hq] source introuvable — rien à faire."
      next
    end

    puts "[calendar:move_to_hq] AVANT  source=#{resultat.avant_source}  QG=#{resultat.avant_cible}"
    puts "[calendar:move_to_hq] APRÈS  source=#{resultat.restants}  QG=#{resultat.apres_cible}  " \
         "(déplacés : #{resultat.deplaces})"
    puts "[calendar:move_to_hq] source mise à la corbeille : #{resultat.corbeille ? "oui" : "non"}"
  end
end
