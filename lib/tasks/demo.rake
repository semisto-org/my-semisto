# #893 — les deux projets de DÉMONSTRATION : les monter, les regarder, les retirer.
#
# La règle qui gouverne ces trois tâches : l'agent livre l'OUTIL et la procédure,
# il ne peuple jamais la production de son propre chef. Le lancement en prod
# appartient à Michael.
#
#   # Voir ce qu'il y a, sans rien toucher :
#   bin/rails demo:status
#
#   # Monter les deux projets (idempotent — relançable sans créer de doublons) :
#   bin/rails demo:seed
#
#   # Les retirer, eux et tout ce qu'ils ont produit :
#   bin/rails demo:clear
#
#   # Variantes communes :
#   HUB_SLUG=semisto-wallonie bin/rails demo:seed    # hub explicite (obligatoire si plusieurs)
#   USER_EMAIL=m.brasseur@exemple.org bin/rails demo:seed  # porteur explicite
#   DRY_RUN=1 bin/rails demo:clear                   # compter, ne rien détruire
#
#   # PROD — depuis le conteneur, et par Michael :
#   RAILS_ENV=production bin/rails demo:seed
#   RAILS_ENV=production CONFIRM=<slug-du-hub> bin/rails demo:clear
#
# La procédure complète, avec ce qu'il faut vérifier avant une présentation, est
# dans `docs/demo-projects.md`.
namespace :demo do
  def demo_hub
    if ENV["HUB_SLUG"].present?
      Hub.find_by!(slug: ENV["HUB_SLUG"])
    else
      Hub.count == 1 ? Hub.first : abort("[demo] plusieurs hubs en base — préciser HUB_SLUG=")
    end
  end

  def demo_user(hub)
    return User.find_by!(email_address: ENV["USER_EMAIL"]) if ENV["USER_EMAIL"].present?

    hub.users.where(kind: "human").order(:id).first ||
      abort("[demo] aucun membre humain dans #{hub.slug} — préciser USER_EMAIL=")
  end

  desc "Ce que la démonstration occupe aujourd'hui dans le hub (ne touche à rien)."
  task status: :environment do
    hub = demo_hub
    projets = hub.projects.demos.to_a
    if projets.empty?
      puts "[demo:status] #{hub.slug} — aucun projet de démonstration."
    else
      projets.each do |p|
        compte = p.recordings.group(:recordable_type).count.sort.to_h
        puts "[demo:status] ##{p.id} #{p.name} (#{p.status}) — #{p.recordings.count} enregistrements"
        puts "              #{compte.inspect}"
      end
    end
    puts "[demo:status] contacts de démonstration : #{hub.contacts.demos.count}"
  end

  desc "Monte les deux projets de démonstration (formation + design). Idempotent."
  task seed: :environment do
    hub = demo_hub
    user = demo_user(hub)
    # `Current.hub` sert au scoping ; `Current.user` reste VIDE, et c'est ce qui
    # garantit le silence — toute la notification de l'app est gardée dessus.
    Current.hub = hub

    resultat = Demo::Seeder.new(hub: hub, user: user).call
    resultat.projects.each do |p|
      puts "[demo:seed] ##{p.id} #{p.name} — #{p.recordings.count} enregistrements, #{p.tools.count} outils"
    end
    puts "[demo:seed] #{resultat.created} projet(s) créé(s), #{resultat.existing} déjà là (complété)."
    puts "[demo:seed] retrait : bin/rails demo:clear"
  end

  desc "Retire les projets de démonstration et tout ce qu'ils ont produit."
  task clear: :environment do
    hub = demo_hub
    dry = ENV["DRY_RUN"].present?

    # Une SUPPRESSION se confirme (règle Michael, 2026-08-05). Le retrait est
    # borné aux lignes marquées `demo` et refuse un projet qui porte de la
    # comptabilité — mais il DÉTRUIT, il ne met pas à la corbeille : il n'y a
    # rien à restaurer le lendemain. Et le hub se devine (un seul en base) ou se
    # passe en variable, si bien qu'une faute de frappe vise un vrai hub.
    #
    # On exige donc de nommer le hub qu'on vise. `CONFIRM=1` ne prouverait que
    # la lecture du message d'erreur ; recopier le slug prouve qu'on sait sur
    # quoi on tire. `DRY_RUN`, qui ne touche à rien, n'est pas concerné.
    if !dry && ENV["CONFIRM"] != hub.slug
      abort "[demo:clear] suppression DÉFINITIVE des données de démonstration de « #{hub.slug} ».\n" \
            "              Pour voir ce qui partirait sans rien toucher : DRY_RUN=1 bin/rails demo:clear\n" \
            "              Pour confirmer : CONFIRM=#{hub.slug} bin/rails demo:clear"
    end

    begin
      resultat = Demo::Teardown.new(hub: hub).call(dry_run: dry)
    rescue Demo::Teardown::Bloque => e
      abort "[demo:clear] #{e.message}"
    end

    if resultat.projects.empty?
      puts "[demo:clear] #{hub.slug} — aucun projet de démonstration, rien à retirer."
    else
      prefixe = dry ? "[demo:clear] (DRY_RUN) à retirer" : "[demo:clear] retiré"
      puts "#{prefixe} : #{resultat.projects.size} projet(s), #{resultat.recordings} enregistrements, " \
           "#{resultat.contacts} contact(s)."
      resultat.projects.each { |nom| puts "              · #{nom}" }
    end
  end
end
