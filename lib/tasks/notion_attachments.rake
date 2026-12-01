# G9.3 (reste) — télécharge les vraies pièces jointes des pages Notion des
# événements calendaires → ActiveStorage sur la page (Document) de l'événement.
#
# ⚠️ Interroge l'API Notion EN DIRECT (URLs de fichiers signées, valides ~1 h) —
# PAS le dump. Nécessite un token d'intégration Notion ayant accès aux pages :
#
#   NOTION_TOKEN=secret_xxx bin/rails legacy:notion_attachments
#   # hub cible = Semisto (auto-détecté) ; HUB_SLUG=… pour forcer.
#
# Idempotent : rejouer n'attache jamais deux fois le même fichier.
namespace :legacy do
  desc "Télécharge les pièces jointes Notion des événements calendaires → ActiveStorage sur la page (Document). Requiert NOTION_TOKEN."
  task notion_attachments: :environment do
    token = ENV["NOTION_TOKEN"].presence
    abort("[legacy:notion_attachments] NOTION_TOKEN manquant — export NOTION_TOKEN=…") unless token

    hub =
      if ENV["HUB_SLUG"].present?
        Hub.find_by!(slug: ENV["HUB_SLUG"])
      else
        Hub.where("name ILIKE ? OR slug ILIKE ?", "%semisto%", "%semisto%").first ||
          (Hub.count == 1 ? Hub.first : abort("[legacy:notion_attachments] plusieurs hubs — préciser HUB_SLUG="))
      end
    creator = hub.memberships.find_by(role: "admin")&.user || hub.users.where(kind: "human").first
    abort("[legacy:notion_attachments] aucun créateur (admin) trouvé pour #{hub.slug}") unless creator

    Current.hub = hub if defined?(Current) && Current.respond_to?(:hub=)
    puts "[legacy:notion_attachments] hub=#{hub.slug} creator=#{creator.email_address}"

    importer = Legacy::NotionAttachmentsImporter.new(hub: hub, creator: creator)
    report = importer.run

    puts JSON.pretty_generate(report.to_h)
  end
end
