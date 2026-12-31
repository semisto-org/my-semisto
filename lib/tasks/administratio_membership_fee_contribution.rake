# Recettes (2026-10-21) — une cotisation va tout entière au fonctionnement de
# l'ASBL : sa « Contribution au fonctionnement » vaut son montant TTC. Les
# recettes créées depuis sont posées ainsi (StripeLedger, Rapprochement) ; ceci
# rattrape les existantes.
#
#   bin/rails administratio:membership_fee_contribution                         # SIMULATION — n'écrit rien
#   CONFIRM=oui-contribuer bin/rails administratio:membership_fee_contribution  # écrit
#
# Une cotisation = une recette d'origine « cotisation » ou de catégorie
# « Cotisations ». Seul `contribution_cents` change, et seulement s'il diffère
# du TTC. L'écriture passe par `update!`, donc chaque recette garde la ligne
# « modification » à son historique ; une pièce d'exercice clôturé est refusée
# et listée.
namespace :administratio do
  desc "Met la contribution au fonctionnement des cotisations à 100 % (simulation ; CONFIRM=oui-contribuer pour écrire)"
  task membership_fee_contribution: :environment do
    write = ENV["CONFIRM"] == "oui-contribuer"
    puts "[administratio:membership_fee_contribution] #{write ? 'ÉCRITURE' : 'SIMULATION (rien n’est écrit)'}"
    puts
    euros = ->(cents) { format("%.2f €", cents.to_i / 100.0).tr(".", ",") }

    revenues = Revenue.where(origine_interne: "cotisation").or(Revenue.where(category: "Cotisations"))
                      .where("total_incl_vat_cents > 0")
                      .where("contribution_cents IS DISTINCT FROM total_incl_vat_cents")
                      .order(:date, :id).to_a

    revenues.each do |r|
      puts format("  %-12s %s  %-45s %10s  contribution %s → %s", r.piece_reference || "R#{r.id}", r.date || "—",
                  r.name.to_s.truncate(45), euros.(r.total_incl_vat_cents), euros.(r.contribution_cents), euros.(r.total_incl_vat_cents))
    end
    puts
    puts "#{revenues.size} cotisation(s) à corriger"

    if write
      done = revenues.count do |r|
        r.update!(contribution_cents: r.total_incl_vat_cents)
      rescue ActiveRecord::ActiveRecordError => e
        puts "  ✗ #{r.piece_reference || "R#{r.id}"} : #{e.message}"
        false
      end
      puts "→ #{done} corrigée(s)."
    else
      puts "→ relire la liste, puis : CONFIRM=oui-contribuer bin/rails administratio:membership_fee_contribution"
    end
  end
end
