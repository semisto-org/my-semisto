# Les sous-pages d'un événement (formulaire d'inscription, pointage, prochaine édition, page de l'événement) mènent
# à l'écran React de l'événement (`RedirectionReact`). À appeler APRÈS la garde du contrôleur (l'événement est celui
# du hub courant, `visible_recording!`, et la personne y écrit quand le geste l'exige).
#
# L'API que lisent ces écrans cherche l'événement avec la garde de lecture (`Recording.visible_to`), hors corbeille :
# ce qu'elle ne rendrait pas répondrait 404 dans l'écran React, la page v1 reste alors servie. La prise d'identité
# (l'écran React ne s'ouvre pas au nom de quelqu'un d'autre) et un cadre Turbo (une redirection y chargerait l'app dans
# le cadre) gardent aussi la page v1.
module RedirigeEvenementVersReact
  extend ActiveSupport::Concern

  private

  def redirige_evenement_vers_react(recording, **retenus)
    return false if impersonating? || turbo_frame_request?
    return false unless Recording.visible_to(Current.user, current_hub).where(status: %w[active archived]).exists?(recording.id)

    redirige_vers_react(id: recording.id, hub: current_hub.id, **retenus)
  end
end
