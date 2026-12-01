# G7 — import du calendrier Notion « Calendrier Semisto » (526 événements) → ScheduleEntry.
#
# Source : le dump figé committé `Reference/notion-calendar-dump.json` (extrait via MCP
# Notion). L'importeur lit CE fichier, jamais Notion. Idempotent (rejouable, zéro doublon).
#
#   # DEV (ce qui est fait dans la PR) :
#   bin/rails legacy:notion_calendar
#
#   # PROD (étape séparée, soumise au feu vert de Michael — NE PAS lancer sans accord) :
#   RAILS_ENV=production bin/rails legacy:notion_calendar
#   # (crée les projets de pôle réels + 526 entrées ; hub cible = Semisto, HUB_SLUG=… si besoin)
namespace :legacy do
  desc "Importe le calendrier Notion (Reference/notion-calendar-dump.json) → ScheduleEntry (hub Semisto)."
  task notion_calendar: :environment do
    dump_path = ENV["NOTION_CALENDAR_DUMP"].presence ||
                Rails.root.join("Reference", "notion-calendar-dump.json").to_s
    abort("[legacy:notion_calendar] dump introuvable : #{dump_path}") unless File.exist?(dump_path)

    events = JSON.parse(File.read(dump_path), symbolize_names: true)
    abort("[legacy:notion_calendar] dump vide ou mal formé") unless events.is_a?(Array) && events.any?

    hub =
      if ENV["HUB_SLUG"].present?
        Hub.find_by!(slug: ENV["HUB_SLUG"])
      else
        Hub.where("name ILIKE ? OR slug ILIKE ?", "%semisto%", "%semisto%").first ||
          (Hub.count == 1 ? Hub.first : abort("[legacy:notion_calendar] plusieurs hubs — préciser HUB_SLUG="))
      end
    creator = hub.memberships.find_by(role: "admin")&.user || hub.users.where(kind: "human").first
    abort("[legacy:notion_calendar] aucun créateur (admin) trouvé pour #{hub.slug}") unless creator

    Current.hub = hub if defined?(Current) && Current.respond_to?(:hub=)
    puts "[legacy:notion_calendar] hub=#{hub.slug} creator=#{creator.email_address} events=#{events.size}"

    importer = Legacy::NotionCalendarImporter.new(hub: hub, creator: creator)
    importer.run(events)

    puts JSON.pretty_generate(importer.summary)
    puts "  → LegacyUnresolvedRef en base : #{LegacyUnresolvedRef.count}"
  end
end
