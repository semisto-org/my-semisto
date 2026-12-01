# ISC-1261 (#1255) — LA PORTE DES ENDPOINTS DE RÉUNION DE L'API.
#
# Les sous-ressources de réunion d'un événement — ordre du jour, note de point,
# point courant, compte rendu, transcript — n'existent que sur un événement EN
# MODE RÉUNION. Sur les autres, elles répondent **422 `not_a_meeting`**, et ce
# code-là est le point du critère : un client doit pouvoir distinguer
#
#   • 403 — « je n'ai pas le droit » (ce n'est pas moi qui organise) ;
#   • 404 — « ça n'existe pas » (un autre hub, un recording à la corbeille) ;
#   • 422 `not_a_meeting` — « cet événement n'est pas une réunion ».
#
# Les trois appellent trois gestes différents chez l'appelant, et un 404 les
# confondrait tous en « réessaie ailleurs ».
#
# En LECTURE comme en écriture : lire l'ordre du jour d'une journée de
# plantation renverrait une liste vide, ce qui ressemble à une réunion sans
# ordre du jour — et c'est précisément le malentendu qu'on veut éviter.
#
# Ce n'est PAS la garde de fond : celle-là vit au modèle
# (`ScheduleEntry#ensure_meeting!`, `AgendaItem`, `MeetingTranscript`) et tient
# quelle que soit la porte, console comprise. Ceci n'est que sa traduction HTTP,
# posée en amont pour que le refus soit le même sur un GET.
#
# Le contrat d'inclusion : le contrôleur expose une méthode privée `entry` qui
# rend le `ScheduleEntry` visé (c'est déjà le patron des cinq contrôleurs).
module MeetingModeGuarded
  extend ActiveSupport::Concern

  included do
    before_action :require_meeting_mode!
  end

  private

  def require_meeting_mode!
    return if entry.meeting_mode?

    render_error("not_a_meeting", :unprocessable_content)
  end
end
