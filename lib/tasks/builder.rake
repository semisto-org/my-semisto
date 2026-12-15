# Retrait du Terranova Builder (décision de Michael, 2026-12-15).
#
# Le Builder vivait dans un hub à part, « Terranova » (slug `terranova`), créé
# pour lui seul : un projet « HQ » vide et le projet « Terranova Builder » qui
# portait les demandes de l'équipe. Le code ne crée plus ce hub ; cette tâche
# supprime ce qui en reste, avec les demandes, leurs commentaires, leurs voix,
# leurs étiquettes et les notifications qui en parlaient.
#
#   bin/rails builder:remove_product_hub                       # inventaire, rien n'est touché
#   CONFIRM=oui-supprimer bin/rails builder:remove_product_hub # suppression, irréversible
#
# Tout se passe dans UNE transaction : une erreur au milieu ne laisse rien à
# moitié supprimé. Idempotente : relancée après coup, elle dit qu'il n'y a plus
# rien à faire.
namespace :builder do
  desc "Supprime le hub « Terranova » et le Terranova Builder (inventaire sans CONFIRM=oui-supprimer)"
  task remove_product_hub: :environment do
    hub = Hub.find_by(slug: "terranova")
    projets = Project.where(kind: "builder")
    projets = projets.or(Project.where(hub_id: hub.id)) if hub
    projet_ids = projets.pluck(:id)
    recordings = Recording.where(bucket_type: "Project", bucket_id: projet_ids)

    inventaire = {
      "Hub « Terranova »" => hub ? 1 : 0,
      "Projets" => projet_ids.size,
      "Demandes du Builder" => BuilderRequest.count,
      "Recordings (demandes, commentaires, outils)" => recordings.count,
      "Voix « Moi aussi »" => BuilderVote.count,
      "Étiquettes posées" => BuilderRequestTag.count,
      "Notifications" => Notification.where(recording_id: recordings.select(:id))
                                     .or(Notification.where(kind: %w[builder_status builder_merge])).count,
      "Accès « builder »" => InterfaceGrant.where(interface: "builder").count,
      "Personnes du hub" => hub ? hub.memberships.count : 0,
      "Adhésions rattachées au hub" => hub ? MemberEnrollment.where(hub_id: hub.id).count : 0
    }
    inventaire.each { |libelle, n| puts format("  %-45s %d", libelle, n) }

    if inventaire.values.sum.zero?
      puts "Rien à supprimer : le Builder et son hub sont déjà partis."
      next
    end

    unless ENV["CONFIRM"] == "oui-supprimer"
      puts "Inventaire seulement. Pour supprimer : CONFIRM=oui-supprimer bin/rails builder:remove_product_hub"
      next
    end

    ActiveRecord::Base.transaction do
      # Les notifications d'abord : elles pointent des recordings qu'on va
      # détruire, et celles du Builder n'avaient pas de hub.
      Notification.where(recording_id: recordings.select(:id))
                  .or(Notification.where(kind: %w[builder_status builder_merge])).delete_all
      InterfaceGrant.where(interface: "builder").delete_all

      # Les recordings des plus profonds aux racines : un commentaire part avant
      # sa demande, une liste avant son outil.
      recordings.order(Arel.sql("parent_id IS NULL, id DESC")).each(&:destroy!)
      BuilderVote.delete_all
      BuilderRequestTag.delete_all
      BuilderRequest.find_each(&:destroy!)

      if hub
        # Accès tracés depuis ce hub (Planto, par exemple) : ils restent, seule
        # la trace d'origine disparaît.
        InterfaceGrant.where(source_hub_id: hub.id).update_all(source_hub_id: nil)
        # La garde « dernier admin » protège un hub vivant ; ici on supprime le
        # hub lui-même.
        hub.memberships.delete_all
        # Les adhésions d'abord : `Hub` détruirait ses structures avant elles,
        # et une adhésion tient à sa structure.
        MemberEnrollment.where(hub_id: hub.id).find_each(&:destroy!)
        hub.reload.destroy!
      end
      Project.where(id: projet_ids).find_each(&:destroy!)
    end
    puts "Supprimé : le hub « Terranova » et le Terranova Builder n'existent plus."
  end
end
