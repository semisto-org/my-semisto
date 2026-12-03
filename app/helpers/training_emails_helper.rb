# Les libellés de la sous-page « Emails » de l'outil Formation (#1018) qui
# demandent une décision de rendu plutôt qu'une clé i18n.
module TrainingEmailsHelper
  # « 05/09/2026 à 14:32 » — TOUJOURS en Europe/Brussels. Les horodatages sont
  # stockés en UTC et le conteneur de production tourne en UTC : sans
  # `in_time_zone`, une confirmation partie à 00:30 s'afficherait la veille, et
  # c'est exactement la minute où quelqu'un vient vérifier.
  def training_email_sent_at(time)
    return "–" if time.blank?

    l(time.in_time_zone, format: :training_email)
  end

  # Le nom de la séance concernée par un envoi. Le journal porte la séance
  # (`schedule_entry`), mais c'est le RECORDING qui porte son nom — celui que
  # l'équipe lui a donné. Sans séance : un tiret, pas une ligne vide.
  def training_email_session_label(schedule_entry)
    return nil if schedule_entry.nil?

    schedule_entry.recording&.title.presence ||
      schedule_entry.starts_at&.in_time_zone&.strftime("%d/%m/%Y")
  end

  # La case de la matrice : une coche datée, ou un point. Le point n'est pas un
  # vide — il dit « rien n'est parti », ce qui est une information.
  def training_email_cell(sent_at)
    if sent_at
      tag.span("✓", class: "inline-block rounded-md bg-success-50 px-2 py-1 font-semibold text-success-700",
                    title: t("training.emails.sent_on", date: training_email_sent_at(sent_at)))
    else
      tag.span("·", class: "inline-block rounded-md bg-loam-50 px-2 py-1 text-loam-300",
                    title: t("training.emails.not_sent"))
    end
  end
end
