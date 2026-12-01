# Les aperçus des liens Google (Docs, Sheets, Slides, Drive) pour les messages
# qui n'en ont pas, ou pas pour chacun de leurs liens — d'abord l'historique
# Slack, importé en masse (`insert_all`) donc sans job d'aperçu — et le nom des
# cartes Google déjà là, une fois le jeton Drive en place (`Plans/GoogleDrive.md`). À blanc sans CONFIRM.
#
#   bin/rails apercus:google                      # compte, n'écrit rien
#   CONFIRM=oui-apercus bin/rails apercus:google  # programme les jobs, rafraîchit les cartes
namespace :apercus do
  desc "Aperçus des liens Google pour les messages qui n'en ont pas. À blanc sans CONFIRM=oui-apercus."
  task google: :environment do
    a_blanc = ENV["CONFIRM"] != "oui-apercus"
    motif = 'https?://(docs|drive)\.google\.com/'

    messages = 0
    [ CampfireLine, PingMessage ].each do |modele|
      modele.where(link_preview_masque: false).where("body ~* ?", motif).find_each do |message|
        liens = message.liens_externes
        next if liens.none? { |lien| GoogleDrive::Lien.depuis(lien) }
        # Déjà servi : la carte du premier lien est posée, et chaque lien a la sienne.
        next if message.link_preview_id && LinkPreview.where(url_digest: liens.map { |l| LinkPreview.digest(l) }).count == liens.size

        messages += 1
        LinkPreviewJob.perform_later(message, liens.first) unless a_blanc
      end
    end

    cartes = LinkPreview.where("url ~* ?", motif).select(&:google)
    cartes.each(&:rafraichir!) unless a_blanc

    puts "[apercus:google] #{a_blanc ? "À BLANC (CONFIRM=oui-apercus pour écrire)" : "ÉCRIT"} — " \
         "#{messages} message(s) à compléter · #{cartes.size} carte(s) Google " \
         "#{a_blanc ? "à rafraîchir" : "rafraîchies"} · jeton Drive #{GoogleDrive::Config.available? ? "présent" : "ABSENT (cartes sans nom)"}"
  end

  # Les cartes lues avant le 2026-10-07 avec des accents cassés (« conÃ§ois ») : le
  # parseur décodait en Latin-1 les pages qui ne disent leur charset que dans
  # l'en-tête HTTP. Réparées en place, sans retourner sur le web. À blanc sans
  # CONFIRM.
  #
  #   bin/rails apercus:accents                      # liste, n'écrit rien
  #   CONFIRM=oui-apercus bin/rails apercus:accents  # répare
  desc "Répare les accents cassés des aperçus de liens. À blanc sans CONFIRM=oui-apercus."
  task accents: :environment do
    a_blanc = ENV["CONFIRM"] != "oui-apercus"
    suspectes = LinkPreview.where(LinkPreview::TEXTES.map { |champ| "#{champ} ~ '[ÂÃâ]'" }.join(" OR "))

    reparees = 0
    suspectes.find_each do |carte|
      avant = carte.title
      if a_blanc
        next if LinkPreview::TEXTES.all? { |champ| LinkPreview.reparer_accents(carte[champ]) == carte[champ] }

        puts "  #{carte.url} — « #{avant} » → « #{LinkPreview.reparer_accents(avant)} »"
        reparees += 1
      elsif carte.reparer_accents!
        puts "  #{carte.url} — « #{avant} » → « #{carte.title} »"
        reparees += 1
      end
    end

    puts "[apercus:accents] #{a_blanc ? "À BLANC (CONFIRM=oui-apercus pour écrire)" : "ÉCRIT"} — " \
         "#{reparees} carte(s) #{a_blanc ? "à réparer" : "réparée(s)"}"
  end
end
