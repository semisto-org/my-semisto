# #1059 (ISC-951) — QUI PORTE LE DROIT DE COORDINATION DESIGN, ET DEPUIS QUAND.
#
#   bin/rails conceptio:coordination_audit            # tous les hubs
#   bin/rails conceptio:coordination_audit HUB=wallonie
#
# Depuis le 2026-09-03, le grant `conceptio` fait voir et coordonner TOUS les
# chantiers design de son hub. Onze personnes le portaient déjà quand la règle
# n'ouvrait rien — plusieurs héritées du temps où il servait aussi aux étudiants
# du cursus. Élargir le droit sans pouvoir dire qui le porte serait ouvrir une
# porte sans regarder la pièce.
#
# LECTURE SEULE, sans exception : la tâche ne révoque rien, ne crée rien,
# n'envoie rien. Le tri est un geste de Michael — un agent qui retirerait un
# grant « en trop » retirerait un accès à quelqu'un qui travaille.
namespace :conceptio do
  desc "Qui porte le grant Design Labs (droit de coordination), par hub. Lecture seule. HUB=slug pour n'en voir qu'un."
  task coordination_audit: :environment do
    hubs = Hub.order(:name)
    hubs = hubs.where(slug: ENV["HUB"]) if ENV["HUB"].present?

    hubs.each do |hub|
      grants = InterfaceGrant.where(hub: hub, interface: "conceptio")
                             .includes(:user, :granted_by).order(:created_at, :id).to_a
      chantiers = Project.in_hub(hub).active.where(kind: "design", is_template: false)
      admins = Membership.where(hub: hub, role: "admin").pluck(:user_id).to_set

      puts ""
      puts "── #{hub.name} (#{hub.slug}) ─ #{chantiers.count} chantier(s) design actif(s) ouverts par le grant"
      puts "   #{grants.size} porteur(s) du droit de coordination"

      if grants.empty?
        puts "   (personne — la lentille n'est ouverte à personne sur ce hub)"
        next
      end

      grants.each do |grant|
        user = grant.user
        # « Membre de combien de chantiers » : la mesure de ce que le grant AJOUTE
        # réellement à cette personne. Zéro sur trente-sept, c'est quelqu'un que la
        # coordination fait entrer partout sans qu'il soit nulle part.
        membre_de = ProjectMembership.where(user_id: user.id, project_id: chantiers.select(:id)).count
        # « Contact-porteur du CRM » : la personne est-elle, sous son identité CRM,
        # le porteur désigné d'un chantier ? Un porteur de projet client n'est pas
        # un coordinateur — c'est justement le genre de grant à regarder deux fois.
        contacts = Contact.where(hub: hub, member_id: user.member_id).select(:id)
        porteur = user.member_id.present? && ProjectHolder.where(contact_id: contacts).exists?

        # `full_name`, jamais `display_name` : depuis #1063 ce dernier rend le
        # PRÉNOM seul, et un audit de droits qui listerait « Julie » et « Colette »
        # ne permettrait pas de reconnaître qui l'on retire.
        puts format("   · %-44s %-11s %-10s %s%s",
                    "#{user.full_name} <#{user.email_address}>",
                    grant.created_at.to_date.to_s,
                    admins.include?(user.id) ? "admin hub" : "membre",
                    "membre de #{membre_de}/#{chantiers.count} chantier(s)",
                    porteur ? " · contact-porteur CRM" : "")
      end
    end
    puts ""
    puts "Lecture seule — aucun grant n'a été touché. Le tri se fait à la main, depuis Adminland → Personnes."
  end
end
