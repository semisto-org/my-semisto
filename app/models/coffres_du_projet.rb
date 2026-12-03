# v2 : les coffres « Docs & fichiers » visibles d'un projet, et ce qui vit
# dessous. Un élément (document, fichier, lien, dossier) appartient à l'écran
# s'il remonte, de dossier en dossier du MÊME projet et hors corbeille, jusqu'à
# la racine active d'un outil « vault » visible (`Tool.visible`) : la règle v1
# « outil éteint = introuvable », comme `MessagesDuProjet#tableaux`.
class CoffresDuProjet
  PROFONDEUR_MAX = 50

  attr_reader :projet, :hub

  def initialize(projet, hub)
    @projet = projet
    @hub = hub
  end

  # Les racines actives des coffres visibles, dans l'ordre des onglets.
  def racines
    @racines ||= projet.tools.visible(hub).tab_ordered.includes(:root_recording).to_a
                       .select { |t| t.kind == "vault" && t.root_recording&.status == "active" }
                       .map(&:root_recording).uniq
  end

  # Le dossier (Vault) `id` du projet, rattaché à une racine visible ; la
  # première racine sans `id`. RecordNotFound sinon.
  def dossier!(id)
    return racines.first || raise(ActiveRecord::RecordNotFound) if id.blank?

    dossier = Recording.where(bucket: projet, recordable_type: "Vault").where.not(status: "trashed").find(id)
    raise ActiveRecord::RecordNotFound unless rattache?(dossier)

    dossier
  end

  # Le recording remonte-t-il jusqu'à une racine visible, par des dossiers
  # du projet hors corbeille ?
  def rattache?(recording)
    ids = racines.map(&:id)
    courant = recording
    PROFONDEUR_MAX.times do
      return true if ids.include?(courant.id) && courant.recordable_type == "Vault"
      return false if courant.parent_id.nil?

      courant = Recording.find_by(id: courant.parent_id)
      return false if courant.nil? || courant.bucket_id != projet.id || courant.recordable_type != "Vault" || courant.status == "trashed"
    end
    false
  end
end
