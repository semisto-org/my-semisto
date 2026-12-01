require "zip"

# #813 — construit l'archive ZIP d'un hub : du HTML navigable, un dossier par
# projet, et les pièces jointes à côté.
#
# HTML et non JSON, et c'est le choix de Basecamp : un export qui n'est lisible
# que par une machine ne rend pas ses données à une association — il les rend à
# son prochain prestataire. Une page qu'on ouvre dans un navigateur, dix ans plus
# tard, sans rien installer, c'est ça la réversibilité. (Le format machine
# existe déjà : c'est l'API.)
class HubExportJob < ApplicationJob
  queue_as :default

  # Lots de 200 : un hub garni tient des dizaines de milliers de recordings, et
  # les charger d'un bloc ferait de la mémoire le facteur limitant. Chaque lot
  # est écrit dans le zip puis relâché.
  BATCH = 200

  def perform(export_id)
    export = HubExport.find_by(id: export_id)
    return unless export

    export.update!(status: "running")
    construire(export)
  rescue StandardError => e
    # Un export qui échoue le DIT : sans ça, l'écran resterait à « en cours »
    # pour toujours et personne ne saurait qu'il faut recommencer.
    export&.update(status: "failed", error_message: e.message.truncate(500), completed_at: Time.current)
    raise
  end

  private

  def construire(export)
    hub = export.hub
    recordings = 0
    fichiers = 0

    Dir.mktmpdir do |dossier|
      chemin = File.join(dossier, "export.zip")

      Zip::File.open(chemin, create: true) do |zip|
        projets = projets_de(hub)
        zip.get_output_stream("index.html") { |f| f.write(page_index(hub, projets)) }

        projets.each do |projet|
          repertoire = repertoire_de(projet)
          lignes = []

          enregistrements_de(projet).find_in_batches(batch_size: BATCH) do |lot|
            lot.each do |recording|
              nom = "#{repertoire}/#{fichier_de(recording)}"
              zip.get_output_stream(nom) { |f| f.write(page_recording(recording, projet)) }
              lignes << [ nom, recording ]
              recordings += 1
              fichiers += ecrire_pieces_jointes(zip, repertoire, recording)
            end
          end

          zip.get_output_stream("#{repertoire}/index.html") { |f| f.write(page_projet(projet, lignes)) }
        end
      end

      export.archive.attach(io: File.open(chemin), filename: nom_archive(hub),
                            content_type: "application/zip")
    end

    export.update!(status: "ready", recordings_count: recordings, attachments_count: fichiers,
                   completed_at: Time.current, expires_at: HubExport::RETENTION.from_now)
    prevenir(export)
  end

  # ── Le périmètre ────────────────────────────────────────────────────────────

  # Les projets du hub, ACTIFS ET ARCHIVÉS — un projet rangé fait partie de ce
  # que l'association a produit. La corbeille est exclue : ce qu'on a jeté n'a
  # pas à ressortir dans l'archive de référence.
  def projets_de(hub)
    hub.projects.where.not(status: "trashed").includes(:pole).order(:name).to_a
  end

  # Bornage au BUCKET, donc au hub par construction : `project.recordings` ne
  # peut pas contenir le recording d'un autre hub. Aucune fuite inter-hubs
  # possible ici — il n'y a pas de requête globale à mal filtrer.
  def enregistrements_de(projet)
    projet.recordings.where.not(status: "trashed")
          .includes(:creator, :recordable).order(:created_at, :id)
  end

  # ── L'écriture ──────────────────────────────────────────────────────────────

  def ecrire_pieces_jointes(zip, repertoire, recording)
    recordable = recording.recordable
    return 0 unless recordable.respond_to?(:file) && recordable.file.respond_to?(:attached?)
    return 0 unless recordable.file.attached?

    nom = "#{repertoire}/fichiers/#{recording.id}-#{nom_de_fichier(recordable.file.filename.to_s)}"
    zip.get_output_stream(nom) { |sortie| recordable.file.download { |bloc| sortie.write(bloc) } }
    1
  rescue ActiveStorage::FileNotFoundError
    # Un blob manquant ne fait pas capoter tout l'export : on note l'absence
    # dans l'archive plutôt que de perdre les dix mille autres pages.
    zip.get_output_stream("#{repertoire}/fichiers/#{recording.id}-MANQUANT.txt") do |sortie|
      sortie.write("Fichier introuvable au moment de l'export (recording #{recording.id}).")
    end
    0
  end

  def repertoire_de(projet) = "projets/#{projet.id}-#{sain(projet.name)}"
  def fichier_de(recording) = "#{recording.id}-#{sain(recording.title.presence || recording.recordable_type)}.html"
  def nom_archive(hub) = "terranova-#{sain(hub.name)}-#{Time.current.strftime('%Y%m%d')}.zip"

  # Un nom de fichier sûr sur les trois systèmes : pas d'accent, pas d'espace,
  # pas de séparateur de chemin. Un titre de message ne doit jamais pouvoir
  # écrire hors de son dossier.
  # Un nom de fichier joint garde son EXTENSION : `sain` seul rendait
  # « cadastre.txt » en « cadastre-txt », et un fichier qu'aucun système ne sait
  # plus ouvrir n'est pas une donnée rendue. Seule la base est assainie.
  def nom_de_fichier(original)
    extension = File.extname(original).downcase.gsub(/[^.a-z0-9]/, "").first(10)
    "#{sain(File.basename(original, '.*'))}#{extension}"
  end

  def sain(texte)
    I18n.transliterate(texte.to_s).gsub(/[^a-zA-Z0-9\-_]+/, "-").gsub(/-+/, "-").delete_prefix("-").delete_suffix("-").downcase.first(60).presence || "sans-titre"
  end

  # ── Les pages ───────────────────────────────────────────────────────────────

  def page_index(hub, projets)
    liste = projets.map do |projet|
      "<li><a href=\"#{repertoire_de(projet)}/index.html\">#{h(projet.name)}</a>" \
        "#{" <em>(archivé)</em>" if projet.status == 'archived'}</li>"
    end.join("\n")

    gabarit(I18n.t("exports.index_title", hub: hub.name), <<~HTML)
      <h1>#{h(hub.name)}</h1>
      <p>#{h(I18n.t('exports.index_intro', date: I18n.l(Time.current.to_date, format: :long)))}</p>
      <ul>#{liste}</ul>
    HTML
  end

  def page_projet(projet, lignes)
    liste = lignes.map do |nom, recording|
      fichier = File.basename(nom)
      "<li><a href=\"#{fichier}\">#{h(recording.title.presence || recording.recordable_type)}</a> " \
        "<small>#{h(recording.recordable_type)} · #{h(recording.creator&.display_name)}</small></li>"
    end.join("\n")

    gabarit(projet.name, <<~HTML)
      <p><a href="../../index.html">#{h(I18n.t('exports.back_home'))}</a></p>
      <h1>#{h(projet.name)}</h1>
      <ul>#{liste}</ul>
    HTML
  end

  def page_recording(recording, projet)
    recordable = recording.recordable
    corps = %i[body content notes description].filter_map do |methode|
      next unless recordable.respond_to?(methode)

      valeur = recordable.public_send(methode)
      valeur.respond_to?(:to_s) ? valeur.to_s.presence : nil
    end.join("\n")

    gabarit(recording.title.presence || recording.recordable_type, <<~HTML)
      <p><a href="index.html">#{h(projet.name)}</a></p>
      <h1>#{h(recording.title.presence || recording.recordable_type)}</h1>
      <p class="meta">#{h(recording.recordable_type)} · #{h(recording.creator&.display_name)} ·
        #{h(I18n.l(recording.created_at, format: :short))}#{" · #{h(I18n.t('exports.archived'))}" if recording.status == 'archived'}</p>
      <div class="corps">#{corps}</div>
    HTML
  end

  # Une page autonome : le style est DANS le fichier. Une feuille externe rendrait
  # l'archive dépendante de l'ordre de décompression, et une page nue à ouvrir
  # dix ans plus tard n'a personne pour l'habiller.
  def gabarit(titre, contenu)
    <<~HTML
      <!DOCTYPE html>
      <html lang="fr"><head><meta charset="utf-8"><title>#{h(titre)}</title>
      <style>
        body { font: 16px/1.6 -apple-system, system-ui, sans-serif; max-width: 46rem; margin: 2rem auto; padding: 0 1rem; color: #1c1917; }
        a { color: #4c4373; } h1 { font-size: 1.6rem; }
        .meta { color: #78716c; font-size: 0.875rem; }
        ul { padding-left: 1.2rem; } li { margin: 0.25rem 0; }
        img { max-width: 100%; height: auto; }
      </style></head><body>
      #{contenu}
      </body></html>
    HTML
  end

  def h(texte) = ERB::Util.html_escape(texte.to_s)

  # L'admin est prévenu DANS l'application. Pas par email, et c'est délibéré :
  # la période calme (ISC-614) tairait le message jusqu'au 4 septembre, et un
  # export qu'on vient de lancer soi-même se regarde là où on l'a lancé.
  def prevenir(export)
    Notification.create!(recipient: export.requester, hub: export.hub, kind: "hub_export_ready")
  end
end
