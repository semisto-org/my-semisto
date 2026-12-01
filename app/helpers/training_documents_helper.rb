# Les deux libellés de la sous-page « Documents » de l'outil Formation (#1015)
# qui demandent une décision de rendu plutôt qu'une clé : nommer une séance dans
# un select, et dater une séance sous son en-tête de groupe.
module TrainingDocumentsHelper
  # « Week-end 1 — 3 oct. 2026 » dans le select de rattachement. Le titre du
  # recording d'abord (c'est ainsi que l'équipe nomme ses séances), la date
  # ensuite pour lever l'ambiguïté entre deux séances du même nom.
  def training_document_session_option(recording)
    dates = training_document_session_dates(recording)
    return recording.title if dates.blank?

    t("training.documents.session_option", topic: recording.title, date: dates)
  end

  # La ou les dates d'une séance, en français. `nil` si la séance n'en porte
  # aucune — l'en-tête de groupe se passe alors de sous-titre plutôt que
  # d'afficher un tiret orphelin.
  def training_document_session_dates(recording)
    entry = recording.recordable
    return nil if entry.starts_at.blank?

    academio_date_range(entry.starts_at.to_date, entry.ends_at&.to_date)
  end
end
