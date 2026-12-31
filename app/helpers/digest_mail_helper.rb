# Boucle « emails utiles » (2026-09-27) — la phrase d'une ligne du résumé
# quotidien : « Julie et Paul ont terminé », « Camille a ajouté 94 espèces à ».
# Partagée par le HTML et le texte du mail : deux copies de la même grammaire
# auraient fini par dire deux choses différentes.
module DigestMailHelper
  # Trois noms, puis « et N autres » : au-delà, une ligne d'activité devient une
  # liste de présence.
  ACTEURS_NOMMES = 3

  def digest_acteurs(actors)
    names = actors.map(&:display_name)
    return names.to_sentence if names.size <= ACTEURS_NOMMES

    guards = names.first(ACTEURS_NOMMES - 1)
    (guards + [ t("mailers.digest.acteurs_autres", count: names.size - guards.size) ]).to_sentence
  end

  # Le verbe s'accorde aux acteurs ; les objets d'un repli (« 94 espèces ») se
  # comptent à part, d'où les deux `count`.
  def digest_verbe(row)
    family = row.action.sub(/_(added|changed)\z/, "")
    objects = t("mailers.digest.objets.#{family}", count: row.count, default: "")
    t("mailers.digest.actions.#{row.action}", count: [ row.actors.size, 1 ].max, objets: objects)
  end

  def digest_titre(recording)
    recording.title.presence || recordable_label(recording.recordable_type)
  end
end
