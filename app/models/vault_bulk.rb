# ISC-154 — les gestes groupés sur une multi-sélection d'un coffre (Docs &
# Fichiers) : déplacer, copier, renommer, colorer, télécharger, archiver, jeter.
#
# ISOLATION — la sélection est TOUJOURS relue depuis `vault.children`, lui-même
# trouvé dans la portée de qui demande. Un id forgé (autre coffre, autre projet,
# autre hub) ne rejoint jamais le lot. Chaque geste réutilise le mécanisme
# unitaire (`trash!`, `archive_with_children!`, `duplicate_into!`, la
# réaffectation de parent) — pas de logique parallèle pour le lot.
#
# Vivait dans `VaultItemsController#bulk` ; parité interface ↔ API (2026-10-05) :
# l'écran et le jeton appellent cet objet.
class VaultBulk
  ACTIONS = %w[move copy rename color download archive trash].freeze

  # `scope` : la portée de qui demande, pour relire le dossier PARENT quand il
  # est la destination (#1177).
  def initialize(vault:, actor:, scope:)
    @vault = vault
    @actor = actor
    @scope = scope
  end

  def selection(ids) = @vault.children.active.where(id: Array(ids).reject(&:blank?))

  # Renvoie le nombre d'éléments réellement touchés. `options` : target_folder_id,
  # title, color.
  def call(op, selection, **options)
    case op
    when "move"     then move(selection, options[:target_folder_id])
    when "copy"     then copy(selection, options[:target_folder_id])
    when "rename"   then rename(selection, options[:title])
    when "color"    then color(selection, options[:color])
    when "download" then download(selection)
    when "archive"  then selection.to_a.count { |recording| recording.archive_with_children! }
    when "trash"    then selection.to_a.count { |recording| recording.trash! }
    else 0
    end
  end

  private

  # #1177 — un dossier ne se range NI dans lui-même NI dans un de ses
  # descendants : la validation de la spine (`parent_is_not_self_or_descendant`)
  # le refuse, et l'élément ne compte simplement pas.
  def move(selection, target_id)
    target = target_folder(target_id)
    selection.to_a.count { |recording| recording.update(parent: target) }
  end

  def copy(selection, target_id)
    target = target_folder(target_id)
    selection.to_a.select(&:duplicable?)
             .count { |recording| recording.duplicate_into!(parent: target, creator: @actor) }
  end

  # Renommer n'a de sens que sur UN élément : le même titre posé sur trois
  # choses produirait trois homonymes qu'aucun écran ne saurait démêler.
  def rename(selection, title)
    title = title.to_s.strip
    return 0 if title.blank? || selection.size != 1

    selection.first.update(title: title) ? 1 : 0
  end

  # La couleur n'existe que sur les dossiers ; le reste de la sélection est
  # ignoré sans bruit. `nil` retire la couleur.
  def color(selection, valeur)
    valeur = valeur.to_s.presence
    return 0 unless valeur.nil? || Vault::COLORS.include?(valeur)

    selection.to_a.select { |recording| recording.recordable_type == "Vault" }
             .count { |recording| recording.recordable.update(color: valeur) }
  end

  # Réutilise l'archive zip du coffre (ISC-158), restreinte à la sélection.
  def download(selection)
    VaultZipJob.perform_later(vault_recording_id: @vault.id, user_id: @actor.id, only_ids: selection.ids)
    selection.size
  end

  # La destination : un sous-dossier de CE coffre, le PARENT DIRECT du coffre
  # courant (#1177), ou le coffre lui-même. Un id d'ailleurs ne désigne rien et
  # retombe sur le coffre courant.
  def target_folder(id)
    id = id.presence
    return @vault if id.blank?

    parent_folder(id) ||
      @vault.children.active.find_by(id: id, recordable_type: "Vault") ||
      @vault
  end

  def parent_folder(id)
    return nil unless @vault.parent_id&.to_s == id.to_s

    @scope.active.find_by(id: id, recordable_type: "Vault")
  end
end
