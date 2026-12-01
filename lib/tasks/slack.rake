# #1426 — import de l'historique Slack dans les salons Chat (Legacy::SlackImporter).
#
#   # À BLANC (par défaut) : vérifie la table et compte, n'écrit rien.
#   bin/rails slack:import EXPORT=~/slack-export.zip CORRESPONDANCE=correspondance.json
#
#   # POUR DE BON — PROD, soumis au feu vert de Michael :
#   CONFIRM=oui-importer RAILS_ENV=production bin/rails slack:import EXPORT=… CORRESPONDANCE=…
#
# HUB_SLUG=… vise un hub précis (sinon le hub Semisto, ou l'unique hub).
namespace :slack do
  desc "Importe l'historique Slack (EXPORT=zip|dossier CORRESPONDANCE=json) dans les salons Chat. À blanc sans CONFIRM=oui-importer."
  task import: :environment do
    export = ENV["EXPORT"].presence or abort("[slack:import] EXPORT=… (le ZIP de l'export Slack, ou son dossier décompressé)")
    correspondance = ENV["CORRESPONDANCE"].presence or abort("[slack:import] CORRESPONDANCE=… (correspondance.json)")
    abort("[slack:import] export introuvable : #{export}") unless File.exist?(export)
    abort("[slack:import] correspondance introuvable : #{correspondance}") unless File.exist?(correspondance)

    hub =
      if ENV["HUB_SLUG"].present?
        Hub.find_by!(slug: ENV["HUB_SLUG"])
      else
        Hub.where("name ILIKE ? OR slug ILIKE ?", "%semisto%", "%semisto%").first ||
          (Hub.count == 1 ? Hub.first : abort("[slack:import] plusieurs hubs — préciser HUB_SLUG="))
      end

    a_blanc = ENV["CONFIRM"] != "oui-importer"
    importeur = Legacy::SlackImporter.new(hub:, export:, correspondance:)

    if importeur.problemes.any?
      puts "[slack:import] #{importeur.problemes.size} problème(s) — rien n'a été écrit :"
      importeur.problemes.each { |p| puts "  - #{p}" }
      exit 1
    end

    puts "[slack:import] hub=#{hub.slug} — #{a_blanc ? "À BLANC (CONFIRM=oui-importer pour écrire)" : "IMPORT"}"
    importeur.importer!(a_blanc:)
    if importeur.comptes_crees.any?
      puts "  Anciens membres #{a_blanc ? "à créer" : "créés"} (sans accès, sans e-mail) : #{importeur.comptes_crees.join(", ")}"
    end
    importeur.rapport.each do |r|
      puts format("  %-32s → %-34s %-28s %6d messages · %6d à importer · %6d importés · %6d écartés",
                  r[:canal], r[:projet], r[:salon], r[:messages], r[:a_importer], r[:importes], r[:ecartes])
    end
    puts "[slack:import] total : #{importeur.rapport.sum { |r| r[:importes] }} lignes importées"
  end

  # Les FICHIERS des messages importés (les pièces jointes n'arrivaient que par
  # leur nom). Mêmes EXPORT et CORRESPONDANCE que l'import ; à blanc, compte et
  # essaie UN téléchargement pour dire si les liens d'export marchent encore.
  #
  #   bin/rails slack:fichiers EXPORT=… CORRESPONDANCE=…
  #   CONFIRM=oui-rapatrier bin/rails slack:fichiers EXPORT=… CORRESPONDANCE=…
  #
  # Si les liens sont révoqués : SLACK_TOKEN=xoxb-… (jeton d'app, portée files:read).
  desc "Rapatrie les fichiers joints des messages Slack importés. À blanc sans CONFIRM=oui-rapatrier."
  task fichiers: :environment do
    export = ENV["EXPORT"].presence or abort("[slack:fichiers] EXPORT=… (le ZIP de l'export Slack, ou son dossier décompressé)")
    correspondance = ENV["CORRESPONDANCE"].presence or abort("[slack:fichiers] CORRESPONDANCE=… (correspondance.json)")
    abort("[slack:fichiers] export introuvable : #{export}") unless File.exist?(export)
    abort("[slack:fichiers] correspondance introuvable : #{correspondance}") unless File.exist?(correspondance)

    hub =
      if ENV["HUB_SLUG"].present?
        Hub.find_by!(slug: ENV["HUB_SLUG"])
      else
        Hub.where("name ILIKE ? OR slug ILIKE ?", "%semisto%", "%semisto%").first ||
          (Hub.count == 1 ? Hub.first : abort("[slack:fichiers] plusieurs hubs — préciser HUB_SLUG="))
      end

    a_blanc = ENV["CONFIRM"] != "oui-rapatrier"
    importeur = Legacy::SlackImporter.new(hub:, export:, correspondance:)
    if importeur.problemes.any?
      puts "[slack:fichiers] #{importeur.problemes.size} problème(s) — rien n'a été écrit :"
      importeur.problemes.each { |p| puts "  - #{p}" }
      exit 1
    end

    puts "[slack:fichiers] hub=#{hub.slug} — #{a_blanc ? "À BLANC (CONFIRM=oui-rapatrier pour écrire)" : "RAPATRIEMENT"}"
    b = importeur.rapatrier_fichiers!(a_blanc:)
    puts "  #{b[:fichiers]} fichier(s) dans l'export · #{b[:deja_la]} déjà joint(s) · " \
         "#{b[:indisponibles]} indisponible(s) chez Slack · #{b[:sans_ligne]} sans ligne importée"
    puts "  Essai de téléchargement : #{b[:essai] || "aucun fichier à essayer"}" if a_blanc
    unless a_blanc
      puts "  #{b[:rapatries]} rapatrié(s) · #{b[:echecs].size} échec(s)"
      b[:echecs].first(50).each { |e| puts "    - #{e}" }
      puts "    … et #{b[:echecs].size - 50} autre(s)" if b[:echecs].size > 50
    end
  end

  # Les lignes importées AVANT que l'import ne convertisse les émojis (le
  # premier passage en prod, 2026-10-05) : rejouer l'import n'y touche pas, il
  # n'ajoute que ce qui manque. `update_column` : ni diffusion ni horodatage —
  # le message garde sa date Slack.
  desc "Convertit les :codes: d'émoji des lignes importées de Slack. À blanc sans CONFIRM=oui-convertir."
  task emojis: :environment do
    a_blanc = ENV["CONFIRM"] != "oui-convertir"
    lignes = CampfireLine.where("import_ref LIKE 'slack:%'").where("body ~ ':[a-z0-9_+-]+:'")
    changees = 0
    lignes.find_each do |ligne|
      corps = Legacy::SlackEmojis.convertir(ligne.body)
      next if corps == ligne.body

      changees += 1
      ligne.update_column(:body, corps) unless a_blanc
    end
    puts "[slack:emojis] #{changees} ligne(s) #{a_blanc ? "à convertir — À BLANC (CONFIRM=oui-convertir pour écrire)" : "converties"}"
  end
end
