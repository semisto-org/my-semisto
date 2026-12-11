module ParticipantsHelper
  # La fiche d'une inscription n'est servie en v1 qu'en `?ancienne=1` (bancs, inscription d'un outil Participants hors
  # session) : ses formulaires et ses boutons portent le paramètre, pour que le geste y revienne au lieu de finir sur l'écran React.
  def retour_v1_param
    params[:ancienne].present? ? { ancienne: 1 } : {}
  end
end
