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
    match = ENV["CORRESPONDANCE"].presence or abort("[slack:import] CORRESPONDANCE=… (correspondance.json)")
    abort("[slack:import] export introuvable : #{export}") unless File.exist?(export)
    abort("[slack:import] correspondance introuvable : #{match}") unless File.exist?(match)

    hub =
      if ENV["HUB_SLUG"].present?
        Hub.find_by!(slug: ENV["HUB_SLUG"])
      else
        Hub.where("name ILIKE ? OR slug ILIKE ?", "%semisto%", "%semisto%").first ||
          (Hub.count == 1 ? Hub.first : abort("[slack:import] plusieurs hubs — préciser HUB_SLUG="))
      end

    dry_run = ENV["CONFIRM"] != "oui-importer"
    importer = Legacy::SlackImporter.new(hub:, export:, correspondance: match)

    if importer.problemes.any?
      puts "[slack:import] #{importer.problemes.size} problème(s) — rien n'a été écrit :"
      importer.problemes.each { |p| puts "  - #{p}" }
      exit 1
    end

    puts "[slack:import] hub=#{hub.slug} — #{dry_run ? "À BLANC (CONFIRM=oui-importer pour écrire)" : "IMPORT"}"
    importer.importer!(a_blanc: dry_run)
    if importer.comptes_crees.any?
      puts "  Anciens membres #{dry_run ? "à créer" : "créés"} (sans accès, sans e-mail) : #{importer.comptes_crees.join(", ")}"
    end
    importer.rapport.each do |r|
      puts format("  %-32s → %-34s %-28s %6d messages · %6d à importer · %6d importés · %6d écartés",
                  r[:canal], r[:projet], r[:salon], r[:messages], r[:a_importer], r[:importes], r[:ecartes])
    end
    puts "[slack:import] total : #{importer.rapport.sum { |r| r[:importes] }} lignes importées"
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
    match = ENV["CORRESPONDANCE"].presence or abort("[slack:fichiers] CORRESPONDANCE=… (correspondance.json)")
    abort("[slack:fichiers] export introuvable : #{export}") unless File.exist?(export)
    abort("[slack:fichiers] correspondance introuvable : #{match}") unless File.exist?(match)

    hub =
      if ENV["HUB_SLUG"].present?
        Hub.find_by!(slug: ENV["HUB_SLUG"])
      else
        Hub.where("name ILIKE ? OR slug ILIKE ?", "%semisto%", "%semisto%").first ||
          (Hub.count == 1 ? Hub.first : abort("[slack:fichiers] plusieurs hubs — préciser HUB_SLUG="))
      end

    dry_run = ENV["CONFIRM"] != "oui-rapatrier"
    importer = Legacy::SlackImporter.new(hub:, export:, correspondance: match)
    if importer.problemes.any?
      puts "[slack:fichiers] #{importer.problemes.size} problème(s) — rien n'a été écrit :"
      importer.problemes.each { |p| puts "  - #{p}" }
      exit 1
    end

    puts "[slack:fichiers] hub=#{hub.slug} — #{dry_run ? "À BLANC (CONFIRM=oui-rapatrier pour écrire)" : "RAPATRIEMENT"}"
    b = importer.rapatrier_fichiers!(a_blanc: dry_run)
    puts "  #{b[:fichiers]} fichier(s) dans l'export · #{b[:deja_la]} déjà joint(s) · " \
         "#{b[:indisponibles]} indisponible(s) chez Slack · #{b[:sans_ligne]} sans ligne importée"
    puts "  Essai de téléchargement : #{b[:essai] || "aucun fichier à essayer"}" if dry_run
    unless dry_run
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
    dry_run = ENV["CONFIRM"] != "oui-convertir"
    rows = CampfireLine.where("import_ref LIKE 'slack:%'").where("body ~ ':[a-z0-9_+-]+:'")
    changed = 0
    rows.find_each do |row|
      body = Legacy::SlackEmojis.convertir(row.body)
      next if body == row.body

      changed += 1
      row.update_column(:body, body) unless dry_run
    end
    puts "[slack:emojis] #{changed} ligne(s) #{dry_run ? "à convertir — À BLANC (CONFIRM=oui-convertir pour écrire)" : "converties"}"
  end
end
