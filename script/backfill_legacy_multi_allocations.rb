# Backfill des ventilations MULTI-projets legacy (29 dépenses attendues).
#
# À l'import, les dépenses legacy ventilées sur plusieurs projets n'étaient pas
# représentables (1 projet max) : le détail intégral a été préservé dans les notes
# sous la forme :
#
#   Ventilation legacy sur N projets :
#   - Academy::Training #42 : 123.45 € — note éventuelle
#   - PoleProject #7 : 67.89 €
#
# Ce script relit ces notes, résout chaque cible via LegacyRef (mêmes tables que
# l'importeur) et crée les ExpenseAllocation correspondantes. Idempotent : une
# dépense qui a déjà des ventilations est ignorée.
#
# Usage (dry-run par défaut) :
#   bin/rails runner script/backfill_legacy_multi_allocations.rb
#   APPLY=1 bin/rails runner script/backfill_legacy_multi_allocations.rb
#
# NB : la ventilation auto « projet unique → 100 % du HT » est couverte par la
# migration CreateExpenseAllocations — ce script ne traite que le multi.

HEADER = /Ventilation legacy sur \d+ projets/
LINE   = /^-\s*(?<type>[\w:]+)\s+#(?<id>\d+)\s*:\s*(?<amount>[\d.,]+)\s*€(?:\s*—\s*(?<note>.*))?$/

apply = ENV["APPLY"] == "1"
tables = Legacy::Administratio::BaseImporter::PROJECTABLE_TABLES

resolve = lambda do |type, legacy_id|
  table = tables[type]
  next nil if table.nil?
  record = LegacyRef.for(table, legacy_id)&.new_record
  case record
  when Project then record
  when Participant then record.recording.bucket
  end
end

stats = { done: 0, skipped_has_allocations: 0, unresolved: 0, lines: 0 }

Expense.find_each do |expense|
  text = expense.notes&.to_plain_text.to_s
  next unless text.match?(HEADER)

  if expense.allocations.any?
    stats[:skipped_has_allocations] += 1
    puts "SKIP  ##{expense.id} « #{expense.name} » — a déjà #{expense.allocations.count} ventilation(s)"
    next
  end

  entries = text.lines.map(&:strip).filter_map { |l| LINE.match(l) }
  if entries.empty?
    puts "WARN  ##{expense.id} — marqueur présent mais aucune ligne parsée"
    next
  end

  rows = entries.map do |m|
    project = resolve.call(m[:type], m[:id])
    { project: project, cents: (BigDecimal(m[:amount].tr(",", ".")) * 100).round.to_i,
      note: m[:note].to_s.strip, raw: "#{m[:type]} ##{m[:id]}" }
  end

  missing = rows.select { |r| r[:project].nil? }
  if missing.any?
    stats[:unresolved] += 1
    puts "UNRES ##{expense.id} « #{expense.name} » — cibles non résolues : #{missing.map { |r| r[:raw] }.join(', ')}"
    next
  end

  puts "OK    ##{expense.id} « #{expense.name} » (HT #{expense.amount_excl_vat_cents} c) → " +
       rows.map { |r| "#{r[:project].name}=#{r[:cents]}c" }.join(" · ")
  stats[:lines] += rows.size

  if apply
    Expense.transaction do
      rows.each { |r| expense.allocations.create!(project: r[:project], amount_cents: r[:cents], note: r[:note]) }
      expense.update_column(:project_id, rows.first[:project].id) # miroir déprécié
    end
  end
  stats[:done] += 1
end

puts "\n#{apply ? 'APPLIQUÉ' : 'DRY-RUN'} — dépenses traitées : #{stats[:done]}, lignes : #{stats[:lines]}, " \
     "déjà ventilées : #{stats[:skipped_has_allocations]}, non résolues : #{stats[:unresolved]}"
