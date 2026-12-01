# OUVRIR LES SEMOS DANS UN HUB (epic #826, D9) — l'interrupteur.
#
#   bin/rails semos:ouvrir HUB=wallonie                          # SIMULATION — n'écrit rien
#   CONFIRM=oui-ouvrir bin/rails semos:ouvrir HUB=wallonie       # écrit
#   DATE=2026-11-01 …                                            # entrée en vigueur (défaut : aujourd'hui)
#
# Un hub sans règle n'a pas de Semos. Cette tâche pose la PREMIÈRE règle du hub,
# avec les réglages ratifiés le 2026-09-20 (`SemosPolicy::RATIFIED_2026_09_20` :
# fonte 3 %, crédit d'activation 5, plancher −5…), et crée les comptes système
# (émission, pot commun, fonte) et un portefeuille par pôle. Dès qu'elle est en
# vigueur, « Mes Semos » s'allume dans My Semisto et chaque membre peut activer
# son portefeuille en acceptant la charte.
#
# Elle refuse un hub qui a déjà une règle : la suivante se pose dans Réglages du
# hub › Semos, jamais en réécrivant celle-ci (une règle en vigueur ne bouge plus).
namespace :semos do
  desc "Ouvre les Semos dans un hub : première règle + comptes (simulation ; CONFIRM=oui-ouvrir pour écrire)"
  task ouvrir: :environment do
    ecrire = ENV["CONFIRM"] == "oui-ouvrir"
    hub = Hub.find_by(slug: ENV["HUB"].to_s)
    abort "[semos:ouvrir] hub introuvable — HUB=<slug> parmi : #{Hub.order(:slug).pluck(:slug).join(', ')}" unless hub
    date = ENV["DATE"].present? ? Date.parse(ENV["DATE"]) : Date.current

    puts "[semos:ouvrir] #{ecrire ? 'ÉCRITURE' : 'SIMULATION (rien n’est écrit)'} — hub « #{hub.name} »"
    if hub.semos_policies.exists?
      puts "  ce hub a déjà une règle Semos (depuis le #{hub.semos_policies.minimum(:effective_from)}) : rien à faire."
      next
    end

    reglages = SemosPolicy::RATIFIED_2026_09_20
    puts "  entrée en vigueur : #{date}"
    puts "  fonte #{Semos.percent(reglages[:demurrage_rate_bp])}/mois · crédit d'activation #{Semos.amount(reglages[:initial_credit_cents])} · " \
         "plancher #{Semos.amount(reglages[:member_floor_cents])} · étalement #{reglages[:history_spread_months]} mois"
    puts "  comptes : émission, pot commun, fonte + #{hub.poles.count} portefeuille(s) de pôle"
    unless ecrire
      puts
      puts "Pour écrire : CONFIRM=oui-ouvrir bin/rails semos:ouvrir HUB=#{hub.slug}#{" DATE=#{date}" if ENV['DATE'].present?}"
      next
    end

    SemosPolicy.transaction do
      hub.semos_policies.create!(reglages.merge(effective_from: date, note: "Réglages ratifiés le 2026-09-20 (Michael × Eric)"))
      SemosAccount.ensure_for!(hub)
    end
    puts "  ✓ Semos ouverts. « Mes Semos » s'allume dans My Semisto#{date > Date.current ? " le #{date}" : ''}."
  end
end

# L'HISTORIQUE RECONNU D'UN HUB (epic #826 phase 8, D28, D35) — lecture seule.
#
#   bin/rails semos:historique HUB=wallonie
#
# Ce que `SemosHistoryJob` créditera : pour chaque personne qui a pointé des
# heures « Semos » avant l'ouverture, ses heures, ce qu'elle a déjà reçu, son
# rythme mensuel, et si son portefeuille est ouvert. N'écrit rien : le crédit
# lui-même part tout seul, la nuit du 1er de chaque mois.
namespace :semos do
  desc "Liste l'historique reconnu d'un hub (lecture seule) : heures d'avant l'ouverture, reçu, rythme mensuel"
  task historique: :environment do
    hub = Hub.find_by(slug: ENV["HUB"].to_s)
    abort "[semos:historique] hub introuvable — HUB=<slug> parmi : #{Hub.order(:slug).pluck(:slug).join(', ')}" unless hub
    history = Semos::History.new(hub)
    summary = history.summary
    abort "[semos:historique] les Semos ne sont pas ouverts dans « #{hub.name} »." unless summary

    puts "[semos:historique] hub « #{hub.name} » — heures « Semos » jusqu'au #{summary.cutoff_on}, " \
         "étalées sur #{summary.spread_months} mois à partir du #{summary.first_month}"
    history.people.each do |person|
      etat = if person.wallet&.active? then "portefeuille actif"
      elsif person.wallet then "portefeuille #{person.wallet.status}"
      else "pas de portefeuille"
      end
      puts format("  %-32s %8s h · reçu %8s · ~%6s/mois · %s", person.user&.full_name.to_s.first(32), Semos.amount(person.hours_cents),
                  Semos.amount(person.granted_cents), Semos.amount((person.hours_cents.to_d / summary.spread_months).round.to_i), etat)
    end
    puts "  total : #{Semos.amount(summary.hours_cents)} h, #{summary.people} personne(s) dont #{summary.with_wallet} avec portefeuille · " \
         "reçu #{Semos.amount(summary.granted_cents)} · rythme ~#{Semos.amount(summary.monthly_cents)} Semos/mois"
  end
end
