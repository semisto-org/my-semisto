# Le push part hors de la requête publique : la personne qui s'inscrit n'attend
# pas que chaque navigateur de l'équipe ait répondu (`Academio::NewRegistrationAlert`).
class NewRegistrationAlertJob < ApplicationJob
  queue_as :default

  def perform(recording_id)
    recording = Recording.find_by(id: recording_id) or return
    Academio::NewRegistrationAlert.call(recording)
  end
end
