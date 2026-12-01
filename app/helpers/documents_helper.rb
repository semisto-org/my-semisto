module DocumentsHelper
  # Fil d'ariane / lien retour POLYMORPHE d'un document (G9). Un Document peut être
  # enfant d'un Vault (Docs & Files) OU d'un événement calendaire (page d'événement).
  # Retourne { title:, path:, turbo_frame: } — turbo_frame "_top" pour l'événement
  # afin de casser la frame de la modale et atterrir en pleine page ; nil pour le
  # Vault (comportement historique inchangé). Renvoie nil si le document est sans
  # parent (défensif — les documents ont toujours un parent aujourd'hui).
  def document_parent_link(recording)
    parent = recording&.parent
    return nil unless parent

    if parent.recordable_type == "ScheduleEntry"
      { title: parent.title, path: schedule_entry_path(parent), turbo_frame: "_top" }
    else
      { title: parent.title, path: vault_path(parent), turbo_frame: nil }
    end
  end
end
