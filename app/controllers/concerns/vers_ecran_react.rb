# Les pages Hotwire d'une session Academy ne se rendent plus : leur écran vit
# dans l'app React (`/app/academy/sessions/:id/…`). Ce concern redirige l'adresse
# v1 vers lui, APRÈS la garde de la spine (`visible_recording!`) : une liste
# introuvable, d'un autre hub ou fermée à la personne reste un 404, jamais une
# redirection qui confirmerait son existence.
#
# `:id` d'une session React = le recording de la ParticipantList, le même que
# celui des adresses `/participant_lists/:id/…`.
module VersEcranReact
  extend ActiveSupport::Concern

  private

  # onglet : segment React (« apercu », « presences »…), nil pour « Inscrit·es ».
  # garder : paramètres de requête v1 qui ont un sens côté React (`seance`,
  # `kind`, `participant`, `from`, `collect`).
  def vers_ecran_react(liste, onglet = nil, garder: [])
    query = LegacyPathRedirect.current_params(request.query_parameters.slice(*garder.map(&:to_s))).symbolize_keys
    redirect_to helpers.academy_session_v2_path(liste, onglet, **query)
  end
end
