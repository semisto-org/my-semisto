# 2026-11-27 (Michael) — l'inscription publique aux événements : ce que le
# formulaire, la page de remerciement et les e-mails disent de l'événement.
module EventRegistrationsHelper
  # Le lieu physique, quand il en est un : un lien de visio n'est pas une
  # adresse vers laquelle on navigue.
  def event_registration_place(entry)
    place = entry.location.to_s.strip
    place.presence unless place.match?(%r{\Ahttps?://}i)
  end

  def event_registration_maps_url(place)
    "https://www.google.com/maps/search/?api=1&query=#{ERB::Util.url_encode(place)}"
  end

  def event_registration_waze_url(place)
    "https://waze.com/ul?q=#{ERB::Util.url_encode(place)}&navigate=yes"
  end

  # Le libellé d'un type de champ, dans l'éditeur.
  # v2 : l'éditeur du formulaire vit dans l'écran React, dans le hub de l'événement.
  def event_registration_form_editor_path(recording) = "/app/events/#{recording.id}/registration-form?hub=#{recording.bucket.hub_id}"

  def event_registration_kind_label(kind) = t("event_registration_forms.kinds.#{kind}")

  # Les options d'un champ à choix, une par ligne, pour le textarea de l'éditeur.
  def event_registration_options_text(field) = Array(field["options"]).join("\n")
end
