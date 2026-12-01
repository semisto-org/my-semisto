# ── LA DIFFUSION DU HILL CHART (ISC-892) ─────────────────────────────────────
#
# Le retour de Michael : « je bouge un point, il faut rafraîchir pour le voir ».
# La cause exacte : « Enregistrer cette mise à jour » est soumis DANS le
# turbo-frame `hill_composer`, et la redirection qui suit est relue par Turbo à
# travers ce même cadre. Le cadre de la page d'arrivée est VIDE — le composer se
# referme donc bien, mais le bloc du hill chart, qui vit à côté du cadre et non
# dedans, n'est jamais remplacé. Rien n'était cassé côté serveur : la page ne
# recevait simplement pas la nouvelle.
#
# Le remède se pose au MODÈLE, comme le reste du temps réel du dépôt (ODJ,
# actions de réunion, présences, pings) : la position d'un point est une donnée,
# et une donnée qui change doit s'annoncer quelle que soit la porte par laquelle
# elle a changé — l'écran, l'API `/api/v1/recordings`, un job de reprise, la
# console. Un `broadcast` posé dans `HillChartsController` n'aurait valu que pour
# le formulaire, et l'API aurait laissé les écrans ouverts mentir en silence.
#
# La cible est le conteneur `hill_recording_<id>` du todoset, rendu MÊME VIDE par
# `hill_charts/_board` : sans lui, suivre une PREMIÈRE liste n'aurait rien à
# remplacer.
module HillChartBroadcasting
  extend ActiveSupport::Concern

  # Le todoset dont ce recordable peint la colline — `nil` si l'objet n'est pas
  # (encore) accroché à un outil To-dos, auquel cas il n'y a rien à diffuser.
  def hill_chart_todoset
    set = recording&.parent
    set if set&.recordable_type == "Todoset"
  end

  def broadcast_hill_chart!
    set = hill_chart_todoset
    return unless set

    Turbo::StreamsChannel.broadcast_update_to(
      [ set, :hill ],
      target: ActionView::RecordIdentifier.dom_id(set, :hill),
      partial: "hill_charts/board",
      locals: { todoset: set }
    )
  end
end
