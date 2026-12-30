# Rattrape les adhésions offertes aux clients du Design Labs déjà facturés.
#
#   bin/rails conceptio:design_client_memberships          # rapport seul
#   bin/rails conceptio:design_client_memberships APPLY=1  # écrit
#
# Pourquoi une tâche en plus de l'invariant sur `Revenue` : la règle (« un client
# du Design Labs devient membre pour un an à titre gratuit à dater de l'émission
# de sa première facture ») est arrivée le 2026-08-13, et les chantiers facturés
# AVANT ce jour ne repasseront jamais par le passage hors brouillon qui la
# déclenche. Sans rattrapage, la règle ne vaudrait que pour l'avenir — alors
# qu'elle décrit ce qui EST vrai depuis toujours côté Semisto.
#
# Le courriel de bienvenue ne part PAS au rattrapage (`WELCOME=1` pour le
# forcer) : écrire « bienvenue » à quelqu'un dont le chantier est fini depuis
# deux ans se lit comme une erreur, pas comme une attention.
namespace :conceptio do
  desc "Adhésion offerte (1 an) aux clients de chantiers design déjà facturés. APPLY=1 pour écrire, WELCOME=1 pour envoyer les courriels."
  task design_client_memberships: :environment do
    apply = ENV["APPLY"].present?
    welcome = ENV["WELCOME"].present?

    # La PREMIÈRE facture de chaque projet design : c'est elle qui date l'année.
    first = Revenue.joins(:project).where(projects: { kind: "design" })
                       .where.not(status: "draft").order(:date, :id)
                       .group_by(&:project_id).transform_values(&:first)

    created = 0
    already = 0
    without_bearer = 0
    rows = []

    first.each_value do |revenue|
      contacts = DesignClientMembership.holders(revenue.project)
      if contacts.empty?
        without_bearer += 1
        next
      end

      contacts.each do |contact|
        member = Member.find_by(email: contact.email.to_s.strip.downcase)
        if member&.member_enrollments&.exists?(hub_id: revenue.hub_id)
          already += 1
          next
        end
        created += 1
        rows << "#{contact.display_name} <#{contact.email}> — #{revenue.project.name}, facturé le #{revenue.date || '?'}"
        next unless apply
        DesignClientMembership.grant!(contact: contact, hub: revenue.hub, structure: revenue.structure,
                                      on: revenue.date || Date.current, send_welcome: welcome)
      end
    end

    puts "Projets design facturés : #{first.size}"
    puts "  adhésions à créer : #{created}#{apply ? ' (CRÉÉES)' : ''}"
    puts "  clients déjà membres : #{already}"
    puts "  projets facturés sans porteur désigné : #{without_bearer}"
    puts "  courriels de bienvenue : #{apply && welcome ? 'envoyés' : 'non envoyés'}"
    puts "  (simulation — relancer avec APPLY=1)" unless apply
    rows.first(20).each { |row| puts "    · #{row}" }
  end
end
