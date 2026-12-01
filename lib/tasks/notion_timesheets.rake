# Phase 0b Semos (D36) — reprise des timesheets Notion validées dans l'artifact
# d'affectation. Source : le dump figé `Reference/notion-timesheets-dump.json`.
#
#   DRY_RUN=1 bin/rails legacy:notion_timesheets          # à blanc (défaut) : tout est annulé
#   DRY_RUN=0 bin/rails legacy:notion_timesheets          # écriture
#   RAILS_ENV=production DUMP=/rails/Reference/notion-timesheets-dump.json HUB_SLUG=… bin/rails legacy:notion_timesheets
#
# Rattrapage d'octobre 2026 : `Reference/notion-timesheets-dump-2026-10.json` porte les
# 39 lignes Notion encore absentes (créées après le 1er dump, ou antidatées avant le
# 19/02 et donc filtrées par lui). Même commande avec DUMP=…-2026-10.json ; le rejeu
# du 1er dump reste sans effet (idempotent sur notion_id).
namespace :legacy do
  desc "Importe les timesheets Notion (Reference/notion-timesheets-dump.json) → Timesheet (hub Semisto). DRY_RUN=1 par défaut."
  task notion_timesheets: :environment do
    dump_path = ENV["DUMP"].presence || Rails.root.join("Reference", "notion-timesheets-dump.json").to_s
    abort("[legacy:notion_timesheets] dump introuvable : #{dump_path}") unless File.exist?(dump_path)
    rows = JSON.parse(File.read(dump_path), symbolize_names: true)
    abort("[legacy:notion_timesheets] dump vide ou mal formé") unless rows.is_a?(Array) && rows.any?

    hub =
      if ENV["HUB_SLUG"].present?
        Hub.find_by!(slug: ENV["HUB_SLUG"])
      else
        Hub.where("name ILIKE ? OR slug ILIKE ?", "%semisto%", "%semisto%").first ||
          (Hub.count == 1 ? Hub.first : abort("[legacy:notion_timesheets] plusieurs hubs — préciser HUB_SLUG="))
      end
    creator = hub.memberships.find_by(role: "admin")&.user || hub.users.where(kind: "human").first
    abort("[legacy:notion_timesheets] aucun créateur (admin) trouvé pour #{hub.slug}") unless creator

    dry = ENV.fetch("DRY_RUN", "1") != "0"
    Current.hub = hub if defined?(Current) && Current.respond_to?(:hub=)
    puts "[legacy:notion_timesheets] #{dry ? 'À BLANC (DRY_RUN=0 pour écrire)' : 'ÉCRITURE'} · hub=#{hub.slug} creator=#{creator.email_address} lignes=#{rows.size}"

    importer = Legacy::NotionTimesheetsImporter.new(hub: hub, creator: creator)
    ActiveRecord::Base.transaction do
      importer.run(rows)
      raise ActiveRecord::Rollback if dry
    end

    s = importer.summary
    puts JSON.pretty_generate(s.except(:duplicates, :corrections, :errors))
    puts "  doublons probables (#{s[:duplicates].size}) :"
    s[:duplicates].each { |d| puts "    - #{d[:worked_on]} #{d[:hours]} h #{d[:user]} → timesheet ##{d[:timesheet_id]} (notion #{d[:notion_id]})" }
    puts "  corrections sur des lignes existantes (#{s[:corrections].size}) :"
    s[:corrections].group_by { |c| c[:changes].sort }.each { |k, v| puts "    - #{k.join('+')} : #{v.size}" }
    puts "  km déjà remboursés via Notion, laissés à 0 (#{s[:km_already_reimbursed].size}) :"
    s[:km_already_reimbursed].each { |k| puts "    - #{k[:km]} km (#{k[:status]}) notion #{k[:notion_id]}" }
    puts "  erreurs (#{s[:errors].size}) :"
    s[:errors].first(20).each { |e| puts "    - #{e[:id]} : #{e[:error]}" }
    puts "  → rien n'a été écrit (à blanc)." if dry
  end
end
