# Backfill des CONTRIBUTIONS AU FONCTIONNEMENT legacy (#388).
#
# Le legacy portait `revenues.contribution_semisto_amount` sur chaque recette. À
# l'import, la colonne n'existait pas encore côté Terranova : le montant a été
# préservé dans les notes par `Legacy::Administratio::RevenueImporter#composed_notes`,
# sous la forme :
#
#   Contribution Semisto (legacy) : 123.45 €
#
# Ce script relit ces notes et repose le montant dans `revenues.contribution_cents`.
# Même patron que script/backfill_legacy_multi_allocations.rb.
#
# Idempotent : une recette qui porte déjà une contribution non nulle est ignorée,
# et le script peut être relancé sans double comptage.
#
# Usage (DRY-RUN par défaut — n'écrit rien) :
#   bin/rails runner script/backfill_legacy_contribution.rb
#   APPLY=1 bin/rails runner script/backfill_legacy_contribution.rb
#
# NB : les recettes issues du legacy sont identifiées via LegacyRef (table
# `revenues`), pour ne jamais toucher une recette saisie dans le nouveau Terranova.

require "bigdecimal"
require "bigdecimal/util"

MARKER = /Contribution Semisto \(legacy\)\s*:\s*(?<amount>[\d.,]+)\s*€/

apply = ENV["APPLY"] == "1"
stats = { matched: 0, done: 0, skipped_already_set: 0, skipped_over_total: 0, no_marker: 0 }

# Recettes d'origine legacy uniquement (le nouveau Terranova n'a pas de LegacyRef).
legacy_ids = LegacyRef.where(legacy_table: "revenues", new_type: "Revenue").pluck(:new_id)

puts "Recettes legacy retrouvées via LegacyRef : #{legacy_ids.size}"
puts apply ? "MODE : APPLY (écriture)" : "MODE : DRY-RUN (aucune écriture) — relancer avec APPLY=1"
puts

Revenue.where(id: legacy_ids).find_each do |revenue|
  text = revenue.notes&.to_plain_text.to_s
  match = MARKER.match(text)
  if match.nil?
    stats[:no_marker] += 1
    next
  end
  stats[:matched] += 1

  cents = (BigDecimal(match[:amount].tr(",", ".")) * 100).round.to_i

  if revenue.contribution_cents.to_i.positive?
    stats[:skipped_already_set] += 1
    puts "SKIP  ##{revenue.id} « #{revenue.name} » — contribution déjà posée (#{revenue.contribution_cents} c)"
    next
  end

  # Le modèle plafonne la contribution au TTC : on ne force pas une valeur invalide,
  # on la signale pour arbitrage humain.
  if cents > revenue.total_incl_vat_cents.to_i
    stats[:skipped_over_total] += 1
    puts "WARN  ##{revenue.id} « #{revenue.name} » — contribution legacy #{cents} c > TTC #{revenue.total_incl_vat_cents} c : à arbitrer à la main"
    next
  end

  puts "#{apply ? 'SET  ' : 'PLAN '} ##{revenue.id} « #{revenue.name} » → #{cents} c"
  revenue.update!(contribution_cents: cents) if apply
  stats[:done] += 1
end

puts
puts "Marqueur trouvé : #{stats[:matched]} · #{apply ? 'écrites' : 'à écrire'} : #{stats[:done]}"
puts "Ignorées (déjà posée) : #{stats[:skipped_already_set]} · (> TTC, à arbitrer) : #{stats[:skipped_over_total]}"
puts "Sans marqueur de contribution : #{stats[:no_marker]}"
