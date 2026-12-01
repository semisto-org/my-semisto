# LE PRIX DE BASE D'UNE FORMATION (2026-10-07) — reprise des prix saisis à côté.
#
#   bin/rails academio:prix_de_base                          # SIMULATION — n'écrit rien
#   CONFIRM=oui-copier bin/rails academio:prix_de_base       # écrit
#
# Jusqu'ici, « Réglages de la formation » écrivait le prix et l'acompte sur le
# PROJET (`projects.price_cents` / `deposit_cents`), que rien ne lisait : le
# formulaire public, le dû et les codes promo facturent le premier tarif de la
# formation (`ParticipantList#base_category`). Le champ des Réglages écrit
# désormais ce tarif. Cette tâche liste les formations dont le projet porte un
# prix, à côté de leur tarif de base, et — avec CONFIRM — RECOPIE le prix du
# projet là seulement où le tarif manque ou est à 0 €. Un tarif déjà chiffré
# n'est jamais écrasé : c'est lui qu'on facturait, il fait foi.
namespace :academio do
  desc "Reprend le prix posé sur le projet dans le tarif de base (simulation ; CONFIRM=oui-copier pour écrire)"
  task prix_de_base: :environment do
    ecrire = ENV["CONFIRM"] == "oui-copier"
    euros = ->(cents) { format("%.2f €", cents.to_i / 100.0) }

    puts "[academio:prix_de_base] #{ecrire ? 'ÉCRITURE' : 'SIMULATION (rien n’est écrit)'}"
    puts
    a_copier = 0
    Project.where(kind: "academy", is_template: false)
           .where("price_cents > 0 OR deposit_cents > 0").order(:hub_id, :id).find_each do |projet|
      base = projet.base_tariff
      copier = base.nil? || base.price_cents.to_i.zero?
      tarif = base ? "tarif « #{base.label} » #{euros.(base.price_cents)} / acompte #{euros.(base.deposit_cents)}" : "aucun tarif"
      verdict = copier ? "→ À RECOPIER" : (base.price_cents == projet.price_cents ? "= identique" : "≠ le tarif fait foi")
      puts format("  P%-5d %-45s projet %s / acompte %s · %s  %s",
                  projet.id, projet.name.truncate(45), euros.(projet.price_cents), euros.(projet.deposit_cents), tarif, verdict)
      next unless copier

      a_copier += 1
      next unless ecrire

      createur = projet.creator || projet.hub.users.first
      projet.participant_list_root(creator: createur).recordable.update_base_price!(
        { price_euros: projet.price_cents / 100.0, deposit_euros: projet.deposit_cents / 100.0 }, creator: createur
      )
    end
    puts
    puts "#{a_copier} formation(s) à recopier."
    puts ecrire ? "→ recopiées." : "→ relire la liste, puis : CONFIRM=oui-copier bin/rails academio:prix_de_base"
  end
end
