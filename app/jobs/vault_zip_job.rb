require "zip"

# ISC-158 — « Télécharger ce dossier » : construit en asynchrone une archive zip du
# coffre (récursif : sous-dossiers, documents exportés en HTML, uploads), l'attache
# au Vault via ActiveStorage, puis notifie l'utilisateur — qui récupère le lien de
# téléchargement dans le coffre. Un blob absent du disque (base importée) est ignoré
# proprement (log), jamais un crash.
class VaultZipJob < ApplicationJob
  queue_as :default

  # ISC-154 — `only_ids` restreint le PREMIER niveau à une sélection : c'est le
  # « Télécharger » des actions de masse, qui réutilise cette archive plutôt que
  # d'en écrire une seconde. Nil = tout le coffre, comportement d'origine.
  def perform(vault_recording_id:, user_id:, only_ids: nil)
    vault = Recording.find_by(id: vault_recording_id)
    user  = User.find_by(id: user_id)
    return unless vault && user && vault.recordable.is_a?(Vault)

    used = Set.new
    buffer = Zip::OutputStream.write_buffer do |zip|
      add_folder(zip, vault, "", used, only_ids: only_ids)
    end
    buffer.rewind

    archive = vault.recordable.archive
    archive.purge if archive.attached?
    archive.attach(io: buffer, filename: "#{sanitize(vault.title)}.zip", content_type: "application/zip")

    # ISC-158 — l'attente cesse d'elle-même : le coffre resté ouvert reçoit l'état
    # « prête » par Turbo Stream. C'est ce qui manquait — le job faisait son
    # travail, mais rien ne le disait à la page, qui promettait une préparation
    # sans jamais pouvoir la démentir.
    Turbo::StreamsChannel.broadcast_replace_to(
      vault, :archive,
      target: ActionView::RecordIdentifier.dom_id(vault, :archive),
      partial: "vaults/archive", locals: { vault: vault }
    )

    # La notification « Hey! » reste pour qui a quitté la page — les deux ne font
    # pas doublon : l'une rattrape l'écran ouvert, l'autre celui qu'on a fermé.
    vault.notify!(kind: "vault_archive", actor: user, recipients: [ user ])
  end

  private

  # Ajoute récursivement les enfants ACTIFS du dossier dans le zip, sous `prefix`.
  # `only_ids` ne filtre QUE ce niveau-ci : un dossier retenu emmène tout son
  # contenu, sinon « télécharger ce dossier » rendrait une coquille vide.
  def add_folder(zip, folder, prefix, used, only_ids: nil)
    children = folder.children.active.order(:created_at)
    children = children.where(id: only_ids) if only_ids
    children.each do |child|
      case child.recordable_type
      when "Vault"
        # Bibliothèque : un sous-dossier restreint à des groupes n'entre jamais
        # dans l'archive, qui reste sur le dossier et se lit par tous ceux qui le voient.
        next if child.bucket_type == "Library" && VaultGroupGrant.exists?(recording_id: child.id)

        add_folder(zip, child, "#{prefix}#{sanitize(child.title)}/", used)
      when "Document"
        write_entry(zip, used, "#{prefix}#{sanitize(child.title)}.html", child.recordable.body.to_s)
      when "Upload"
        add_upload(zip, child.recordable, prefix, used)
      end
    end
  end

  def add_upload(zip, upload, prefix, used)
    return unless upload.file.attached?

    data = upload.file.download
    write_entry(zip, used, "#{prefix}#{sanitize(upload.file.filename.to_s)}", data)
  rescue ActiveStorage::FileNotFoundError, Errno::ENOENT => e
    Rails.logger.warn("VaultZipJob: blob manquant ignoré (#{upload.file.blob&.key}) — #{e.message}")
  end

  # Écrit une entrée, en dé-dupliquant les noms en collision (zip refuse les doublons).
  def write_entry(zip, used, name, data)
    name = dedup(name, used)
    zip.put_next_entry(name)
    zip.write(data)
  end

  def dedup(name, used)
    unless used.include?(name)
      used << name
      return name
    end

    base = name.sub(/(\.[^.\/]+)?\z/, "")
    ext  = name[base.length..] || ""
    i = 1
    i += 1 while used.include?("#{base} (#{i})#{ext}")
    "#{base} (#{i})#{ext}".tap { |candidate| used << candidate }
  end

  # Nettoie un nom de fichier/dossier pour une entrée zip (pas de séparateur ni de
  # remontée de chemin ; jamais vide).
  def sanitize(name)
    cleaned = name.to_s.gsub(%r{[/\\]}, "-").gsub(/\A\.+/, "").strip
    cleaned.presence || "sans-titre"
  end
end
