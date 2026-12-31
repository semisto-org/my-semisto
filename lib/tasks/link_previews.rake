# Les aperçus des liens Google (Docs, Sheets, Slides, Drive) pour les messages
# qui n'en ont pas, ou pas pour chacun de leurs liens — d'abord l'historique
# Slack, importé en masse (`insert_all`) donc sans job d'aperçu — et le nom des
# cartes Google déjà là, une fois le jeton Drive en place (`Plans/GoogleDrive.md`). À blanc sans CONFIRM.
#
#   bin/rails link_previews:google                      # compte, n'écrit rien
#   CONFIRM=oui-apercus bin/rails link_previews:google  # programme les jobs, rafraîchit les cartes
namespace :link_previews do
  desc "Aperçus des liens Google pour les messages qui n'en ont pas. À blanc sans CONFIRM=oui-apercus."
  task google: :environment do
    dry_run = ENV["CONFIRM"] != "oui-apercus"
    reason = 'https?://(docs|drive)\.google\.com/'

    messages = 0
    [ CampfireLine, PingMessage ].each do |template|
      template.where(link_preview_masque: false).where("body ~* ?", reason).find_each do |message|
        links = message.external_links
        next if links.none? { |link| GoogleDrive::LinkItem.since(link) }
        # Déjà servi : la carte du premier lien est posée, et chaque lien a la sienne.
        next if message.link_preview_id && LinkPreview.where(url_digest: links.map { |l| LinkPreview.digest(l) }).count == links.size

        messages += 1
        LinkPreviewJob.perform_later(message, links.first) unless dry_run
      end
    end

    cards = LinkPreview.where("url ~* ?", reason).select(&:google)
    cards.each(&:refresh!) unless dry_run

    puts "[link_previews:google] #{dry_run ? "À BLANC (CONFIRM=oui-apercus pour écrire)" : "ÉCRIT"} — " \
         "#{messages} message(s) à compléter · #{cards.size} carte(s) Google " \
         "#{dry_run ? "à rafraîchir" : "rafraîchies"} · jeton Drive #{GoogleDrive::Config.available? ? "présent" : "ABSENT (cartes sans nom)"}"
  end

  # Les cartes lues avant le 2026-10-07 avec des accents cassés (« conÃ§ois ») : le
  # parseur décodait en Latin-1 les pages qui ne disent leur charset que dans
  # l'en-tête HTTP. Réparées en place, sans retourner sur le web. À blanc sans
  # CONFIRM.
  #
  #   bin/rails link_previews:accents                      # liste, n'écrit rien
  #   CONFIRM=oui-apercus bin/rails link_previews:accents  # répare
  desc "Répare les accents cassés des aperçus de liens. À blanc sans CONFIRM=oui-apercus."
  task accents: :environment do
    dry_run = ENV["CONFIRM"] != "oui-apercus"
    suspect = LinkPreview.where(LinkPreview::TEXTS.map { |field| "#{field} ~ '[ÂÃâ]'" }.join(" OR "))

    repaired = 0
    suspect.find_each do |card|
      before = card.title
      if dry_run
        next if LinkPreview::TEXTS.all? { |field| LinkPreview.repair_accents(card[field]) == card[field] }

        puts "  #{card.url} — « #{before} » → « #{LinkPreview.repair_accents(before)} »"
        repaired += 1
      elsif card.repair_accents!
        puts "  #{card.url} — « #{before} » → « #{card.title} »"
        repaired += 1
      end
    end

    puts "[link_previews:accents] #{dry_run ? "À BLANC (CONFIRM=oui-apercus pour écrire)" : "ÉCRIT"} — " \
         "#{repaired} carte(s) #{dry_run ? "à réparer" : "réparée(s)"}"
  end
end
