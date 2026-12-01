# #413 — la simulation « qui déclenche, quel jour, combien » : reproductible,
# lecture seule, et fidèle par construction — elle interroge le prédicat du job
# lui-même (aucune copie de la règle, donc aucune dérive possible).
namespace :membership do
  desc "Simule le renouvellement à une date (ON=AAAA-MM-JJ, défaut aujourd'hui) — n'écrit rien"
  task simulate_renewals: :environment do
    on = ENV["ON"].present? ? Date.parse(ENV["ON"]) : Date.current
    job = MembershipRenewalsJob.new
    due = []
    retenues = Hash.new(0)
    MemberEnrollment.includes(:membership_fees, :member, :hub).find_each do |enrollment|
      if job.send(:due_for_renewal?, enrollment, on)
        due << enrollment
      else
        through = enrollment.paid_through
        raison = if through.nil? then "jamais cotisé"
        elsif through > on + MembershipRenewalsJob::RENEWAL_WINDOW then "couverture longue"
        elsif !enrollment.coverage_paid? then "couverture OFFERTE (garde #413)"
        else "cotisation pending en attente"
        end
        retenues[raison] += 1
      end
    end
    puts "Simulation au #{on} (fenêtre #{MembershipRenewalsJob::RENEWAL_WINDOW.inspect}) — RIEN n'est écrit"
    puts "Déclencheraient : #{due.size}"
    due.group_by { |e| e.membership_type }.each { |type, list| puts "  #{type} : #{list.size}" }
    due.first(10).each { |e| puts "  → #{e.member&.name} (#{e.hub&.name}, couvert jusqu'au #{e.paid_through})" }
    puts "Retenues :"
    retenues.each { |raison, n| puts "  #{raison} : #{n}" }
  end

  # #413 — la campagne de conversion des adhésions offertes, vue d'avance : par hub,
  # combien recevraient l'email de valeur, combien sont prêts pour l'invitation,
  # combien attendent la fin du délai. Lecture seule (ON=AAAA-MM-JJ).
  desc "Simule la campagne de conversion des adhésions offertes (ON=AAAA-MM-JJ) — n'écrit rien"
  task simulate_conversion: :environment do
    on = ENV["ON"].present? ? Date.parse(ENV["ON"]) : Date.current
    puts "Campagne de conversion au #{on} (délai #{OfferedMembershipConversion::GAP.inspect}) — RIEN n'est écrit"
    Hub.find_each do |hub|
      campaign = OfferedMembershipConversion.new(hub, on: on)
      targets = campaign.targets
      next if targets.empty?

      puts "#{hub.name} : #{targets.size} adhésion(s) offerte(s) visée(s)"
      puts "  1. email de valeur à envoyer : #{campaign.value_pending.size}"
      puts "  2. invitation prête : #{campaign.invitation_ready.size} · en attente du délai : #{campaign.invitation_waiting.size}"
      targets.group_by { |e| e.membership_fees.select(&:paid?).max_by(&:ends_on)&.source }
        .each { |source, list| puts "  couverture #{source} : #{list.size}" }
    end
  end
end
